package arm.sri.cbe

import android.content.Context
import java.io.File

/**
 * Resolved voicemail greeting to play or speak when answering a call.
 */
data class VoicemailGreeting(
    val source: String, // Settings.VM_MODE_RECORDING or Settings.VM_MODE_TTS
    val text: String,
    val filePath: String?,
    val label: String,
)

/**
 * Resolves whether voicemail should answer an incoming call and which greeting to use.
 *
 * Priority order (mirrors [RuleEngine.match]):
 * 1. Favorite caller (active mode message first, else selected general message)
 * 2. Active Mode mapped template
 * 3. Default voicemail greeting (own recording or text-to-voice)
 */
object VoicemailResolver {

    fun isEnabled(context: Context, now: Long = System.currentTimeMillis()): Boolean {
        if (!Settings.bool(context, Settings.VOICEMAIL_ENABLED, false)) return false
        if (Settings.isEffectivelyPaused(context, now)) return false
        return true
    }

    fun shouldAnswerForCall(
        context: Context,
        rawNumber: String?,
        now: Long = System.currentTimeMillis(),
    ): Boolean {
        if (!isEnabled(context, now)) return false

        val audience = Settings.str(context, Settings.VOICEMAIL_AUDIENCE, Settings.VM_AUDIENCE_ALL)
        val activeModeId = Settings.long(context, Settings.ACTIVE_MODE_ID, 0L)

        if (audience == Settings.VM_AUDIENCE_MODE_ONLY && activeModeId <= 0L) {
            return false
        }

        // Respect per-mode voicemail toggle when a mode is active.
        if (activeModeId > 0L) {
            val modeVmEnabled = Db.get(context).readableDatabase.rawQuery(
                "SELECT voicemail_enabled FROM modes WHERE id = ? LIMIT 1",
                arrayOf(activeModeId.toString()),
            ).use { c -> if (c.moveToFirst()) c.getInt(0) != 0 else true }
            if (!modeVmEnabled) return false
        }

        if (rawNumber.isNullOrBlank()) {
            // If caller ID isn't delivered at ring start, answer broadly only when configured for all
            // (or active mode). Wait for caller ID when restricted strictly to Favorites.
            return audience != Settings.VM_AUDIENCE_FAVORITES
        }

        val cc = Settings.countryCode(context)
        val parsed = PhoneNumbers.classify(rawNumber, cc, context)
        if (!parsed.isReplyAllowed || parsed.e164 == null) return false
        val e164 = parsed.e164
        if (PhoneNumbers.isOwnDeviceNumber(context, e164)) return false
        if (RuleEngine.listVeto(context, e164) != null) return false

        if (audience == Settings.VM_AUDIENCE_FAVORITES) {
            return findFavoriteId(context, e164, cc) != null
        }

        // Respect per-schedule/rule voicemail toggle when no favorite or active mode overrides it.
        if (findFavoriteId(context, e164, cc) == null && activeModeId <= 0L) {
            val matchedRule = findMatchingRule(context, e164, now, attemptIndex = 1)
            if (matchedRule != null && !matchedRule.voicemailEnabled) {
                return false
            }
        }

        return true
    }

    fun resolveGreeting(
        context: Context,
        e164: String?,
        contactName: String?,
        now: Long = System.currentTimeMillis(),
        attemptIndex: Int = 1,
    ): VoicemailGreeting {
        val activeModeId = Settings.long(context, Settings.ACTIVE_MODE_ID, 0L)
        val tplData = TemplateEngine.fromSettings(context, contactName, now, attemptIndex)

        if (!e164.isNullOrBlank()) {
            matchFavoriteGreeting(context, e164, activeModeId, tplData)?.let { return it }
        }

        if (activeModeId > 0L) {
            matchDirectModeGreeting(context, activeModeId, tplData)?.let { return it }
            matchModeTemplateGreeting(context, activeModeId, tplData)?.let { return it }
        }

        if (!e164.isNullOrBlank()) {
            matchRuleGreeting(context, e164, now, attemptIndex, tplData)?.let { return it }
        }

        return defaultGreeting(context, tplData)
    }

    private fun findMatchingRule(
        context: Context,
        e164: String,
        at: Long,
        attemptIndex: Int,
    ): StoredRule? {
        val cc = Settings.countryCode(context)
        val known = Contacts.isKnown(context, e164)
        val cal = java.util.Calendar.getInstance().apply { timeInMillis = at }
        val minuteOfDay = cal.get(java.util.Calendar.HOUR_OF_DAY) * 60 + cal.get(java.util.Calendar.MINUTE)
        val isoWeekday = RuleEngine.calendarToIsoWeekday(cal.get(java.util.Calendar.DAY_OF_WEEK))
        val inQuiet = Settings.inQuietHours(context, minuteOfDay)

        for (rule in RuleEngine.loadOrderedRules(context, enabledOnly = true)) {
            if (rule.pausedUntil != null && rule.pausedUntil > at) continue
            if (inQuiet && !rule.allowInQuietHours) continue
            if (rule.attemptMin != null && attemptIndex < rule.attemptMin) continue
            if (rule.attemptMax != null && attemptIndex > rule.attemptMax) continue
            if (rule.daysOfWeek != null && isoWeekday !in rule.daysOfWeek) continue
            if (rule.timeStart != null && rule.timeEnd != null &&
                !Settings.inMinuteWindow(minuteOfDay, rule.timeStart, rule.timeEnd)
            ) continue
            if (rule.specificNumbers.isNotEmpty() &&
                rule.specificNumbers.none { PhoneNumbers.sameNumber(it, e164, cc) }
            ) continue
            when (rule.contactFilter) {
                "known" -> if (!known) continue
                "unknown" -> if (known) continue
            }
            return rule
        }
        return null
    }

