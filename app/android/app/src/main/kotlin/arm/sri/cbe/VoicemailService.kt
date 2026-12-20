package arm.sri.cbe

import android.app.Service
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.telecom.TelecomManager
import java.io.File
import java.util.Locale
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Foreground service active ONLY during an automated voicemail session.
 *
 * Flow when an incoming call nears the end of ringing:
 * 1. Auto-answer via [TelecomManager.acceptRingingCall]
 * 2. Route audio to speakerphone so greeting & caller reply work on stock Android
 * 3. Play the resolved greeting (Favorite mode -> Active mode -> Default; recording or TTS)
 * 4. Play a short beep if enabled
 * 5. Record the caller's reply to app-private `filesDir/voicemails/vm_*.m4a`
 * 6. Stop cleanly on caller hangup (IDLE) or max duration, persist to `voicemails`, notify user
 */
class VoicemailService : Service() {

    private val scheduler = Executors.newSingleThreadScheduledExecutor()
    private val sessionWorker = Executors.newSingleThreadExecutor()
    private var scheduledAnswer: ScheduledFuture<*>? = null

    private val callEndedSignal = AtomicBoolean(false)
    @Volatile
    private var activeSessionId: String? = null
    @Volatile
    private var scheduledSessionId: String? = null
    @Volatile
    private var currentRecorder: MediaRecorder? = null
    @Volatile
    private var currentPlayer: MediaPlayer? = null
    @Volatile
    private var currentTts: TextToSpeech? = null
    @Volatile
    private var recordingStopLatch: CountDownLatch? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        Notifications.ensureChannels(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_SCHEDULE -> {
                val sessionId = intent.getStringExtra(EXTRA_SESSION_ID)
                val ringStartedAt = intent.getLongExtra(EXTRA_RING_STARTED_AT, 0L)
                if (sessionId.isNullOrBlank()) {
                    if (activeSessionId == null) stopSelf()
                    return START_NOT_STICKY
                }
                startVoicemailForeground("Waiting to answer call for voicemail…")
                scheduleAnswer(sessionId, ringStartedAt)
            }

            ACTION_CALL_ENDED -> {
                callEndedSignal.set(true)
                scheduledAnswer?.cancel(false)
                scheduledAnswer = null
                scheduledSessionId = null
                abortActivePlaybackAndRecording()
                if (activeSessionId == null) {
                    stopSelf()
                }
            }

            ACTION_STOP_NOW -> {
                callEndedSignal.set(true)
                scheduledAnswer?.cancel(false)
                scheduledAnswer = null
                scheduledSessionId = null
                abortActivePlaybackAndRecording()
                stopSelf()
            }

            else -> {
                if (activeSessionId == null && scheduledSessionId == null) {
                    stopSelf()
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun startVoicemailForeground(summary: String) {
        val notification = Notifications.voicemailActive(this, summary)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val hasMic = DeviceSetup.isGranted(this, android.Manifest.permission.RECORD_AUDIO)
                if (hasMic) {
                    startForeground(
                        Notifications.ID_VOICEMAIL_ACTIVE,
                        notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
                    )
                } else {
                    startForeground(Notifications.ID_VOICEMAIL_ACTIVE, notification)
                }
            } else {
                startForeground(Notifications.ID_VOICEMAIL_ACTIVE, notification)
            }
        } catch (e: Exception) {
            AppLog.w(TAG, "foreground start with microphone type failed, retrying generic", e)
            try {
                startForeground(Notifications.ID_VOICEMAIL_ACTIVE, notification)
            } catch (e2: Exception) {
                AppLog.e(TAG, "voicemail foreground start failed", e2)
            }
        }
    }

    private fun scheduleAnswer(sessionId: String, ringStartedAt: Long) {
        if (activeSessionId != null || scheduledSessionId == sessionId) return
        scheduledAnswer?.cancel(false)
        scheduledSessionId = sessionId
        callEndedSignal.set(false)

        val delaySec = Settings.int(this, Settings.VOICEMAIL_ANSWER_DELAY_SECONDS, 20).coerceIn(5, 45)
        val anchor = if (ringStartedAt > 0L) ringStartedAt else System.currentTimeMillis()
        val waitMs = (anchor + delaySec * 1000L - System.currentTimeMillis())
            .coerceIn(0L, delaySec * 1000L)

        AppLog.i(TAG, "scheduled voicemail answer in ${waitMs}ms for session=$sessionId")
        scheduledAnswer = scheduler.schedule({
            scheduledSessionId = null
            sessionWorker.execute { runVoicemailSession(sessionId, ringStartedAt) }
        }, waitMs, TimeUnit.MILLISECONDS)
    }

    private fun runVoicemailSession(sessionId: String, ringStartedAt: Long) {
        val activeRing = CallState.currentRingSession(this)
        if (activeRing == null || activeRing.sessionId != sessionId) {
            AppLog.i(TAG, "ring ended before voicemail timer fired for session=$sessionId")
            stopSelf()
            return
        }
        if (!VoicemailResolver.shouldAnswerForCall(this, activeRing.number)) {
            AppLog.i(TAG, "voicemail conditions no longer match for session=$sessionId")
            stopSelf()
            return
        }
        if (!DeviceSetup.isGranted(this, android.Manifest.permission.ANSWER_PHONE_CALLS)) {
            Db.get(this).logHealth("voicemail_denied", "ANSWER_PHONE_CALLS permission missing")
            stopSelf()
            return
        }
        if (!DeviceSetup.isGranted(this, android.Manifest.permission.RECORD_AUDIO)) {
            Db.get(this).logHealth("voicemail_denied", "RECORD_AUDIO permission missing")
            stopSelf()
            return
        }

        val pm = getSystemService(PowerManager::class.java)
        val wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "autoreply:voicemail-$sessionId")
        val maxDurationSec = Settings.int(this, Settings.VOICEMAIL_MAX_DURATION_SECONDS, 60).coerceIn(10, 180)
        wakeLock?.acquire((maxDurationSec + 30) * 1000L)

        activeSessionId = sessionId
        callEndedSignal.set(false)

        val audioManager = getSystemService(AudioManager::class.java)
        val prevMode = audioManager?.mode ?: AudioManager.MODE_NORMAL
        @Suppress("DEPRECATION")
        val prevSpeaker = audioManager?.isSpeakerphoneOn ?: false

        var outputFile: File? = null
        var recordedDurationMs = 0L

        try {
            val rawNumber = activeRing.number
            val cc = Settings.countryCode(this)
            val parsed = PhoneNumbers.classify(rawNumber, cc, this)
            val e164 = parsed.e164
            val contactName = e164?.let { Contacts.displayName(this, it) }
            val displayCaller = contactName ?: e164?.let { PhoneNumbers.pretty(it) } ?: rawNumber ?: "Unknown caller"

            val greeting = VoicemailResolver.resolveGreeting(
                context = this,
                e164 = e164,
                contactName = contactName,
                now = System.currentTimeMillis(),
            )

            // Mark before acceptRingingCall so PhoneStateReceiver OFFHOOK/IDLE knows we own this call.
            CallState.markVoicemailActive(this, sessionId, ringStartedAt)

            val tm = getSystemService(TelecomManager::class.java) ?: return
            @Suppress("DEPRECATION")
            try {
                tm.acceptRingingCall()
            } catch (e: SecurityException) {
                CallState.clearVoicemailActive(this)
                Db.get(this).logHealth("voicemail_denied", e.message)
                return
            }

            Db.get(this).logHealth("voicemail_answered", AppLog.redactNumber(e164 ?: rawNumber))
            Notifications.updateVoicemailActive(this, "Playing greeting for $displayCaller…")

            // Give Android telephony time to connect audio path.
            sleepInterruptibly(850L)
            if (callEndedSignal.get()) return

            enableSpeakerphone(audioManager)

            // Play greeting (own recording or text-to-voice).
            if (greeting.source == Settings.VM_MODE_RECORDING && !greeting.filePath.isNullOrBlank()) {
                playGreetingFile(greeting.filePath)
            } else {
                speakGreetingTts(greeting.text)
            }

            if (callEndedSignal.get()) return

            // Play beep before recording caller's message.
            if (Settings.bool(this, Settings.VOICEMAIL_BEEP_ENABLED, true)) {
                VoicemailAudio.playBeep(streamType = AudioManager.STREAM_VOICE_CALL, durationMs = 320)
            }
            if (callEndedSignal.get()) return

            // Record the caller's reply.
            Notifications.updateVoicemailActive(this, "Recording voicemail from $displayCaller…")
            outputFile = VoicemailAudio.newVoicemailFile(this)
            val recorder = startReplyRecorder(outputFile)
            if (recorder == null) {
                outputFile.delete()
                outputFile = null
                Db.get(this).logHealth("voicemail_failed", "MediaRecorder could not start")
                return
            }
            currentRecorder = recorder

            val recordStart = System.currentTimeMillis()
            val latch = CountDownLatch(1)
            recordingStopLatch = latch
            latch.await(maxDurationSec.toLong(), TimeUnit.SECONDS)
            recordedDurationMs = (System.currentTimeMillis() - recordStart).coerceAtLeast(0L)

            stopAndReleaseRecorder()

            // If we hit max duration and caller is still connected, hang up cleanly.
            if (!callEndedSignal.get() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                @Suppress("DEPRECATION")
                try {
                    tm.endCall()
                } catch (_: SecurityException) {}
            }

            if (outputFile.exists() && outputFile.length() > 0L && recordedDurationMs >= 500L) {
                val vmId = persistVoicemail(
                    rawNumber = rawNumber,
                    e164 = e164,
                    contactName = contactName,
                    filePath = outputFile.absolutePath,
                    durationMs = recordedDurationMs,
                    greeting = greeting,
                )
                Notifications.newVoicemail(this, vmId, displayCaller, recordedDurationMs)
                Db.get(this).logHealth("voicemail_saved", "${recordedDurationMs / 1000}s")
            } else {
                outputFile.delete()
                Db.get(this).logHealth("voicemail_short", "${recordedDurationMs}ms")
            }
        } catch (e: Exception) {
            AppLog.e(TAG, "voicemail session failed", e)
            Db.get(this).logHealth("voicemail_failed", e.message)
            outputFile?.delete()
        } finally {
            stopAndReleaseRecorder()
            abortActivePlaybackAndRecording()
            restoreSpeakerphone(audioManager, prevMode, prevSpeaker)
            CallState.clearVoicemailActive(this)
            activeSessionId = null
            recordingStopLatch = null
            if (wakeLock != null && wakeLock.isHeld) {
                try {
                    wakeLock.release()
                } catch (_: RuntimeException) {}
            }
            stopSelf()
        }
    }

