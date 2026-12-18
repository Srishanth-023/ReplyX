package cc.ubermensch.ctm

import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.service.quicksettings.TileService
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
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

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        Notifications.ensureChannels(this)
        startForeground(Notifications.ID_WATCHDOG, Notifications.watchdog(this, statusLine()))
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        lastStartId.set(startId)
        startForeground(Notifications.ID_WATCHDOG, Notifications.watchdog(this, statusLine()))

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
                Notifications.updateWatchdog(this, statusLine())
                requestTileRefresh(this)
                ReplyXWidgetProvider.refreshAll(this)
                stopIfIdle(startId)
            }

            ACTION_REFRESH -> {
                Notifications.updateWatchdog(this, statusLine())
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

    private fun statusLine(): String {
        val now = System.currentTimeMillis()
        if (!Settings.bool(this, Settings.MASTER_ENABLED, true)) return "Paused"
        val pauseUntil = Settings.pauseUntilMs(this, now)
        if (pauseUntil > 0L) {
            val until = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(pauseUntil))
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

        return if (sent == 0) "No replies sent today" else "$sent sent today"
    }

    companion object {
        private const val TAG = "WatchdogService"
        private const val SMS_WAKELOCK_MS = 35_000L
        private const val LONG_WAKELOCK_MS = 75_000L

        const val ACTION_DISPATCH = "cc.ubermensch.ctm.DISPATCH"
        const val ACTION_RETRY = "cc.ubermensch.ctm.RETRY"
        const val ACTION_AUTO_RETRY = "cc.ubermensch.ctm.AUTO_RETRY"
        const val ACTION_REFRESH = "cc.ubermensch.ctm.REFRESH"
        const val ACTION_TOGGLE_PAUSE = "cc.ubermensch.ctm.TOGGLE_PAUSE"
        const val EXTRA_CALL_ID = "call_id"
        const val EXTRA_OUTBOX_ID = "outbox_id"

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
            ReplyXWidgetProvider.refreshAll(context)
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
    }
}