    private fun matchRuleGreeting(
        context: Context,
        e164: String,
        at: Long,
        attemptIndex: Int,
        tplData: TemplateEngine.ContextData,
    ): VoicemailGreeting? {
        val rule = findMatchingRule(context, e164, at, attemptIndex) ?: return null
        val vmText = rule.voicemailText?.trim()
        val vmFile = rule.voicemailFilePath
        val label = if (rule.timeStart != null && rule.timeEnd != null) {
            "Schedule · ${rule.name}"
        } else {
            "Rule · ${rule.name}"
        }

        return when (rule.voicemailGreetingMode) {
            Settings.VM_MODE_RECORDING -> {
                if (isPlayableFile(vmFile)) {
                    VoicemailGreeting(
                        source = Settings.VM_MODE_RECORDING,
                        text = "",
                        filePath = vmFile,
                        label = label,
                    )
                } else null
            }
            Settings.VM_MODE_TTS -> {
                if (!vmText.isNullOrEmpty()) {
                    VoicemailGreeting(
                        source = Settings.VM_MODE_TTS,
                        text = TemplateEngine.render(vmText, tplData),
                        filePath = null,
                        label = label,
                    )
                } else null
            }
            else -> {
                when {
                    isPlayableFile(vmFile) -> VoicemailGreeting(
                        source = Settings.VM_MODE_RECORDING,
                        text = "",
                        filePath = vmFile,
                        label = label,
                    )
                    !vmText.isNullOrEmpty() -> VoicemailGreeting(
                        source = Settings.VM_MODE_TTS,
                        text = TemplateEngine.render(vmText, tplData),
                        filePath = null,
                        label = label,
                    )
                    else -> null
                }
            }
        }
    }

    private fun findFavoriteId(context: Context, e164: String, countryCode: String): Pair<Long, String>? {
        Db.get(context).readableDatabase.rawQuery(
            "SELECT id, e164, display_name FROM favorites",
            null,
        ).use { c ->
            while (c.moveToNext()) {
                if (PhoneNumbers.sameNumber(c.getString(1), e164, countryCode)) {
                    return c.getLong(0) to c.getString(2)
                }
            }
        }
        return null
    }

    private fun matchFavoriteGreeting(
        context: Context,
        e164: String,
        activeModeId: Long,
        tplData: TemplateEngine.ContextData,
    ): VoicemailGreeting? {
        val cc = Settings.countryCode(context)
        val (favId, favName) = findFavoriteId(context, e164, cc) ?: return null
        val db = Db.get(context).readableDatabase

        var modeName: String? = null
        var body: String? = null
        var voicemailText: String? = null
        var voiceFile: String? = null

        if (activeModeId > 0L) {
            db.rawQuery(
                """
                SELECT fm.body, fm.voicemail_text, fm.voice_file_path, m.name
                FROM favorite_messages fm
                LEFT JOIN modes m ON m.id = fm.mode_id
                WHERE fm.favorite_id = ? AND fm.mode_id = ?
                ORDER BY fm.is_selected DESC, fm.id DESC
                LIMIT 1
                """.trimIndent(),
                arrayOf(favId.toString(), activeModeId.toString()),
            ).use { c ->
                if (c.moveToFirst()) {
                    body = c.strOrNull("body")
                    voicemailText = c.strOrNull("voicemail_text")
                    voiceFile = c.strOrNull("voice_file_path")
                    modeName = c.strOrNull("name")
                }
            }
        }

        if (body.isNullOrBlank() && voicemailText.isNullOrBlank() && !isPlayableFile(voiceFile)) {
            db.rawQuery(
                """
                SELECT body, voicemail_text, voice_file_path
                FROM favorite_messages
                WHERE favorite_id = ? AND mode_id IS NULL
                ORDER BY is_selected DESC, id DESC
                LIMIT 1
                """.trimIndent(),
                arrayOf(favId.toString()),
            ).use { c ->
                if (c.moveToFirst()) {
                    body = c.strOrNull("body")
                    voicemailText = c.strOrNull("voicemail_text")
                    voiceFile = c.strOrNull("voice_file_path")
                }
            }
        }

        val label = if (!modeName.isNullOrBlank()) {
            "Favorite · $favName ($modeName)"
        } else {
            "Favorite · $favName"
        }

        if (isPlayableFile(voiceFile)) {
            return VoicemailGreeting(
                source = Settings.VM_MODE_RECORDING,
                text = "",
                filePath = voiceFile,
                label = label,
            )
        }

        val rawText = voicemailText?.trim().takeUnless { it.isNullOrEmpty() }
            ?: body?.trim().takeUnless { it.isNullOrEmpty() }
            ?: return null

        return VoicemailGreeting(
            source = Settings.VM_MODE_TTS,
            text = TemplateEngine.render(rawText, tplData),
            filePath = null,
            label = label,
        )
    }