    private fun enableSpeakerphone(audioManager: AudioManager?) {
        if (audioManager == null) return
        try {
            audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val speaker = audioManager.availableCommunicationDevices
                    .firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER }
                if (speaker != null) {
                    audioManager.setCommunicationDevice(speaker)
                }
            } else {
                @Suppress("DEPRECATION")
                audioManager.isSpeakerphoneOn = true
            }
        } catch (e: Exception) {
            AppLog.w(TAG, "could not enable speakerphone", e)
        }
    }

    private fun restoreSpeakerphone(audioManager: AudioManager?, prevMode: Int, prevSpeaker: Boolean) {
        if (audioManager == null) return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                audioManager.clearCommunicationDevice()
            } else {
                @Suppress("DEPRECATION")
                audioManager.isSpeakerphoneOn = prevSpeaker
            }
            audioManager.mode = prevMode
        } catch (_: Exception) {}
    }

    private fun playGreetingFile(path: String) {
        val file = File(path)
        if (!file.exists() || file.length() == 0L) return
        val done = CountDownLatch(1)
        val player = try {
            MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                setDataSource(file.absolutePath)
                setOnCompletionListener { done.countDown() }
                setOnErrorListener { _, _, _ ->
                    done.countDown()
                    true
                }
                prepare()
                start()
            }
        } catch (e: Exception) {
            AppLog.w(TAG, "greeting playback failed", e)
            return
        }
        currentPlayer = player
        try {
            done.await(45, TimeUnit.SECONDS)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        } finally {
            try {
                if (player.isPlaying) player.stop()
                player.release()
            } catch (_: Exception) {}
            currentPlayer = null
        }
    }

    private fun speakGreetingTts(text: String) {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return
        val initLatch = CountDownLatch(1)
        var ok = false
        val tts = TextToSpeech(this) { status ->
            ok = status == TextToSpeech.SUCCESS
            initLatch.countDown()
        }
        currentTts = tts
        try {
            initLatch.await(5, TimeUnit.SECONDS)
            if (!ok || callEndedSignal.get()) return
            val langRes = tts.setLanguage(Locale.getDefault())
            if (langRes == TextToSpeech.LANG_MISSING_DATA || langRes == TextToSpeech.LANG_NOT_SUPPORTED) {
                tts.setLanguage(Locale.US)
            }
            val rate = Settings.str(this, Settings.VOICEMAIL_TTS_RATE, "1.0")
                .toFloatOrNull()?.coerceIn(0.6f, 1.8f) ?: 1.0f
            tts.setSpeechRate(rate)

            val doneLatch = CountDownLatch(1)
            val utteranceId = "vm_${UUID.randomUUID()}"
            tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(id: String?) = Unit
                override fun onDone(id: String?) {
                    doneLatch.countDown()
                }

                @Deprecated("Deprecated in Java")
                override fun onError(id: String?) {
                    doneLatch.countDown()
                }
            })

            val params = android.os.Bundle().apply {
                putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, AudioManager.STREAM_VOICE_CALL)
            }
            val speakRes = tts.speak(trimmed, TextToSpeech.QUEUE_FLUSH, params, utteranceId)
            if (speakRes == TextToSpeech.SUCCESS) {
                doneLatch.await(45, TimeUnit.SECONDS)
            }
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        } finally {
            try {
                tts.stop()
                tts.shutdown()
            } catch (_: Exception) {}
            currentTts = null
        }
    }

    private fun startReplyRecorder(outputFile: File): MediaRecorder? {
        val sources = listOf(
            MediaRecorder.AudioSource.VOICE_COMMUNICATION,
            MediaRecorder.AudioSource.MIC,
        )
        for (src in sources) {
            try {
                val recorder = VoicemailAudio.createRecorder(this, outputFile, src)
                recorder.start()
                return recorder
            } catch (e: Exception) {
                AppLog.w(TAG, "MediaRecorder start failed for source=$src", e)
            }
        }
        return null
    }

    private fun stopAndReleaseRecorder() {
        val recorder = currentRecorder ?: return
        currentRecorder = null
        try {
            recorder.stop()
        } catch (_: RuntimeException) {
            // Short or already-stopped recordings throw RuntimeException on stop().
        } finally {
            try {
                recorder.release()
            } catch (_: Exception) {}
        }
    }

    private fun abortActivePlaybackAndRecording() {
        recordingStopLatch?.countDown()
        try {
            currentPlayer?.let { p ->
                if (p.isPlaying) p.stop()
                p.release()
            }
        } catch (_: Exception) {}
        currentPlayer = null
        try {
            currentTts?.stop()
        } catch (_: Exception) {}
    }

    private fun persistVoicemail(
        rawNumber: String?,
        e164: String?,
        contactName: String?,
        filePath: String,
        durationMs: Long,
        greeting: VoicemailGreeting,
    ): Long {
        val db = Db.get(this).writableDatabase
        return db.insert("voicemails", null, ContentValues().apply {
            if (rawNumber != null) put("number", rawNumber) else putNull("number")
            if (e164 != null) put("e164", e164) else putNull("e164")
            if (contactName != null) put("contact_name", contactName) else putNull("contact_name")
            put("file_path", filePath)
            put("duration_ms", durationMs)
            put("greeting_source", greeting.source)
            put("greeting_label", greeting.label)
            if (greeting.source == Settings.VM_MODE_TTS) put("greeting_text", greeting.text) else putNull("greeting_text")
            put("created_at", System.currentTimeMillis())
            put("is_read", 0)
        })
    }

    private fun sleepInterruptibly(ms: Long) {
        val end = System.currentTimeMillis() + ms
        while (!callEndedSignal.get() && System.currentTimeMillis() < end) {
            try {
                Thread.sleep(minOf(100L, end - System.currentTimeMillis()).coerceAtLeast(1L))
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
                return
            }
        }
    }

    override fun onDestroy() {
        callEndedSignal.set(true)
        scheduledAnswer?.cancel(false)
        abortActivePlaybackAndRecording()
        stopAndReleaseRecorder()
        scheduler.shutdownNow()
        sessionWorker.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val TAG = "VoicemailService"
        const val ACTION_SCHEDULE = "arm.sri.cbe.VOICEMAIL_SCHEDULE"
        const val ACTION_CALL_ENDED = "arm.sri.cbe.VOICEMAIL_CALL_ENDED"
        const val ACTION_STOP_NOW = "arm.sri.cbe.VOICEMAIL_STOP_NOW"
        const val EXTRA_SESSION_ID = "session_id"
        const val EXTRA_RING_STARTED_AT = "ring_started_at"

        private fun start(context: Context, intent: Intent) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (e: Exception) {
                AppLog.w(TAG, "could not start VoicemailService", e)
                Db.get(context).logHealth("voicemail_start_refused", e.message)
            }
        }

        fun scheduleForRing(context: Context, sessionId: String, ringStartedAt: Long) {
            start(
                context,
                Intent(context, VoicemailService::class.java)
                    .setAction(ACTION_SCHEDULE)
                    .putExtra(EXTRA_SESSION_ID, sessionId)
                    .putExtra(EXTRA_RING_STARTED_AT, ringStartedAt),
            )
        }

        fun onCallEnded(context: Context) {
            try {
                context.startService(
                    Intent(context, VoicemailService::class.java).setAction(ACTION_CALL_ENDED)
                )
            } catch (_: Exception) {
                // Service not running — nothing to notify.
            }
        }
    }
}
