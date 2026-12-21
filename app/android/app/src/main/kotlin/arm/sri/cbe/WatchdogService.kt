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
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/**
 * Event-driven on-demand foreground service for executing missed-call dispatches and retries.
 *
 * Uses [START_NOT_STICKY] and stops itself immediately when all active jobs complete so ReplyX
 * maintains zero permanent background service or CPU wake residency while idle.
 */
class WatchdogService : Service() {

    private val activeJobs = AtomicInteger(0)
    private val serialWorker = AppExecutors.newSerialExecutor()
    private val lastStartId = AtomicInteger(0)
    private var autoCutScheduler: ScheduledExecutorService? = null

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
        lastStartId.set(startId)
        val currentLine = statusLine()
        if (currentLine != lastStatusLine) {
            lastStatusLine = currentLine
            startForeground(Notifications.ID_WATCHDOG, Notifications.watchdog(this, currentLine))
        }

        when (intent?.action) {
            ACTION_DISPATCH -> {
                val callId = intent.getLongExtra(EXTRA_CALL_ID, -1L)
                if (callId >= 0) {
                    enqueueWithWakeLock("dispatch-$callId", timeoutMs = SMS_WAKELOCK_MS) {
                        Dispatcher.dispatch(this, callId)
                    }
                } else {
                    stopIfIdle(startId)
                }
            }

            ACTION_RETRY -> {
                val outboxId = intent.getLongExtra(EXTRA_OUTBOX_ID, -1L)
                if (outboxId >= 0) {
                    enqueueWithWakeLock("retry-$outboxId", timeoutMs = LONG_WAKELOCK_MS) {
                        Dispatcher.retry(this, outboxId)
                    }
                } else {
                    stopIfIdle(startId)
                }
            }

            ACTION_AUTO_RETRY -> {
                val outboxId = intent.getLongExtra(EXTRA_OUTBOX_ID, -1L)
                if (outboxId >= 0) {
                    enqueueWithWakeLock("auto-retry-$outboxId", timeoutMs = SMS_WAKELOCK_MS) {
                        Dispatcher.retryIfSafe(this, outboxId)
                    }
                } else {
                    stopIfIdle(startId)
                }
            }

            ACTION_AUTO_CUT -> {
                val sessionId = intent.getStringExtra(EXTRA_SESSION_ID)
                val ringStartedAt = intent.getLongExtra(EXTRA_RING_STARTED_AT, 0L)
                if (!sessionId.isNullOrBlank()) {
                    scheduleAutoCutTask(sessionId, ringStartedAt)
                } else {
                    stopIfIdle(startId)
                }
            }

            ACTION_TOGGLE_PAUSE -> {
                val now = System.currentTimeMillis()
                val db = Db.get(this)
                if (Settings.isEffectivelyPaused(this, now)) {
                    db.setSetting(Settings.MASTER_ENABLED, "1")
                    db.setSetting(Settings.PAUSE_UNTIL, "0")
                } else {
                    db.setSetting(Settings.PAUSE_UNTIL, (now + 60 * 60 * 1000L).toString())
                    AlarmScheduler.cancelPendingDispatches(this)
                }
                val newLine = statusLine()
                lastStatusLine = newLine
                Notifications.updateWatchdog(this, newLine)
                requestTileRefresh(this)
                ModeSwitcher.requestModeTileRefresh(this)
                ReplyXWidgetProvider.refreshAll(this)
                ReplyXModeWidgetProvider.refreshAll(this)
                stopIfIdle(startId)
            }

            ACTION_REFRESH -> {
                val newLine = statusLine()
                if (newLine != lastStatusLine) {
                    lastStatusLine = newLine
                    Notifications.updateWatchdog(this, newLine)
                }
                stopIfIdle(startId)
            }

            else -> stopIfIdle(startId)
        }

