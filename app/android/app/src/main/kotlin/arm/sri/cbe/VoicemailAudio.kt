package arm.sri.cbe

import android.content.ContentValues
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.media.ToneGenerator
import android.os.Build
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import org.json.JSONObject
import java.io.File
import java.util.Locale
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Manages local voicemail audio storage, custom greeting recording, media playback,
 * and on-device TextToSpeech preview. All file operations are strictly confined to
 * app-private `voicemails/` and `voicemail_greetings/` directories.
 */
object VoicemailAudio {

    private const val TAG = "VoicemailAudio"
    private const val DIR_VOICEMAILS = "voicemails"
    private const val DIR_GREETINGS = "voicemail_greetings"
    private const val ORPHAN_GRACE_MS = 15 * 60 * 1000L

    private val lock = Any()

    // In-app greeting recording state
    private var greetingRecorder: MediaRecorder? = null
    private var recordingFile: File? = null
    private var recordingStartedAt: Long = 0L

    // In-app playback state
    private var mediaPlayer: MediaPlayer? = null
    private var playingPath: String? = null
    private var playbackCompleted: Boolean = false
    private var playbackMode: String = "idle" // "idle", "audio", "tts"

    // Shared TTS instance for preview
    private var previewTts: TextToSpeech? = null
    private var previewTtsReady: Boolean = false

    fun voicemailsDir(context: Context): File =
        File(context.applicationContext.filesDir, DIR_VOICEMAILS).apply { mkdirs() }

    fun greetingsDir(context: Context): File =
        File(context.applicationContext.filesDir, DIR_GREETINGS).apply { mkdirs() }

    fun newVoicemailFile(context: Context): File {
        val stamp = System.currentTimeMillis()
        val suffix = UUID.randomUUID().toString().take(8)
        return File(voicemailsDir(context), "vm_${stamp}_$suffix.m4a")
    }

    fun newGreetingFile(context: Context, prefix: String = "greeting"): File {
        val safePrefix = prefix.lowercase(Locale.US).replace(Regex("[^a-z0-9_]"), "_").take(24).ifEmpty { "greeting" }
        val stamp = System.currentTimeMillis()
        val suffix = UUID.randomUUID().toString().take(8)
        return File(greetingsDir(context), "${safePrefix}_${stamp}_$suffix.m4a")
    }

    fun isManagedAudioPath(context: Context, rawPath: String?): Boolean {
        if (rawPath.isNullOrBlank()) return false
        return try {
            val target = File(rawPath).canonicalPath
            val vmRoot = voicemailsDir(context).canonicalPath + File.separator
            val grRoot = greetingsDir(context).canonicalPath + File.separator
            target.startsWith(vmRoot) || target.startsWith(grRoot)
        } catch (_: Exception) {
            false
        }
    }

    fun isManagedGreetingPath(context: Context, rawPath: String?): Boolean {
        if (rawPath.isNullOrBlank()) return false
        return try {
            val target = File(rawPath).canonicalPath
            val grRoot = greetingsDir(context).canonicalPath + File.separator
            target.startsWith(grRoot)
        } catch (_: Exception) {
            false
        }
    }

    fun deleteManagedFile(context: Context, rawPath: String?): Boolean {
        if (!isManagedAudioPath(context, rawPath)) return false
        return try {
            val file = File(rawPath!!)
            if (file.exists()) file.delete() else false
        } catch (_: Exception) {
            false
        }
    }

