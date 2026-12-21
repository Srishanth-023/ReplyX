package arm.sri.cbe

import android.content.Context

/** Typed access to the settings table, plus the vocabulary the UI and engine share. */
object Settings {
    const val MASTER_ENABLED = "master_enabled"
    const val PAUSE_UNTIL = "pause_until"
    const val DEFAULT_DELAY_SECONDS = "default_delay_seconds"
    const val DEFAULT_SMS_MESSAGE = "default_sms_message"
    const val DEFAULT_SMS_ENABLED = "default_sms_enabled"
    const val DEFAULT_CHANNEL = "default_channel"
    const val COUNTER_RESET_MODE = "counter_reset_mode"
    const val QUIET_ENABLED = "quiet_enabled"
    const val QUIET_START = "quiet_start"
    const val QUIET_END = "quiet_end"
    const val DAILY_SUMMARY_ENABLED = "daily_summary_enabled"
    const val DAILY_SUMMARY_MINUTE = "daily_summary_minute"
    const val THEME = "theme"
    const val WHATSAPP_MODE = "whatsapp_mode"
    const val BRIDGE_URL = "bridge_url"
    const val BRIDGE_TOKEN = "bridge_token"
    const val BRIDGE_DEVICE_ID = "bridge_device_id"
    const val BRIDGE_SESSION_ID = "bridge_session_id"
    const val DEFAULT_COUNTRY_CODE = "default_country_code"
    const val DEDUPE_MINUTES = "dedupe_minutes"
    const val LIST_MODE = "list_mode"
    const val SIM_SUBSCRIPTION_ID = "sim_subscription_id"
    const val SETUP_COMPLETE = "setup_complete"

    // New non-WhatsApp reliability, safety, privacy, and rule settings.
    const val AUTO_CUT_ON_SCHEDULE = "auto_cut_on_schedule"
    const val REPLY_ON_REJECTED = "reply_on_rejected"
    const val REPLY_EXPIRY_MINUTES = "reply_expiry_minutes"
    const val RULE_PRIORITY_MODE = "rule_priority_mode"
    const val AVAILABILITY_REASON = "availability_reason"
    const val FALLBACK_NAME = "fallback_name"
    const val CALLBACK_ETA_MINUTES = "callback_eta_minutes"
    const val MAX_REPLIES_PER_NUMBER_DAY = "max_replies_per_number_day"
    const val MAX_SMS_PER_DAY = "max_sms_per_day"
    const val AUTO_RETRY_SMS = "auto_retry_sms"
    const val NOTIFICATION_PRIVACY = "notification_privacy"
    const val HISTORY_RETENTION_DAYS = "history_retention_days"
    const val ACTIVE_MODE_ID = "active_mode_id"
    const val WHATSAPP_ENABLED = "whatsapp_enabled"
    const val WHATSAPP_FALLBACK_TO_SMS = "whatsapp_fallback_to_sms"
    const val BRIDGE_CONSENT_ACCEPTED = "bridge_consent_accepted"
    const val CALENDAR_MODE_ENABLED = "calendar_mode_enabled"
    const val CALENDAR_MODE_ID = "calendar_mode_id"
    const val DRIVING_MODE_ENABLED = "driving_mode_enabled"
    const val DRIVING_MODE_ID = "driving_mode_id"
    const val DRIVING_BT_ADDRESS = "driving_bt_address"
    const val DRIVING_BT_NAME = "driving_bt_name"
    const val DRIVING_CONNECTED = "driving_connected"
    const val AUTO_MODE_APPLIED = "auto_mode_applied"
    /** Counter reset modes — how far back "how many times has this person called" looks. */
    const val RESET_ON_ANSWERED = "answered"
    const val RESET_6H = "6h"
    const val RESET_12H = "12h"
    const val RESET_24H = "24h"
    const val RESET_7D = "7d"
    const val RESET_NEVER = "never"

    const val THEME_SYSTEM = "system"
    const val THEME_LIGHT = "light"
    const val THEME_DARK = "dark"

