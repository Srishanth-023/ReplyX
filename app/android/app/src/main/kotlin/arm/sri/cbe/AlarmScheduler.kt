package arm.sri.cbe

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar

/**
 * Schedules alarms for delayed missed-call replies, inexact transient SMS retries, and
 * non-wakeup daily summaries, using namespace-partitioned PendingIntents and durable cleanup.
 */
object AlarmScheduler {

    private const val TAG = "AlarmScheduler"
    private const val NS_DISPATCH = 0x1000_0000
    private const val NS_RETRY = 0x2000_0000
    private const val DAILY_SUMMARY_REQUEST = 0x5000_0000
    private const val ID_MASK = 0x0FFF_FFFFL

    internal fun dispatchRequestCode(missedCallId: Long): Int =
        NS_DISPATCH or (missedCallId and ID_MASK).toInt()

    internal fun retryRequestCode(outboxId: Long): Int =
        NS_RETRY or (outboxId and ID_MASK).toInt()

    fun canScheduleExact(context: Context): Boolean {
        val am = context.getSystemService(AlarmManager::class.java)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) am.canScheduleExactAlarms() else true
    }

    fun scheduleDispatch(context: Context, missedCallId: Long, delayMs: Long) {
        val am = context.getSystemService(AlarmManager::class.java) ?: return
        val triggerAt = System.currentTimeMillis() + delayMs.coerceAtLeast(0L)
        val pending = dispatchIntent(context, missedCallId)

        try {
            if (canScheduleExact(context)) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
            } else {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
                Db.get(context).logHealth("inexact_alarm", "exact alarm permission missing")
            }
        } catch (e: SecurityException) {
            AppLog.w(TAG, "exact alarm refused, falling back", e)
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
        }
    }

    fun cancelDispatch(context: Context, missedCallId: Long) {
        val am = context.getSystemService(AlarmManager::class.java) ?: return
        val existing = PendingIntent.getBroadcast(
            context,
            dispatchRequestCode(missedCallId),
            dispatchRawIntent(context, missedCallId),
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        ) ?: return
        am.cancel(existing)
        existing.cancel()
    }

    fun scheduleOutboxRetry(context: Context, outboxId: Long, delayMs: Long) {
        val am = context.getSystemService(AlarmManager::class.java) ?: return
        val triggerAt = System.currentTimeMillis() + delayMs.coerceAtLeast(5_000L)
        val pending = retryIntent(context, outboxId)
        // Transient carrier/radio retries use Doze-friendly inexact wakeup alarms to avoid unnecessary radio wakes.
        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
    }

    fun cancelOutboxRetry(context: Context, outboxId: Long) {
        val am = context.getSystemService(AlarmManager::class.java) ?: return
        val existing = PendingIntent.getBroadcast(
            context,
            retryRequestCode(outboxId),
            retryRawIntent(context, outboxId),
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        ) ?: return
        am.cancel(existing)
        existing.cancel()
    }

    /** Cancels pending scheduled missed-call dispatch alarms (e.g. when pausing). */
    fun cancelPendingDispatches(context: Context) {
        val db = Db.get(context).readableDatabase
        db.rawQuery(
            "SELECT id FROM missed_calls WHERE state = ?",
            arrayOf(Db.STATE_SCHEDULED),
        ).use { c ->
            while (c.moveToNext()) {
                cancelDispatch(context, c.getLong(0))
            }
        }
    }

    /** Cancels both pending dispatches and pending retry alarms when ReplyX is switched off. */
    fun cancelPendingWork(context: Context) {
        cancelPendingDispatches(context)
        val db = Db.get(context).readableDatabase
        db.rawQuery(
            "SELECT id FROM outbox WHERE status = ? AND next_retry_at IS NOT NULL",
            arrayOf(Db.STATUS_FAILED),
        ).use { c ->
            while (c.moveToNext()) {
                cancelOutboxRetry(context, c.getLong(0))
            }
        }
    }

    private fun dispatchRawIntent(context: Context, missedCallId: Long): Intent =
        Intent(context, MissedCallAlarmReceiver::class.java).apply {
            action = MissedCallAlarmReceiver.ACTION_DISPATCH
            putExtra(MissedCallAlarmReceiver.EXTRA_CALL_ID, missedCallId)
            data = android.net.Uri.parse("replyx://dispatch/$missedCallId")
        }

    private fun dispatchIntent(context: Context, missedCallId: Long): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            dispatchRequestCode(missedCallId),
            dispatchRawIntent(context, missedCallId),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    private fun retryRawIntent(context: Context, outboxId: Long): Intent =
        Intent(context, MissedCallAlarmReceiver::class.java).apply {
            action = MissedCallAlarmReceiver.ACTION_RETRY_OUTBOX
            putExtra(MissedCallAlarmReceiver.EXTRA_OUTBOX_ID, outboxId)
            data = android.net.Uri.parse("replyx://retry/$outboxId")
        }

    private fun retryIntent(context: Context, outboxId: Long): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            retryRequestCode(outboxId),
            retryRawIntent(context, outboxId),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    // ---- daily summary ------------------------------------------------------------

    fun scheduleDailySummary(context: Context) {
        val am = context.getSystemService(AlarmManager::class.java) ?: return
        val raw = dailySummaryRawIntent(context)

        if (!Settings.bool(context, Settings.DAILY_SUMMARY_ENABLED, true)) {
            val existing = PendingIntent.getBroadcast(
                context,
                DAILY_SUMMARY_REQUEST,
                raw,
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
            )
            if (existing != null) {
                am.cancel(existing)
                existing.cancel()
            }
            return
        }

        val pending = PendingIntent.getBroadcast(
            context,
            DAILY_SUMMARY_REQUEST,
            raw,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val minuteOfDay = Settings.int(context, Settings.DAILY_SUMMARY_MINUTE, 1260).coerceIn(0, 1439)
        val next = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, minuteOfDay / 60)
            set(Calendar.MINUTE, minuteOfDay % 60)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            if (timeInMillis <= System.currentTimeMillis()) add(Calendar.DAY_OF_YEAR, 1)
        }

        // Daily summary is non-urgent: use non-wakeup RTC so Doze is not broken overnight.
        am.setAndAllowWhileIdle(AlarmManager.RTC, next.timeInMillis, pending)
        AppLog.d(TAG, "daily summary scheduled (RTC inexact) for ${next.time}", context)
    }

    private fun dailySummaryRawIntent(context: Context): Intent =
        Intent(context, DailySummaryReceiver::class.java)
            .setAction("arm.sri.cbe.DAILY_SUMMARY")

    /**
     * Re-arms alarms after reboot, app update, or clock/timezone changes.
     * Preserves per-rule [dispatch_due_at], expires stale scheduled calls, marks
     * interrupted dispatching outbox rows safely, and avoids re-arming dispatches when off.
     */
    fun rescheduleAll(context: Context, now: Long = System.currentTimeMillis()) {
        scheduleDailySummary(context)

        val db = Db.get(context)
        val retentionDays = Settings.int(context, Settings.HISTORY_RETENTION_DAYS, 0)
        if (retentionDays > 0) {
            db.pruneExpiredHistory(retentionDays)
        }

        // Recover interrupted missed_calls dispatching rows (> 5m old) before expiry checks.
        db.writableDatabase.update(
            "missed_calls",
            ContentValues().apply { put("state", Db.STATE_SCHEDULED) },
            "state = ? AND occurred_at < ?",
            arrayOf(Db.STATE_DISPATCHING, (now - 5 * 60_000L).toString()),
        )

        // Mark abandoned dispatching outbox rows (> 5m old) as failed without auto-resending
        // because SMS submission may have occurred right before process death.
        db.writableDatabase.update(
            "outbox",
            ContentValues().apply {
                put("status", Db.STATUS_FAILED)
                put("error", "interrupted during dispatch (status uncertain)")
                putNull("next_retry_at")
            },
            "status = ? AND scheduled_at < ?",
            arrayOf(Db.STATUS_DISPATCHING, (now - 5 * 60_000L).toString()),
        )

        // Cancel expired scheduled replies before re-arming alarms.
        db.writableDatabase.update(
            "missed_calls",
            ContentValues().apply {
                put("state", Db.STATE_CANCELLED)
                put("cancel_reason", "expired after downtime")
                put("explanation", "Cancelled: expired after extended downtime")
            },
            "state = ? AND expires_at IS NOT NULL AND expires_at < ?",
            arrayOf(Db.STATE_SCHEDULED, now.toString()),
        )

        if (!Settings.bool(context, Settings.MASTER_ENABLED, true)) {
            cancelPendingWork(context)
            return
        }

        val defaultDelayMs = Settings.int(context, Settings.DEFAULT_DELAY_SECONDS, 0) * 1000L
        db.readableDatabase.rawQuery(
            "SELECT id, occurred_at, dispatch_due_at FROM missed_calls WHERE state = ?",
            arrayOf(Db.STATE_SCHEDULED),
        ).use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                val due = if (!c.isNull(2)) c.getLong(2) else c.getLong(1) + defaultDelayMs
                scheduleDispatch(context, id, if (due > now) due - now else 5_000L)
            }
        }

        // Re-arm bounded SMS retry alarms that survived process death / reboot (up to 30m grace).
        val retryCutoff = now - 30 * 60_000L
        db.readableDatabase.rawQuery(
            """
            SELECT id, next_retry_at FROM outbox
            WHERE status = ? AND channel = ? AND next_retry_at IS NOT NULL AND next_retry_at >= ?
            """.trimIndent(),
            arrayOf(Db.STATUS_FAILED, Db.CHANNEL_SMS, retryCutoff.toString()),
        ).use { c ->
            while (c.moveToNext()) {
                val outboxId = c.getLong(0)
                val targetAt = c.getLong(1)
                scheduleOutboxRetry(context, outboxId, if (targetAt > now) targetAt - now else 5_000L)
            }
        }
    }
}