    @Suppress("DEPRECATION")
    fun createRecorder(context: Context, outputFile: File, audioSource: Int): MediaRecorder {
        val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            MediaRecorder(context.applicationContext)
        } else {
            MediaRecorder()
        }
        recorder.setAudioSource(audioSource)
        recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
        recorder.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
        // Voice-optimized bitrate: ~240 KB/min (half the storage of 64 kbps) with clear speech.
        recorder.setAudioEncodingBitRate(32_000)
        recorder.setAudioSamplingRate(16_000)
        recorder.setAudioChannels(1)
        recorder.setOutputFile(outputFile.absolutePath)
        recorder.prepare()
        return recorder
    }

    // ---- Custom greeting recording (in-app) ---------------------------------------

    fun startGreetingRecording(context: Context, prefix: String = "greeting"): JSONObject {
        if (!DeviceSetup.isGranted(context, android.Manifest.permission.RECORD_AUDIO)) {
            throw IllegalStateException("Microphone permission is required to record a greeting")
        }
        synchronized(lock) {
            stopPlaybackLocked()
            stopGreetingRecordingLocked(save = false)

            val file = newGreetingFile(context, prefix)
            val recorder = try {
                createRecorder(context, file, MediaRecorder.AudioSource.MIC).also { it.start() }
            } catch (e: Exception) {
                file.delete()
                throw IllegalStateException("Could not start microphone recording: ${e.message}")
            }

            greetingRecorder = recorder
            recordingFile = file
            recordingStartedAt = System.currentTimeMillis()
            return JSONObject()
                .put("recording", true)
                .put("filePath", file.absolutePath)
                .put("startedAt", recordingStartedAt)
        }
    }

    fun stopGreetingRecording(context: Context, save: Boolean): JSONObject {
        synchronized(lock) {
            return stopGreetingRecordingLocked(save)
        }
    }

    private fun stopGreetingRecordingLocked(save: Boolean): JSONObject {
        val recorder = greetingRecorder
        val file = recordingFile
        val started = recordingStartedAt
        greetingRecorder = null
        recordingFile = null
        recordingStartedAt = 0L

        if (recorder == null || file == null) {
            return JSONObject().put("recording", false).putOrNull("filePath", null).put("durationMs", 0L)
        }

        val elapsed = (System.currentTimeMillis() - started).coerceAtLeast(0L)
        try {
            recorder.stop()
        } catch (e: RuntimeException) {
            AppLog.w(TAG, "greeting recorder stop failed", e)
        } finally {
            try {
                recorder.release()
            } catch (_: Exception) {}
        }

        if (!save || !file.exists() || file.length() == 0L || elapsed < 400L) {
            file.delete()
            if (save) {
                throw IllegalStateException("Recording was too short. Hold and speak for at least a second.")
            }
            return JSONObject().put("recording", false).putOrNull("filePath", null).put("durationMs", 0L)
        }

        return JSONObject()
            .put("recording", false)
            .put("filePath", file.absolutePath)
            .put("durationMs", elapsed)
    }

    fun greetingRecordingStatus(): JSONObject = synchronized(lock) {
        val active = greetingRecorder != null && recordingFile != null
        val elapsed = if (active) (System.currentTimeMillis() - recordingStartedAt).coerceAtLeast(0L) else 0L
        JSONObject()
            .put("recording", active)
            .put("elapsedMs", elapsed)
            .putOrNull("filePath", recordingFile?.absolutePath)
    }

    // ---- Audio playback (in-app) --------------------------------------------------

    fun playFile(context: Context, rawPath: String, markVoicemailId: Long? = null): JSONObject {
        if (!isManagedAudioPath(context, rawPath)) {
            throw IllegalArgumentException("Audio file is outside app storage")
        }
        val file = File(rawPath)
        if (!file.exists() || file.length() == 0L) {
            throw IllegalArgumentException("Audio file no longer exists")
        }

        synchronized(lock) {
            stopGreetingRecordingLocked(save = false)
            stopPlaybackLocked()

            val player = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                setDataSource(file.absolutePath)
                setOnCompletionListener {
                    synchronized(lock) {
                        playbackCompleted = true
                        playbackMode = "idle"
                    }
                }
                setOnErrorListener { _, _, _ ->
                    synchronized(lock) {
                        stopPlaybackLocked()
                    }
                    true
                }
                prepare()
                start()
            }

            mediaPlayer = player
            playingPath = file.absolutePath
            playbackCompleted = false
            playbackMode = "audio"

            if (markVoicemailId != null && markVoicemailId > 0L) {
                Db.get(context).writableDatabase.update(
                    "voicemails",
                    ContentValues().apply { put("is_read", 1) },
                    "id = ?",
                    arrayOf(markVoicemailId.toString()),
                )
            }

            return JSONObject()
                .put("playing", true)
                .put("filePath", file.absolutePath)
                .put("positionMs", 0)
                .put("durationMs", player.duration.coerceAtLeast(0))
                .put("mode", "audio")
        }
    }

    fun stopPlayback(): JSONObject {
        synchronized(lock) {
            stopPlaybackLocked()
            return playbackStatusLocked()
        }
    }

    fun playbackStatus(): JSONObject = synchronized(lock) {
        playbackStatusLocked()
    }

    private fun playbackStatusLocked(): JSONObject {
        val player = mediaPlayer
        val isPlaying = try {
            player?.isPlaying == true
        } catch (_: Exception) {
            false
        }
        val pos = try {
            player?.currentPosition ?: 0
        } catch (_: Exception) {
            0
        }
        val dur = try {
            player?.duration ?: 0
        } catch (_: Exception) {
            0
        }
        if (playbackMode == "audio" && !isPlaying && !playbackCompleted) {
            playbackMode = "idle"
        }
        return JSONObject()
            .put("playing", isPlaying || playbackMode == "tts")
            .putOrNull("filePath", playingPath)
            .put("positionMs", pos.coerceAtLeast(0))
            .put("durationMs", dur.coerceAtLeast(0))
            .put("completed", playbackCompleted)
            .put("mode", playbackMode)
    }

    private fun stopPlaybackLocked() {
        try {
            mediaPlayer?.let { p ->
                if (p.isPlaying) p.stop()
                p.release()
            }
        } catch (_: Exception) {}
        mediaPlayer = null
        playingPath = null
        playbackCompleted = false
        try {
            previewTts?.stop()
        } catch (_: Exception) {}
        playbackMode = "idle"
    }

    // ---- Text-to-Speech preview ---------------------------------------------------

    fun speakPreview(context: Context, rawText: String, withBeep: Boolean = false): JSONObject {
        val trimmed = rawText.trim()
        if (trimmed.isEmpty()) throw IllegalArgumentException("Enter greeting text to preview")

        val tplData = TemplateEngine.fromSettings(context, "Alex")
        val rendered = TemplateEngine.render(trimmed, tplData)
        val rate = Settings.str(context, Settings.VOICEMAIL_TTS_RATE, "1.0").toFloatOrNull()?.coerceIn(0.6f, 1.8f) ?: 1.0f

        synchronized(lock) {
            stopGreetingRecordingLocked(save = false)
            stopPlaybackLocked()
            playbackMode = "tts"
            playbackCompleted = false
        }

        val ready = ensurePreviewTts(context.applicationContext)
        val tts = synchronized(lock) { previewTts }
        if (!ready || tts == null) {
            synchronized(lock) { playbackMode = "idle" }
            throw IllegalStateException("Text-to-speech engine is not available on this phone")
        }

        val baseId = "preview_${UUID.randomUUID()}"
        TtsVoice.configure(tts, rate)
        val lastId = java.util.concurrent.atomic.AtomicReference<String?>(null)
        tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(id: String?) = Unit
            override fun onDone(id: String?) {
                if (id != lastId.get()) return
                if (withBeep) playBeep(streamType = AudioManager.STREAM_MUSIC)
                synchronized(lock) {
                    if (playbackMode == "tts") {
                        playbackCompleted = true
                        playbackMode = "idle"
                    }
                }
            }

            @Deprecated("Deprecated in Java")
            override fun onError(id: String?) {
                synchronized(lock) {
                    if (playbackMode == "tts") playbackMode = "idle"
                }
            }
        })

        lastId.set(TtsVoice.speak(tts, rendered, baseId, null))
        if (lastId.get() == null) {
            synchronized(lock) { playbackMode = "idle" }
            throw IllegalStateException("Could not play text-to-speech preview")
        }

        return JSONObject()
            .put("playing", true)
            .put("mode", "tts")
            .put("renderedText", rendered)
    }

    private fun ensurePreviewTts(appContext: Context): Boolean {
        synchronized(lock) {
            if (previewTts != null && previewTtsReady) return true
        }
        val latch = CountDownLatch(1)
        var initializedOk = false
        val created = TextToSpeech(appContext) { status ->
            initializedOk = status == TextToSpeech.SUCCESS
            latch.countDown()
        }
        try {
            latch.await(4, TimeUnit.SECONDS)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        if (initializedOk) {
            try {
                val langRes = created.setLanguage(Locale.getDefault())
                if (langRes == TextToSpeech.LANG_MISSING_DATA || langRes == TextToSpeech.LANG_NOT_SUPPORTED) {
                    created.setLanguage(Locale.US)
                }
            } catch (_: Exception) {}
            synchronized(lock) {
                previewTts = created
                previewTtsReady = true
            }
            return true
        }
        try {
            created.shutdown()
        } catch (_: Exception) {}
        return false
    }

    fun playBeep(streamType: Int = AudioManager.STREAM_VOICE_CALL, durationMs: Int = 350) {
        var tg: ToneGenerator? = null
        try {
            tg = ToneGenerator(streamType, 80)
            tg.startTone(ToneGenerator.TONE_PROP_BEEP, durationMs)
            Thread.sleep((durationMs + 120).toLong())
        } catch (_: Exception) {
            // Best-effort beep; ignore audio hardware errors.
        } finally {
            try {
                tg?.release()
            } catch (_: Exception) {}
        }
    }

    fun deleteGreetingIfUnreferenced(context: Context, rawPath: String?) {
        if (!isManagedGreetingPath(context, rawPath)) return
        val db = Db.get(context).readableDatabase
        val defaultFile = Settings.str(context, Settings.VOICEMAIL_GREETING_FILE, "")
        if (defaultFile == rawPath) return

        val favRefs = db.rawQuery(
            "SELECT COUNT(*) FROM favorite_messages WHERE voice_file_path = ?",
            arrayOf(rawPath),
        ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
        if (favRefs > 0) return

        val tplRefs = db.rawQuery(
            "SELECT COUNT(*) FROM message_templates WHERE voice_file_path = ?",
            arrayOf(rawPath),
        ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
        if (tplRefs > 0) return

        val modeRefs = db.rawQuery(
            "SELECT COUNT(*) FROM modes WHERE voicemail_file_path = ?",
            arrayOf(rawPath),
        ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
        if (modeRefs > 0) return

        val ruleRefs = db.rawQuery(
            "SELECT COUNT(*) FROM rules WHERE voicemail_file_path = ?",
            arrayOf(rawPath),
        ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
        if (ruleRefs > 0) return

        deleteManagedFile(context, rawPath)
    }

    /** Releases the preview TTS engine when app backgrounds to save memory & battery. */
    fun shutdownPreviewTts() {
        synchronized(lock) {
            val tts = previewTts ?: return
            previewTts = null
            previewTtsReady = false
            if (playbackMode == "tts") {
                playbackMode = "idle"
            }
            try {
                tts.stop()
                tts.shutdown()
            } catch (_: Exception) {}
        }
    }

    /** Removes voicemail rows and audio files older than [retentionDays] (> 0). */
    fun pruneExpiredVoicemails(context: Context, retentionDays: Int): Int {
        if (retentionDays <= 0) return 0
        val cutoff = System.currentTimeMillis() - retentionDays * 24L * 60L * 60L * 1000L
        val db = Db.get(context).writableDatabase
        val paths = mutableListOf<String>()
        db.rawQuery(
            "SELECT file_path FROM voicemails WHERE created_at < ?",
            arrayOf(cutoff.toString()),
        ).use { c -> while (c.moveToNext()) paths.add(c.getString(0)) }
        val deletedRows = db.delete("voicemails", "created_at < ?", arrayOf(cutoff.toString()))
        paths.forEach { deleteManagedFile(context, it) }
        return deletedRows
    }

    private fun referencedAudioPaths(context: Context): Pair<Set<String>, Set<String>> {
        val db = Db.get(context).readableDatabase
        val vmPaths = mutableSetOf<String>()
        db.rawQuery("SELECT file_path FROM voicemails", null)
            .use { c -> while (c.moveToNext()) vmPaths.add(c.getString(0)) }

        val greetingPaths = mutableSetOf<String>()
        Settings.str(context, Settings.VOICEMAIL_GREETING_FILE, "").takeIf { it.isNotBlank() }?.let {
            greetingPaths.add(it)
        }
        db.rawQuery("SELECT voice_file_path FROM favorite_messages WHERE voice_file_path IS NOT NULL", null)
            .use { c -> while (c.moveToNext()) greetingPaths.add(c.getString(0)) }
        db.rawQuery("SELECT voice_file_path FROM message_templates WHERE voice_file_path IS NOT NULL", null)
            .use { c -> while (c.moveToNext()) greetingPaths.add(c.getString(0)) }
        db.rawQuery("SELECT voicemail_file_path FROM modes WHERE voicemail_file_path IS NOT NULL", null)
            .use { c -> while (c.moveToNext()) greetingPaths.add(c.getString(0)) }
        db.rawQuery("SELECT voicemail_file_path FROM rules WHERE voicemail_file_path IS NOT NULL", null)
            .use { c -> while (c.moveToNext()) greetingPaths.add(c.getString(0)) }
        return vmPaths to greetingPaths
    }

    /** Deletes leftover unreferenced audio files inside app-private voicemail directories. */
    fun pruneOrphanFiles(context: Context): Int {
        val (vmRefs, greetingRefs) = referencedAudioPaths(context)
        val activeRecPath = synchronized(lock) { recordingFile?.absolutePath }
        var removed = 0
        // A call recording or a greeting just saved is not referenced by the DB until its
        // session finishes; never delete anything that was written recently.
        val settledBefore = System.currentTimeMillis() - ORPHAN_GRACE_MS
        voicemailsDir(context).listFiles()?.forEach { f ->
            if (f.isFile && f.lastModified() < settledBefore &&
                f.absolutePath !in vmRefs && f.absolutePath != activeRecPath
            ) {
                if (f.delete()) removed++
            }
        }
        greetingsDir(context).listFiles()?.forEach { f ->
            if (f.isFile && f.lastModified() < settledBefore &&
                f.absolutePath !in greetingRefs && f.absolutePath != activeRecPath
            ) {
                if (f.delete()) removed++
            }
        }
        return removed
    }

    fun storageStats(context: Context): JSONObject {
        val (vmRefs, greetingRefs) = referencedAudioPaths(context)
        var vmBytes = 0L
        var vmCount = 0
        var orphanCount = 0
        voicemailsDir(context).listFiles()?.forEach { f ->
            if (f.isFile) {
                vmBytes += f.length()
                vmCount++
                if (f.absolutePath !in vmRefs) orphanCount++
            }
        }
        var grBytes = 0L
        var grCount = 0
        greetingsDir(context).listFiles()?.forEach { f ->
            if (f.isFile) {
                grBytes += f.length()
                grCount++
                if (f.absolutePath !in greetingRefs) orphanCount++
            }
        }
        return JSONObject()
            .put("voicemailsBytes", vmBytes)
            .put("greetingsBytes", grBytes)
            .put("totalBytes", vmBytes + grBytes)
            .put("voicemailCount", vmCount)
            .put("greetingCount", grCount)
            .put("orphanCount", orphanCount)
    }
}