    const val WA_MODE_LOCAL = "local"
    const val WA_MODE_BRIDGE = "bridge"
    const val WA_MODE_DEVICE = "device"

    const val LIST_OFF = "off"
    const val LIST_BLOCK = "blocklist"
    const val LIST_ALLOW = "allowlist"

    const val PRIORITY_TIMED_FIRST = "timed_first"
    const val PRIORITY_MANUAL = "manual_order"

    const val PRIVACY_FULL = "full"
    const val PRIVACY_HIDE_DETAILS = "hide_details"

    const val SIM_DEFAULT = -1
    const val SIM_MATCH_INCOMING = -2
    const val AUTO_CUT_DELAY_MS = 6_000L

    fun bool(context: Context, key: String, fallback: Boolean = false): Boolean =
        Db.get(context).getSetting(key, if (fallback) "1" else "0") == "1"

    fun int(context: Context, key: String, fallback: Int): Int =
        Db.get(context).getSetting(key, fallback.toString()).toIntOrNull() ?: fallback

    fun long(context: Context, key: String, fallback: Long): Long =
        Db.get(context).getSetting(key, fallback.toString()).toLongOrNull() ?: fallback

    fun str(context: Context, key: String, fallback: String): String =
        Db.get(context).getSetting(key, fallback)

    /**
     * Resolves the effective country calling code (digits only, without '+').
     * When set to "auto" (or blank), dynamically detects from SIM -> Network -> Locale.
     */
    fun countryCode(context: Context, subscriptionId: Int = -1): String {
        val configured = str(context, DEFAULT_COUNTRY_CODE, "auto").trim()
        if (configured.isEmpty() || configured.equals("auto", ignoreCase = true)) {
            return PhoneNumbers.detectDeviceCountryCode(context, subscriptionId)
        }
        val digits = configured.filter { it.isDigit() }
        return digits.ifEmpty { PhoneNumbers.detectDeviceCountryCode(context, subscriptionId) }
    }

    /**
     * Returns true when automation is either switched off OR temporarily paused.
     * Automatically clears an expired [PAUSE_UNTIL] timestamp.
     */
    fun isEffectivelyPaused(context: Context, now: Long = System.currentTimeMillis()): Boolean {
        if (!bool(context, MASTER_ENABLED, true)) return true
        val pauseUntil = long(context, PAUSE_UNTIL, 0L)
        if (pauseUntil <= 0L) return false
        if (pauseUntil > now) return true
        Db.get(context).setSetting(PAUSE_UNTIL, "0")
        return false
    }

    fun pauseUntilMs(context: Context, now: Long = System.currentTimeMillis()): Long {
        val pauseUntil = long(context, PAUSE_UNTIL, 0L)
        if (pauseUntil <= now) {
            if (pauseUntil > 0L) Db.get(context).setSetting(PAUSE_UNTIL, "0")
            return 0L
        }
        return pauseUntil
    }

    /**
     * The window over which repeat calls are counted, in milliseconds, or null when the
     * mode is not a fixed window (answered / never).
     */
    fun counterWindowMs(mode: String): Long? = when (mode) {
        RESET_6H -> 6 * 60 * 60 * 1000L
        RESET_12H -> 12 * 60 * 60 * 1000L
        RESET_24H -> 24 * 60 * 60 * 1000L
        RESET_7D -> 7 * 24 * 60 * 60 * 1000L
        else -> null
    }

    /** True when [minuteOfDay] falls inside the configured quiet window (which may wrap midnight). */
    fun inQuietHours(context: Context, minuteOfDay: Int): Boolean {
        if (!bool(context, QUIET_ENABLED)) return false
        val start = int(context, QUIET_START, 1380)
        val end = int(context, QUIET_END, 480)
        return inMinuteWindow(minuteOfDay, start, end)
    }

    fun inMinuteWindow(minuteOfDay: Int, start: Int, end: Int): Boolean {
        if (start == end) return false
        return if (start < end) {
            minuteOfDay in start until end
        } else {
            minuteOfDay >= start || minuteOfDay < end
        }
    }
}
