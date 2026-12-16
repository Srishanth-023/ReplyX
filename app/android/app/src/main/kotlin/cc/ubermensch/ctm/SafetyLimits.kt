package cc.ubermensch.ctm

import android.content.Context

/**
 * Prevents automated reply loops, excessive messaging to a single caller, and runaway
 * daily SMS usage.
 */
object SafetyLimits {

    fun check(context: Context, e164: String, nowMs: Long = System.currentTimeMillis()): String? {
        val parsed = PhoneNumbers.classify(
            raw = "+$e164",
            defaultCountryCode = Settings.countryCode(context),
            context = context,
        )
        if (!parsed.isReplyAllowed) {
            return parsed.blockReason ?: "destination is not eligible for automated replies"
        }

        if (PhoneNumbers.isOwnDeviceNumber(context, e164)) {
            return "destination matches own device number"
        }

        val dayStart = Stats.startOfDay(nowMs)
        val db = Db.get(context).readableDatabase

        val perNumberLimit = Settings.int(context, Settings.MAX_REPLIES_PER_NUMBER_DAY, 5)
        if (perNumberLimit > 0) {
            val countForCaller = db.rawQuery(
                """
                SELECT COUNT(*) FROM outbox
                WHERE to_e164 = ? AND scheduled_at >= ? AND status IN (?, ?, ?, ?, ?)
                """.trimIndent(),
                arrayOf(
                    e164,
                    dayStart.toString(),
                    Db.STATUS_PENDING,
                    Db.STATUS_SUBMITTED,
                    Db.STATUS_PARTIALLY_SENT,
                    Db.STATUS_SENT,
                    Db.STATUS_DELIVERED,
                ),
            ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }

            if (countForCaller >= perNumberLimit) {
                return "daily per-caller reply limit ($perNumberLimit) reached"
            }
        }

        val globalDailyCap = Settings.int(context, Settings.MAX_SMS_PER_DAY, 50)
        if (globalDailyCap > 0) {
            val totalToday = db.rawQuery(
                """
                SELECT COUNT(*) FROM outbox
                WHERE channel = ? AND scheduled_at >= ? AND status IN (?, ?, ?, ?, ?)
                """.trimIndent(),
                arrayOf(
                    Db.CHANNEL_SMS,
                    dayStart.toString(),
                    Db.STATUS_PENDING,
                    Db.STATUS_SUBMITTED,
                    Db.STATUS_PARTIALLY_SENT,
                    Db.STATUS_SENT,
                    Db.STATUS_DELIVERED,
                ),
            ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }

            if (totalToday >= globalDailyCap) {
                return "daily SMS cap ($globalDailyCap) reached"
            }
        }

        return null
    }
}
