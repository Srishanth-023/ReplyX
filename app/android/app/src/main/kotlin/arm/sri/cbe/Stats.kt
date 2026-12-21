package arm.sri.cbe

import android.content.Context
import org.json.JSONObject
import java.util.Calendar

/** Counters for Home, Log, ongoing notification, operational health, and daily summary. */
object Stats {

    fun startOfToday(): Long = startOfDay(System.currentTimeMillis())

    fun startOfDay(at: Long): Long = Calendar.getInstance().apply {
        timeInMillis = at
        set(Calendar.HOUR_OF_DAY, 0)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }.timeInMillis

    data class DayCounts(
        val missed: Int,
        val sent: Int,
        val failed: Int,
        val cancelled: Int,
        val skipped: Int,
    ) {
        val handled: Int get() = sent
    }

    fun counts(context: Context, from: Long, to: Long): DayCounts {
        val db = Db.get(context).readableDatabase

        var missed = 0
        var cancelled = 0
        var skipped = 0
        db.rawQuery(
            """
            SELECT
              COUNT(*),
              COALESCE(SUM(CASE WHEN state = ? THEN 1 ELSE 0 END), 0),
              COALESCE(SUM(CASE WHEN state = ? THEN 1 ELSE 0 END), 0)
            FROM missed_calls
            WHERE occurred_at >= ? AND occurred_at < ?
            """.trimIndent(),
            arrayOf(Db.STATE_CANCELLED, Db.STATE_SKIPPED, from.toString(), to.toString()),
        ).use { c ->
            if (c.moveToFirst()) {
                missed = c.getInt(0)
                cancelled = c.getInt(1)
                skipped = c.getInt(2)
            }
        }

        var sent = 0
        var failed = 0
        db.rawQuery(
            """
            SELECT
              COALESCE(SUM(CASE WHEN status IN (?, ?, ?, ?) THEN 1 ELSE 0 END), 0),
              COALESCE(SUM(CASE WHEN status = ? THEN 1 ELSE 0 END), 0)
            FROM outbox
            WHERE scheduled_at >= ? AND scheduled_at < ?
            """.trimIndent(),
            arrayOf(
                Db.STATUS_SENT,
                Db.STATUS_DELIVERED,
                Db.STATUS_PARTIALLY_SENT,
                Db.STATUS_PARTIALLY_DELIVERED,
                Db.STATUS_FAILED,
                from.toString(),
                to.toString(),
            ),
        ).use { c ->
            if (c.moveToFirst()) {
                sent = c.getInt(0)
                failed = c.getInt(1)
            }
        }

        return DayCounts(
            missed = missed,
            sent = sent,
            failed = failed,
            cancelled = cancelled,
            skipped = skipped,
        )
    }

    fun today(context: Context): DayCounts {
        val start = startOfToday()
        return counts(context, start, start + 24 * 60 * 60 * 1000L)
    }

    fun asJson(counts: DayCounts): JSONObject = JSONObject()
        .put("missed", counts.missed)
        .put("sent", counts.sent)
        .put("failed", counts.failed)
        .put("cancelled", counts.cancelled)
        .put("skipped", counts.skipped)

    fun health(
        context: Context,
        smsAvailable: Boolean = SmsSender.canSend(context),
    ): JSONObject {
        val db = Db.get(context).readableDatabase
        val now = System.currentTimeMillis()
        val since = now - 24 * 60 * 60 * 1000L
        val weekSince = now - 7 * 24 * 60 * 60 * 1000L

        val kindCounts = HashMap<String, Int>()
        db.rawQuery(
            "SELECT kind, COUNT(*) FROM health_events WHERE created_at >= ? GROUP BY kind",
            arrayOf(since.toString()),
        ).use { c ->
            while (c.moveToNext()) {
                kindCounts[c.getString(0)] = c.getInt(1)
            }
        }

        val lastEvent = db.rawQuery(
            "SELECT kind, created_at FROM health_events ORDER BY created_at DESC LIMIT 1",
            null,
        ).use { c -> if (c.moveToFirst()) c.getString(0) to c.getLong(1) else null }

        val lastDispatchAt = db.rawQuery(
            "SELECT MAX(dispatched_at) FROM missed_calls WHERE state = ?",
            arrayOf(Db.STATE_DISPATCHED),
        ).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else null }

        val pendingOutbox = db.rawQuery(
            "SELECT COUNT(*) FROM outbox WHERE status IN (?, ?)",
            arrayOf(Db.STATUS_PENDING, Db.STATUS_SUBMITTED),
        ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }

        val pendingCallbacks = db.rawQuery(
            "SELECT COUNT(*) FROM missed_calls WHERE callback_done = 0 AND e164 IS NOT NULL AND occurred_at >= ?",
            arrayOf(weekSince.toString()),
        ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }

        val permsGranted = DeviceSetup.RUNTIME_PERMISSIONS
            .all { DeviceSetup.isGranted(context, it) }
        val batteryOk = DeviceSetup.ignoringBatteryOptimizations(context)
        val exactAlarmsOk = DeviceSetup.canScheduleExactAlarms(context)

        return JSONObject()
            .put("ringsSeen24h", kindCounts["ringing"] ?: 0)
            .put("alarmsFired24h", kindCounts["alarm_fired"] ?: 0)
            .put("watchdogRestarts24h", kindCounts["watchdog_started"] ?: 0)
            .put("startRefusals24h", kindCounts["watchdog_start_refused"] ?: 0)
            .put("inexactAlarms24h", kindCounts["inexact_alarm"] ?: 0)
            .put("lastEventKind", lastEvent?.first ?: JSONObject.NULL)
            .put("lastEventAt", lastEvent?.second ?: JSONObject.NULL)
            .put("lastDispatchAt", lastDispatchAt ?: JSONObject.NULL)
            .put("pendingOutbox", pendingOutbox)
            .put("pendingCallbacks", pendingCallbacks)
            .put("smsReady", smsAvailable)
            .put("permissionsGranted", permsGranted)
            .put("batteryUnrestricted", batteryOk)
            .put("exactAlarms", exactAlarmsOk)
    }
}
