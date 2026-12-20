package arm.sri.cbe

import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.service.quicksettings.TileService
import android.telecom.TelecomManager
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/**
 * Foreground service hosting missed-call dispatches, bounded wake locks, and pause toggle.
 */
class WatchdogService : Service() {

    private val workers = Executors.newSingleThreadExecutor()
    private val autoCutScheduler = Executors.newSingleThreadScheduledExecutor()
    private val outstanding = AtomicInteger(0)
    @Volatile
    private var lastAutoCutSessionId: String? = null
    @Volatile
    private var lastStatusLine: String? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        Notifications.ensureChannels(this)
        val line = statusLine()
        lastStatusLine = line
        startForeground(Notifications.ID_WATCHDOG, Notifications.watchdog(this, line))
        Db.get(this).logHealth("watchdog_started")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Only re-issue foreground notification when status text changed to avoid redundant IPC.
        val currentLine = statusLine()
        if (currentLine != lastStatusLine) {
            lastStatusLine = currentLine
            startForeground(Notifications.ID_WATCHDOG, Notifications.watchdog(this, currentLine))
        }

        when (intent?.action) {
            ACTION_DISPATCH -> {
                val callId = intent.getLongExtra(EXTRA_CALL_ID, -1L)
                if (callId >= 0) runDispatch(callId)
            }

            ACTION_RETRY -> {
                val outboxId = intent.getLongExtra(EXTRA_OUTBOX_ID, -1L)
                if (outboxId >= 0) runWithWakeLock("retry") { Dispatcher.retry(this, outboxId) }
            }

            ACTION_AUTO_RETRY -> {
                val outboxId = intent.getLongExtra(EXTRA_OUTBOX_ID, -1L)
                if (outboxId >= 0) runWithWakeLock("auto-retry") { Dispatcher.retryIfSafe(this, outboxId) }
            }

            ACTION_AUTO_CUT -> {
                val sessionId = intent.getStringExtra(EXTRA_SESSION_ID)
                val ringStartedAt = intent.getLongExtra(EXTRA_RING_STARTED_AT, 0L)
                if (!sessionId.isNullOrBlank()) scheduleAutoCutTask(sessionId, ringStartedAt)
            }

            ACTION_TOGGLE_PAUSE -> {
                val now = System.currentTimeMillis()
                val db = Db.get(this)
                if (Settings.isEffectivelyPaused(this, now)) {
                    db.setSetting(Settings.MASTER_ENABLED, "1")
                    db.setSetting(Settings.PAUSE_UNTIL, "0")
                } else {
                    db.setSetting(Settings.PAUSE_UNTIL, (now + 60 * 60 * 1000L).toString())
                }
                val newLine = statusLine()
                lastStatusLine = newLine
                Notifications.updateWatchdog(this, newLine)
                requestTileRefresh(this)
                ModeSwitcher.requestModeTileRefresh(this)
                ReplyXWidgetProvider.refreshAll(this)
                ReplyXModeWidgetProvider.refreshAll(this)
            }

            ACTION_REFRESH -> {
                val newLine = statusLine()
                if (newLine != lastStatusLine) {
                    lastStatusLine = newLine
                    Notifications.updateWatchdog(this, newLine)
                }
            }
        }

