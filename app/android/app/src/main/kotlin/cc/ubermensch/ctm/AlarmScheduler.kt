package cc.ubermensch.ctm

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar

/**
 * Schedules exact alarms for delayed missed-call replies, bounded SMS retries, and
 * daily summaries, with stale-reply expiration and reboot/timezone recovery.
 */
object AlarmScheduler {

    private const val TAG = "AlarmScheduler"
    private const val DAILY_SUMMARY_REQUEST = 10_000_000

    fun canScheduleExact(context: Context): Boolean {
        val am = context.getSystemService(AlarmManager::class.java)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) am.canScheduleExactAlarms() else true
    }

    fun scheduleDispatch(context: Context, missedCallId: Long, delayMs: Long) {
        val am = context.getSystemService(AlarmManager::class.java)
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
        context.getSystemService(AlarmManager::class.java)
            .cancel(dispatchIntent(context, missedCallId))
    }

    fun scheduleOutboxRetry(context: Context, outboxId: Long, delayMs: Long) {
        val am = context.getSystemService(AlarmManager::class.java)
        val triggerAt = System.currentTimeMillis() + delayMs.coerceAtLeast(5_000L)
        val pending = retryIntent(context, outboxId)
        try {
            if (canScheduleExact(context)) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
            } else {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
            }
        } catch (_: SecurityException) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
        }
    }

    private fun dispatchIntent(context: Context, missedCallId: Long): PendingIntent {
        val intent = Intent(context, MissedCallAlarmReceiver::class.java).apply {
            action = MissedCallAlarmReceiver.ACTION_DISPATCH
            putExtra(MissedCallAlarmReceiver.EXTRA_CALL_ID, missedCallId)
            data = android.net.Uri.parse("autoreply://dispatch/$missedCallId")
        }
        return PendingIntent.getBroadcast(
            context,
            "dispatch:$missedCallId".hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun retryIntent(context: Context, outboxId: Long): PendingIntent {
        val intent = Intent(context, MissedCallAlarmReceiver::class.java).apply {
            action = MissedCallAlarmReceiver.ACTION_RETRY_OUTBOX
            putExtra(MissedCallAlarmReceiver.EXTRA_OUTBOX_ID, outboxId)
            data = android.net.Uri.parse("autoreply://retry/$outboxId")
        }
        return PendingIntent.getBroadcast(
            context,
            "retry:$outboxId".hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    // ---- daily summary ------------------------------------------------------------

    fun scheduleDailySummary(context: Context) {
        val am = context.getSystemService(AlarmManager::class.java)
        val pending = dailySummaryIntent(context)

        if (!Settings.bool(context, Settings.DAILY_SUMMARY_ENABLED, true)) {
            am.cancel(pending)
            return
        }

        val minuteOfDay = Settings.int(context, Settings.DAILY_SUMMARY_MINUTE, 1260).coerceIn(0, 1439)
        val next = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, minuteOfDay / 60)
            set(Calendar.MINUTE, minuteOfDay % 60)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            if (timeInMillis <= System.currentTimeMillis()) add(Calendar.DAY_OF_YEAR, 1)
        }

        try {
            if (canScheduleExact(context)) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.timeInMillis, pending)
            } else {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.timeInMillis, pending)
            }
        } catch (_: SecurityException) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.timeInMillis, pending)
        }
        AppLog.i(TAG, "daily summary scheduled for ${next.time}")
    }

    private fun dailySummaryIntent(context: Context): PendingIntent {
        val intent = Intent(context, DailySummaryReceiver::class.java)
            .setAction("cc.ubermensch.ctm.DAILY_SUMMARY")
        return PendingIntent.getBroadcast(
            context,
            DAILY_SUMMARY_REQUEST,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /**
     * Re-arms alarms after reboot, app update, or clock/timezone changes.
     * Expires stale scheduled calls instead of dumping old replies after downtime.
     */
    fun rescheduleAll(context: Context) {
        scheduleDailySummary(context)

        val db = Db.get(context)
        val retentionDays = Settings.int(context, Settings.HISTORY_RETENTION_DAYS, 0)
        if (retentionDays > 0) {
            db.pruneExpiredHistory(retentionDays)
        }

        val now = System.currentTimeMillis()
        // Reset any interrupted dispatching rows older than 5 minutes back to scheduled/expired.
        db.writableDatabase.update(
            "missed_calls",
            ContentValues().apply { put("state", Db.STATE_SCHEDULED) },
            "state = ? AND occurred_at < ?",
            arrayOf(Db.STATE_DISPATCHING, (now - 5 * 60_000L).toString()),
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

        val delayMs = Settings.int(context, Settings.DEFAULT_DELAY_SECONDS, 0) * 1000L
        db.readableDatabase.rawQuery(
            "SELECT id, occurred_at FROM missed_calls WHERE state = ?",
            arrayOf(Db.STATE_SCHEDULED),
        ).use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                val due = c.getLong(1) + delayMs
                scheduleDispatch(context, id, if (due > now) due - now else 5_000L)
            }
        }
    }
}