        return START_NOT_STICKY
    }

    private fun enqueueWithWakeLock(tag: String, timeoutMs: Long, block: () -> Unit) {
        activeJobs.incrementAndGet()
        Notifications.updateWatchdog(this, statusLine())
        serialWorker.execute {
            try {
                runWithWakeLock(this, tag, timeoutMs, block)
            } finally {
                if (activeJobs.decrementAndGet() <= 0) {
                    activeJobs.set(0)
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    Notifications.clearWatchdogCache()
                    stopSelfResult(lastStartId.get())
                } else {
                    Notifications.updateWatchdog(this, statusLine())
                }
            }
        }
    }

    private fun stopIfIdle(startId: Int) {
        if (activeJobs.get() <= 0) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            Notifications.clearWatchdogCache()
            stopSelfResult(startId)
        }
    }

    @Synchronized
    private fun scheduler(): ScheduledExecutorService =
        autoCutScheduler ?: Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "ReplyX-autocut").apply { isDaemon = true }
        }.also { autoCutScheduler = it }

    private fun scheduleAutoCutTask(sessionId: String, ringStartedAt: Long) {
        if (lastAutoCutSessionId == sessionId) {
            stopIfIdle(lastStartId.get())
            return
        }
        lastAutoCutSessionId = sessionId

        val anchor = if (ringStartedAt > 0L) ringStartedAt else System.currentTimeMillis()
        val delayMs = (anchor + Settings.AUTO_CUT_DELAY_MS - System.currentTimeMillis())
            .coerceIn(0L, Settings.AUTO_CUT_DELAY_MS)

        activeJobs.incrementAndGet()
        Notifications.updateWatchdog(this, statusLine())

        val pm = getSystemService(PowerManager::class.java)
        val lock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "autoreply:autocut-$sessionId")?.apply {
            setReferenceCounted(false)
        }
        lock?.acquire(delayMs + 5_000L)

        scheduler().schedule({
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
                if (activeJobs.decrementAndGet() <= 0) {
                    activeJobs.set(0)
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    Notifications.clearWatchdogCache()
                    stopSelfResult(lastStartId.get())
                } else {
                    Notifications.updateWatchdog(this, statusLine())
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

        val pending = activeJobs.get()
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
        autoCutScheduler?.shutdownNow()
        autoCutScheduler = null
        super.onDestroy()
    }

    companion object {
        private const val TAG = "WatchdogService"
        private const val SMS_WAKELOCK_MS = 35_000L
        private const val LONG_WAKELOCK_MS = 75_000L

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

        internal fun runWithWakeLock(
            context: Context,
            tag: String,
            timeoutMs: Long = SMS_WAKELOCK_MS,
            block: () -> Unit,
        ) {
            val pm = context.getSystemService(PowerManager::class.java)
            val lock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "autoreply:$tag")?.apply {
                setReferenceCounted(false)
            }
            lock?.acquire(timeoutMs)
            try {
                block()
            } catch (e: Exception) {
                AppLog.e(TAG, "work '$tag' failed", e)
                Db.get(context).logHealth("work_failed", "$tag: ${e.message}")
            } finally {
                if (lock != null && lock.isHeld) {
                    try {
                        lock.release()
                    } catch (_: RuntimeException) {
                        // Already released by safety timeout.
                    }
                }
            }
        }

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

        private fun startOrFallback(
            context: Context,
            intent: Intent,
            tag: String,
            timeoutMs: Long = SMS_WAKELOCK_MS,
            fallback: () -> Unit,
        ) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (e: Exception) {
                AppLog.w(TAG, "foreground service deferred ($tag), executing asynchronously", e)
                Db.get(context).logHealth("watchdog_start_refused", e.message)
                AppExecutors.io.execute {
                    runWithWakeLock(context.applicationContext, "fallback-$tag", timeoutMs, fallback)
                }
            }
        }

        /**
         * Compatibility no-op for idle callers: ReplyX uses event-driven receivers + AlarmManager
         * while idle and only launches the foreground service during active dispatches/retries.
         */
        fun ensureRunning(context: Context) {
            if (!Settings.bool(context, Settings.MASTER_ENABLED, true)) {
                stop(context)
            }
        }

        fun stop(context: Context) {
            try {
                context.stopService(Intent(context, WatchdogService::class.java))
            } catch (_: Exception) {
                // Service may not be running.
            }
            Notifications.clearWatchdogCache()
            requestTileRefresh(context)
            ModeSwitcher.requestModeTileRefresh(context)
            ReplyXWidgetProvider.refreshAll(context)
            ReplyXModeWidgetProvider.refreshAll(context)
        }

        fun dispatch(context: Context, callId: Long) {
            startOrFallback(
                context = context,
                intent = Intent(context, WatchdogService::class.java)
                    .setAction(ACTION_DISPATCH)
                    .putExtra(EXTRA_CALL_ID, callId),
                tag = "dispatch-$callId",
                timeoutMs = LONG_WAKELOCK_MS,
            ) { Dispatcher.dispatch(context.applicationContext, callId) }
        }

        fun retry(context: Context, outboxId: Long) {
            startOrFallback(
                context = context,
                intent = Intent(context, WatchdogService::class.java)
                    .setAction(ACTION_RETRY)
                    .putExtra(EXTRA_OUTBOX_ID, outboxId),
                tag = "retry-$outboxId",
                timeoutMs = LONG_WAKELOCK_MS,
            ) { Dispatcher.retry(context.applicationContext, outboxId) }
        }

        fun autoRetry(context: Context, outboxId: Long) {
            startOrFallback(
                context = context,
                intent = Intent(context, WatchdogService::class.java)
                    .setAction(ACTION_AUTO_RETRY)
                    .putExtra(EXTRA_OUTBOX_ID, outboxId),
                tag = "auto-retry-$outboxId",
                timeoutMs = SMS_WAKELOCK_MS,
            ) { Dispatcher.retryIfSafe(context.applicationContext, outboxId) }
        }

        fun scheduleAutoCut(context: Context, sessionId: String, ringStartedAt: Long) {
            startOrFallback(
                context = context,
                intent = Intent(context, WatchdogService::class.java)
                    .setAction(ACTION_AUTO_CUT)
                    .putExtra(EXTRA_SESSION_ID, sessionId)
                    .putExtra(EXTRA_RING_STARTED_AT, ringStartedAt),
                tag = "autocut-$sessionId",
                timeoutMs = SMS_WAKELOCK_MS,
            ) {
                AppLog.w(TAG, "auto-cut service start refused for $sessionId")
            }
        }
    }
}