        return START_STICKY
    }

    private fun runDispatch(callId: Long) {
        outstanding.incrementAndGet()
        runWithWakeLock("dispatch-$callId") {
            try {
                Dispatcher.dispatch(this, callId)
            } finally {
                outstanding.decrementAndGet()
                Notifications.updateWatchdog(this, statusLine())
            }
        }
    }

    private fun runWithWakeLock(tag: String, block: () -> Unit) {
        workers.execute {
            val pm = getSystemService(PowerManager::class.java)
            val lock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "autoreply:$tag")
            lock?.acquire(2 * 60 * 1000L)
            try {
                block()
            } catch (e: Exception) {
                AppLog.e(TAG, "work '$tag' failed", e)
                Db.get(this).logHealth("work_failed", "$tag: ${e.message}")
            } finally {
                if (lock != null && lock.isHeld) {
                    try {
                        lock.release()
                    } catch (_: RuntimeException) {
                        // Already released by timeout.
                    }
                }
            }
        }
    }

    private fun scheduleAutoCutTask(sessionId: String, ringStartedAt: Long) {
        if (lastAutoCutSessionId == sessionId) return
        lastAutoCutSessionId = sessionId

        val anchor = if (ringStartedAt > 0L) ringStartedAt else System.currentTimeMillis()
        val delayMs = (anchor + Settings.AUTO_CUT_DELAY_MS - System.currentTimeMillis())
            .coerceIn(0L, Settings.AUTO_CUT_DELAY_MS)

        val pm = getSystemService(PowerManager::class.java)
        val lock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "autoreply:autocut-$sessionId")
        lock?.acquire(delayMs + 5_000L)

        autoCutScheduler.schedule({
            try {
                performAutoCut(sessionId)
            } catch (e: Exception) {
                AppLog.e(TAG, "auto-cut failed for session=$sessionId", e)
            } finally {
                if (lock != null && lock.isHeld) {
                    try {
                        lock.release()
                    } catch (_: RuntimeException) {}
                }
            }
        }, delayMs, TimeUnit.MILLISECONDS)
    }

    private fun performAutoCut(sessionId: String) {
        val active = CallState.currentRingSession(this) ?: return
        if (active.sessionId != sessionId) return
        if (!RuleEngine.shouldAutoCutForCall(this, active.number)) return

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            Db.get(this).logHealth("auto_cut_unsupported", "requires Android 9+")
            return
        }
        if (!DeviceSetup.isGranted(this, android.Manifest.permission.ANSWER_PHONE_CALLS)) {
            Db.get(this).logHealth("auto_cut_denied", "ANSWER_PHONE_CALLS permission missing")
            return
        }

        val tm = getSystemService(TelecomManager::class.java) ?: return
        @Suppress("DEPRECATION")
        val ended = try {
            tm.endCall()
        } catch (e: SecurityException) {
            AppLog.w(TAG, "endCall refused", e)
            Db.get(this).logHealth("auto_cut_denied", e.message)
            false
        }

        if (ended) {
            CallState.markAutoCut(this, active.sessionId, active.ringStartedAt)
            Db.get(this).logHealth("auto_cut_call", AppLog.redactNumber(active.number))
            AppLog.i(TAG, "auto-cut ringing call after 6s for session=$sessionId")
        } else {
            Db.get(this).logHealth("auto_cut_failed", "endCall returned false")
        }
    }

    private fun statusLine(): String {
        val now = System.currentTimeMillis()
        if (!Settings.bool(this, Settings.MASTER_ENABLED, true)) return "Paused"
        val pauseUntil = Settings.pauseUntilMs(this, now)
        if (pauseUntil > 0L) {
            val until = SimpleDateFormat("h:mm a", Locale.getDefault()).format(Date(pauseUntil))
            return "Paused until $until"
        }

        val pending = outstanding.get()
        if (pending > 0) return "Sending $pending ${if (pending == 1) "reply" else "replies"}…"

        val db = Db.get(this)
        val dayStart = Stats.startOfToday()
        val sent = db.readableDatabase.rawQuery(
            "SELECT COUNT(*) FROM outbox WHERE status IN (?, ?, ?) AND scheduled_at >= ?",
            arrayOf(Db.STATUS_SENT, Db.STATUS_DELIVERED, Db.STATUS_PARTIALLY_DELIVERED, dayStart.toString()),
        ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }

        val activeMode = ModeSwitcher.activeMode(this)
        val countPart = if (sent == 0) "No replies sent today" else "$sent sent today"
        return if (activeMode != null) "${activeMode.name} · $countPart" else countPart
    }

    override fun onDestroy() {
        Db.get(this).logHealth("watchdog_stopped")
        workers.shutdown()
        autoCutScheduler.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val TAG = "WatchdogService"
        const val ACTION_DISPATCH = "arm.sri.cbe.DISPATCH"
        const val ACTION_RETRY = "arm.sri.cbe.RETRY"
        const val ACTION_AUTO_RETRY = "arm.sri.cbe.AUTO_RETRY"
        const val ACTION_AUTO_CUT = "arm.sri.cbe.AUTO_CUT"
        const val ACTION_REFRESH = "arm.sri.cbe.REFRESH"
        const val ACTION_TOGGLE_PAUSE = "arm.sri.cbe.TOGGLE_PAUSE"
        const val EXTRA_CALL_ID = "call_id"
        const val EXTRA_OUTBOX_ID = "outbox_id"
        const val EXTRA_SESSION_ID = "session_id"
        const val EXTRA_RING_STARTED_AT = "ring_started_at"

        fun requestTileRefresh(context: Context) {
            try {
                TileService.requestListeningState(
                    context,
                    ComponentName(context, ReplyXTileService::class.java),
                )
            } catch (_: Exception) {
                // Ignore if Quick Settings tile is not supported or not added.
            }
        }

        private fun start(context: Context, intent: Intent) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (e: Exception) {
                AppLog.w(TAG, "could not start watchdog", e)
                Db.get(context).logHealth("watchdog_start_refused", e.message)
            }
        }

        fun ensureRunning(context: Context) {
            if (!Settings.bool(context, Settings.MASTER_ENABLED, true)) return
            start(context, Intent(context, WatchdogService::class.java).setAction(ACTION_REFRESH))
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, WatchdogService::class.java))
            requestTileRefresh(context)
            ReplyXWidgetProvider.refreshAll(context)
        }

        fun dispatch(context: Context, callId: Long) {
            start(
                context,
                Intent(context, WatchdogService::class.java)
                    .setAction(ACTION_DISPATCH)
                    .putExtra(EXTRA_CALL_ID, callId),
            )
        }

        fun retry(context: Context, outboxId: Long) {
            start(
                context,
                Intent(context, WatchdogService::class.java)
                    .setAction(ACTION_RETRY)
                    .putExtra(EXTRA_OUTBOX_ID, outboxId),
            )
        }

        fun autoRetry(context: Context, outboxId: Long) {
            start(
                context,
                Intent(context, WatchdogService::class.java)
                    .setAction(ACTION_AUTO_RETRY)
                    .putExtra(EXTRA_OUTBOX_ID, outboxId),
            )
        }

        fun scheduleAutoCut(context: Context, sessionId: String, ringStartedAt: Long) {
            start(
                context,
                Intent(context, WatchdogService::class.java)
                    .setAction(ACTION_AUTO_CUT)
                    .putExtra(EXTRA_SESSION_ID, sessionId)
                    .putExtra(EXTRA_RING_STARTED_AT, ringStartedAt),
            )
        }
    }
}
