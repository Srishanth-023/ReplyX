package arm.sri.cbe

import android.content.Context
import java.text.DateFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Deterministic, safe placeholder substitution for SMS and auto-reply templates.
 * Only substitutes explicitly configured or caller-safe values.
 */
object TemplateEngine {

    val SUPPORTED_PLACEHOLDERS = setOf(
        "name",
        "time",
        "date",
        "callback_time",
        "reason",
        "attempt",
        "return_time",
        "day",
    )

    private val TOKEN_REGEX = Regex("\\{([a-zA-Z0-9_]+)\\}")

    data class ContextData(
        val contactName: String?,
        val nowMs: Long,
        val attemptIndex: Int,
        val callbackEtaMinutes: Int,
        val availabilityReason: String,
        val fallbackName: String = "there",
    )

    fun fromSettings(
        context: Context,
        contactName: String?,
        nowMs: Long = System.currentTimeMillis(),
        attemptIndex: Int = 1,
    ): ContextData = ContextData(
        contactName = contactName,
        nowMs = nowMs,
        attemptIndex = attemptIndex,
        callbackEtaMinutes = Settings.int(context, Settings.CALLBACK_ETA_MINUTES, 15).coerceIn(1, 720),
        availabilityReason = Settings.str(context, Settings.AVAILABILITY_REASON, "in a meeting")
            .trim()
            .ifEmpty { "busy" },
        fallbackName = Settings.str(context, Settings.FALLBACK_NAME, "there")
            .trim()
            .ifEmpty { "there" },
    )

    fun render(template: String, data: ContextData): String {
        if (!template.contains('{')) return template
        val firstName = data.contactName
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?.split(Regex("\\s+"))
            ?.firstOrNull()
            ?: data.fallbackName.trim().ifEmpty { "there" }

        val timeStr = SimpleDateFormat("h:mm a", Locale.getDefault()).format(Date(data.nowMs))
        val dateStr = DateFormat.getDateInstance(DateFormat.MEDIUM, Locale.getDefault())
            .format(Date(data.nowMs))
        val callbackStr = SimpleDateFormat("h:mm a", Locale.getDefault())
            .format(Date(data.nowMs + data.callbackEtaMinutes * 60_000L))

        return TOKEN_REGEX.replace(template) { match ->
            when (match.groupValues[1].lowercase(Locale.US)) {
                "name" -> firstName
                "time" -> timeStr
                "date" -> dateStr
                "callback_time", "return_time" -> callbackStr
                "day" -> SimpleDateFormat("EEEE", Locale.getDefault()).format(Date(data.nowMs))
                "reason" -> data.availabilityReason
                "attempt" -> data.attemptIndex.toString()
                else -> match.value
            }
        }
    }

    /** Returns any unrecognized `{token}` names so editors can warn the user. */
    fun unknownPlaceholders(template: String): List<String> =
        TOKEN_REGEX.findAll(template)
            .map { it.groupValues[1].lowercase(Locale.US) }
            .filter { it !in SUPPORTED_PLACEHOLDERS }
            .distinct()
            .toList()
}