    private fun matchDirectModeGreeting(
        context: Context,
        activeModeId: Long,
        tplData: TemplateEngine.ContextData,
    ): VoicemailGreeting? {
        Db.get(context).readableDatabase.rawQuery(
            """
            SELECT name, voicemail_greeting_mode, voicemail_text, voicemail_file_path
            FROM modes
            WHERE id = ?
            LIMIT 1
            """.trimIndent(),
            arrayOf(activeModeId.toString()),
        ).use { c ->
            if (!c.moveToFirst()) return null
            val modeName = c.str("name")
            val vmMode = c.str("voicemail_greeting_mode", "inherit")
            val vmText = c.strOrNull("voicemail_text")?.trim()
            val vmFile = c.strOrNull("voicemail_file_path")
            val label = "Mode · $modeName"

            when (vmMode) {
                Settings.VM_MODE_RECORDING -> {
                    if (isPlayableFile(vmFile)) {
                        return VoicemailGreeting(
                            source = Settings.VM_MODE_RECORDING,
                            text = "",
                            filePath = vmFile,
                            label = label,
                        )
                    }
                }
                Settings.VM_MODE_TTS -> {
                    if (!vmText.isNullOrEmpty()) {
                        return VoicemailGreeting(
                            source = Settings.VM_MODE_TTS,
                            text = TemplateEngine.render(vmText, tplData),
                            filePath = null,
                            label = label,
                        )
                    }
                }
                else -> {
                    // Inherit: if a recording file is directly attached to the mode, prefer it.
                    if (isPlayableFile(vmFile)) {
                        return VoicemailGreeting(
                            source = Settings.VM_MODE_RECORDING,
                            text = "",
                            filePath = vmFile,
                            label = label,
                        )
                    }
                    if (!vmText.isNullOrEmpty()) {
                        return VoicemailGreeting(
                            source = Settings.VM_MODE_TTS,
                            text = TemplateEngine.render(vmText, tplData),
                            filePath = null,
                            label = label,
                        )
                    }
                }
            }
            return null
        }
    }

    private fun matchModeTemplateGreeting(
        context: Context,
        activeModeId: Long,
        tplData: TemplateEngine.ContextData,
    ): VoicemailGreeting? {
        Db.get(context).readableDatabase.rawQuery(
            """
            SELECT m.name, t.body, t.voice_file_path
            FROM modes m
            JOIN message_templates t ON t.mode_id = m.id
            WHERE m.id = ?
            LIMIT 1
            """.trimIndent(),
            arrayOf(activeModeId.toString()),
        ).use { c ->
            if (!c.moveToFirst()) return null
            val modeName = c.str("name")
            val body = c.str("body").trim()
            val voiceFile = c.strOrNull("voice_file_path")
            val label = "Mode · $modeName"

            if (isPlayableFile(voiceFile)) {
                return VoicemailGreeting(
                    source = Settings.VM_MODE_RECORDING,
                    text = "",
                    filePath = voiceFile,
                    label = label,
                )
            }
            if (body.isEmpty()) return null
            return VoicemailGreeting(
                source = Settings.VM_MODE_TTS,
                text = TemplateEngine.render(body, tplData),
                filePath = null,
                label = label,
            )
        }
    }

    private fun defaultGreeting(
        context: Context,
        tplData: TemplateEngine.ContextData,
    ): VoicemailGreeting {
        val mode = Settings.str(context, Settings.VOICEMAIL_GREETING_MODE, Settings.VM_MODE_TTS)
        val filePath = Settings.str(context, Settings.VOICEMAIL_GREETING_FILE, "").trim()

        if (mode == Settings.VM_MODE_RECORDING && isPlayableFile(filePath)) {
            return VoicemailGreeting(
                source = Settings.VM_MODE_RECORDING,
                text = "",
                filePath = filePath,
                label = "Default recording",
            )
        }

        val rawText = Settings.str(
            context,
            Settings.VOICEMAIL_GREETING_TEXT,
            Settings.DEFAULT_VOICEMAIL_GREETING,
        ).trim().ifEmpty { Settings.DEFAULT_VOICEMAIL_GREETING }

        return VoicemailGreeting(
            source = Settings.VM_MODE_TTS,
            text = TemplateEngine.render(rawText, tplData),
            filePath = null,
            label = "Default greeting",
        )
    }

    internal fun isPlayableFile(path: String?): Boolean {
        if (path.isNullOrBlank()) return false
        val f = File(path)
        return f.exists() && f.isFile && f.length() > 0L
    }
}
