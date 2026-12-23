package arm.sri.cbe

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

data class MatchedRule(
    val id: Long,
    val name: String,
    val channel: String,
    val messages: List<String>,
    val delaySeconds: Int?,
    val allowInQuietHours: Boolean = false,
)

data class StoredRule(
    val id: Long,
    val position: Int,
    val enabled: Boolean,
    val name: String,
    val attemptMin: Int?,
    val attemptMax: Int?,
    val timeStart: Int?,
    val timeEnd: Int?,
    val daysOfWeek: Set<Int>?, // ISO-8601 weekday: 1=Mon .. 7=Sun
    val allowInQuietHours: Boolean,
    val pausedUntil: Long?,
    val specificNumbers: List<String>,
    val contactFilter: String,
    val channel: String,
    val delaySeconds: Int?,
    val messages: List<String>,
)

/**
 * Deterministic rule evaluation engine, conflict detector, and dry-run simulator.
 */
object RuleEngine {

    fun attemptIndex(context: Context, e164: String, occurredAt: Long): Int {
        val mode = Settings.str(context, Settings.COUNTER_RESET_MODE, Settings.RESET_ON_ANSWERED)

        val boundary: Long = when (mode) {
            Settings.RESET_NEVER -> 0L
            Settings.RESET_ON_ANSWERED ->
                CallLogReader.lastConversationAt(context, e164)?.plus(1) ?: 0L
            else -> occurredAt - (Settings.counterWindowMs(mode) ?: 0L)
        }

        val db = Db.get(context)
        db.readableDatabase.rawQuery(
            """
            SELECT COUNT(*) FROM missed_calls
            WHERE e164 = ? AND occurred_at >= ? AND occurred_at <= ?
            """.trimIndent(),
            arrayOf(e164, boundary.toString(), occurredAt.toString()),
        ).use { c ->
            return if (c.moveToFirst()) maxOf(1, c.getInt(0)) else 1
        }
    }

    fun loadOrderedRules(context: Context, enabledOnly: Boolean = true): List<StoredRule> {
        val priorityMode = Settings.str(context, Settings.RULE_PRIORITY_MODE, Settings.PRIORITY_TIMED_FIRST)
        val orderBy = if (priorityMode == Settings.PRIORITY_MANUAL) {
            "position ASC, id ASC"
        } else {
            "CASE WHEN time_start IS NOT NULL AND time_end IS NOT NULL THEN 0 ELSE 1 END ASC, position ASC, id ASC"
        }
        val where = if (enabledOnly) "WHERE enabled = 1" else ""
        val db = Db.get(context).readableDatabase

        // Load all rule messages in a single query to avoid N+1 database reads.
        val messagesByRule = mutableMapOf<Long, MutableList<String>>()
        db.rawQuery(
            "SELECT rule_id, body FROM rule_messages ORDER BY rule_id ASC, position ASC, id ASC",
            null,
        ).use { mc ->
            while (mc.moveToNext()) {
                val rid = mc.getLong(0)
                messagesByRule.getOrPut(rid) { mutableListOf() }.add(mc.getString(1))
            }
        }

        val out = mutableListOf<StoredRule>()
        db.rawQuery("SELECT * FROM rules $where ORDER BY $orderBy", null).use { c ->
            while (c.moveToNext()) {
                val id = c.long("id")
                val daysRaw = c.strOrNull("days_of_week")
                val days = parseDays(daysRaw)
                val numbersRaw = c.strOrNull("specific_numbers")
                val specificNumbers = parseSpecificNumbers(numbersRaw)
                out.add(
                    StoredRule(
                        id = id,
                        position = c.int("position"),
                        enabled = c.bool("enabled"),
                        name = c.str("name", "Rule $id"),
                        attemptMin = c.intOrNull("attempt_min"),
                        attemptMax = c.intOrNull("attempt_max"),
                        timeStart = c.intOrNull("time_start"),
                        timeEnd = c.intOrNull("time_end"),
                        daysOfWeek = days,
                        allowInQuietHours = c.bool("allow_in_quiet_hours"),
                        pausedUntil = c.longOrNull("paused_until"),
                        specificNumbers = specificNumbers,
                        contactFilter = c.str("contact_filter", "any"),
                        channel = c.str("channel", Db.CHANNEL_SMS),
                        delaySeconds = c.intOrNull("delay_seconds"),
                        messages = messagesByRule[id] ?: emptyList(),
                    )
                )
            }
        }
        return out
    }

    /**
     * Evaluates Favorites, Active Mode, priority rules, and Default fallback in order:
     * 1. Favorite person custom message (mode-specific if active, else selected/general)
     * 2. Active Mode mapped template
     * 3. Scheduled / priority rules
     * 4. Default reply fallback
     */
    fun match(
        context: Context,
        e164: String,
        attemptIndex: Int,
        at: Long,
        knownOverride: Boolean? = null,
        inQuietHoursNow: Boolean = false,
    ): MatchedRule? {
        val activeModeId = Settings.long(context, Settings.ACTIVE_MODE_ID, 0L)
        if (!inQuietHoursNow) {
            matchFavorite(context, e164, activeModeId)?.let { return it }
            matchActiveModeTemplate(context, activeModeId)?.let { return it }
        }

        var resolvedKnown: Boolean? = knownOverride
        fun isCallerKnown(): Boolean {
            resolvedKnown?.let { return it }
            return Contacts.isKnown(context, e164).also { resolvedKnown = it }
        }
        val cc = Settings.countryCode(context)
        val cal = Calendar.getInstance().apply { timeInMillis = at }
        val minuteOfDay = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        val isoWeekday = calendarToIsoWeekday(cal.get(Calendar.DAY_OF_WEEK))

        for (rule in loadOrderedRules(context, enabledOnly = true)) {
            if (rule.pausedUntil != null && rule.pausedUntil > at) continue
            if (inQuietHoursNow && !rule.allowInQuietHours) continue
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
                "known" -> if (!isCallerKnown()) continue
                "unknown" -> if (isCallerKnown()) continue
            }

            if (rule.messages.isEmpty()) continue
            return MatchedRule(
                id = rule.id,
                name = rule.name,
                channel = rule.channel,
                messages = rule.messages,
                delaySeconds = rule.delaySeconds,
                allowInQuietHours = rule.allowInQuietHours,
            )
        }

        if (!inQuietHoursNow && Settings.bool(context, Settings.DEFAULT_SMS_ENABLED, true)) {
            val defaultBody = Settings.str(context, Settings.DEFAULT_SMS_MESSAGE, "").trim()
            if (defaultBody.isNotEmpty()) {
                val ch = defaultChannel(context)
                return MatchedRule(
                    id = 0L,
                    name = defaultRuleName(ch),
                    channel = ch,
                    messages = listOf(defaultBody),
                    delaySeconds = null,
                    allowInQuietHours = false,
                )
            }
        }
        return null
    }

    private fun matchFavorite(
        context: Context,
        e164: String,
        activeModeId: Long,
    ): MatchedRule? {
        val db = Db.get(context).readableDatabase
        var favId = -1L
        var favName = ""
        db.rawQuery("SELECT id, display_name FROM favorites WHERE e164 = ? LIMIT 1", arrayOf(e164)).use { c ->
            if (c.moveToFirst()) {
                favId = c.getLong(0)
                favName = c.getString(1)
            }
        }
        if (favId <= 0L) {
            val cc = Settings.countryCode(context)
            db.rawQuery("SELECT id, e164, display_name FROM favorites", null).use { c ->
                while (c.moveToNext()) {
                    val candidate = c.getString(1)
                    if (CallLogReader.mayShareSuffix(candidate, e164) &&
                        PhoneNumbers.sameNumber(candidate, e164, cc)
                    ) {
                        favId = c.getLong(0)
                        favName = c.getString(2)
                        break
                    }
                }
            }
        }
        if (favId <= 0L) return null

        var body: String? = null
        var modeName: String? = null
        if (activeModeId > 0L) {
            db.rawQuery(
                """
                SELECT fm.body, m.name
                FROM favorite_messages fm
                LEFT JOIN modes m ON m.id = fm.mode_id
                WHERE fm.favorite_id = ? AND fm.mode_id = ?
                ORDER BY fm.is_selected DESC, fm.id DESC
                LIMIT 1
                """.trimIndent(),
                arrayOf(favId.toString(), activeModeId.toString()),
            ).use { c ->
                if (c.moveToFirst()) {
                    body = c.getString(0)
                    modeName = if (c.isNull(1)) null else c.getString(1)
                }
            }
        }
        if (body.isNullOrBlank()) {
            db.rawQuery(
                """
                SELECT body
                FROM favorite_messages
                WHERE favorite_id = ? AND mode_id IS NULL
                ORDER BY is_selected DESC, id DESC
                LIMIT 1
                """.trimIndent(),
                arrayOf(favId.toString()),
            ).use { c ->
                if (c.moveToFirst()) body = c.getString(0)
            }
        }
        val finalBody = body?.trim().takeUnless { it.isNullOrEmpty() } ?: return null
        val ch = defaultChannel(context)
        val label = if (modeName != null) "Favorite · $favName ($modeName)" else "Favorite · $favName"
        return MatchedRule(
            id = 0L,
            name = label,
            channel = ch,
            messages = listOf(finalBody),
            delaySeconds = null,
            allowInQuietHours = false,
        )
    }

    private fun matchActiveModeTemplate(context: Context, activeModeId: Long): MatchedRule? {
        if (activeModeId <= 0L) return null
        Db.get(context).readableDatabase.rawQuery(
            """
            SELECT m.name, t.body
            FROM modes m
            JOIN message_templates t ON t.mode_id = m.id
            WHERE m.id = ?
            LIMIT 1
            """.trimIndent(),
            arrayOf(activeModeId.toString()),
        ).use { c ->
            if (!c.moveToFirst()) return null
            val modeName = c.getString(0)
            val body = c.getString(1).trim()
            if (body.isEmpty()) return null
            val ch = defaultChannel(context)
            return MatchedRule(
                id = 0L,
                name = "Mode · $modeName",
                channel = ch,
                messages = listOf(body),
                delaySeconds = null,
                allowInQuietHours = false,
            )
        }
    }

    private fun defaultChannel(context: Context): String {
        val raw = Settings.str(context, Settings.DEFAULT_CHANNEL, Db.CHANNEL_SMS)
        return if (raw in setOf(Db.CHANNEL_SMS, Db.CHANNEL_WHATSAPP, Db.CHANNEL_BOTH)) {
            raw
        } else {
            Db.CHANNEL_SMS
        }
    }

    private fun defaultRuleName(channel: String): String = when (channel) {
        Db.CHANNEL_WHATSAPP -> "Default WhatsApp"
        Db.CHANNEL_BOTH -> "Default SMS + WhatsApp"
        else -> "Default SMS"
    }

    fun messagesFor(context: Context, ruleId: Long): List<String> {
        val out = mutableListOf<String>()
        Db.get(context).readableDatabase.rawQuery(
            "SELECT body FROM rule_messages WHERE rule_id = ? ORDER BY position ASC, id ASC",
            arrayOf(ruleId.toString()),
        ).use { c -> while (c.moveToNext()) out.add(c.getString(0)) }
        return out
    }

    fun listVeto(context: Context, e164: String): String? {
        val mode = Settings.str(context, Settings.LIST_MODE, Settings.LIST_OFF)
        if (mode == Settings.LIST_OFF) return null

        val db = Db.get(context).readableDatabase
        val exactMatch = db.rawQuery(
            "SELECT 1 FROM number_list WHERE e164 = ? LIMIT 1",
            arrayOf(e164),
        ).use { c -> c.moveToFirst() }

        val listed = if (exactMatch) {
            true
        } else {
            val cc = Settings.countryCode(context)
            val tail = e164.filter { it.isDigit() }.takeLast(4)
            val cursor = if (tail.length == 4) {
                db.rawQuery("SELECT e164 FROM number_list WHERE e164 LIKE ?", arrayOf("%$tail"))
            } else {
                db.rawQuery("SELECT e164 FROM number_list", null)
            }
            cursor.use { c ->
                var match = false
                while (c.moveToNext()) {
                    val candidate = c.getString(0)
                    if (CallLogReader.mayShareSuffix(candidate, e164) &&
                        PhoneNumbers.sameNumber(candidate, e164, cc)
                    ) {
                        match = true
                        break
                    }
                }
                match
            }
        }

        return when (mode) {
            Settings.LIST_BLOCK -> if (listed) "number is on the block list" else null
            Settings.LIST_ALLOW -> if (!listed) "number is not on the allow list" else null
            else -> null
        }
    }

    fun dedupeVeto(context: Context, e164: String, before: Long): String? {
        val minutes = Settings.int(context, Settings.DEDUPE_MINUTES, 10)
        if (minutes <= 0) return null
        val since = before - minutes * 60_000L

        val recent = Db.get(context).readableDatabase.rawQuery(
            """
            SELECT COUNT(*) FROM outbox
            WHERE to_e164 = ? AND status IN (?, ?, ?, ?, ?, ?) AND sent_at >= ?
            """.trimIndent(),
            arrayOf(
                e164,
                Db.STATUS_DISPATCHING,
                Db.STATUS_SUBMITTED,
                Db.STATUS_PARTIALLY_SENT,
                Db.STATUS_SENT,
                Db.STATUS_PARTIALLY_DELIVERED,
                Db.STATUS_DELIVERED,
                since.toString(),
            ),
        ).use { c -> c.moveToFirst() && c.getInt(0) > 0 }

        return if (recent) "already replied within the last $minutes minutes" else null
    }

    /**
     * Dry-run simulator: evaluates a hypothetical missed call without mutating DB or sending.
     */
    fun simulate(
        context: Context,
        rawNumber: String,
        attemptOverride: Int?,
        atMs: Long,
        knownOverride: Boolean?,
    ): JSONObject {
        val trace = JSONArray()
        val cc = Settings.countryCode(context)
        val parsed = PhoneNumbers.classify(rawNumber, cc, context)

        if (!parsed.isReplyAllowed || parsed.e164 == null) {
            trace.put("Blocked destination check: ${parsed.blockReason}")
            return JSONObject()
                .put("decision", "cancel")
                .put("reason", parsed.blockReason ?: "invalid destination")
                .put("trace", trace)
                .put("renderedMessages", JSONArray())
        }
        val e164 = parsed.e164
        trace.put("Normalized destination: +$e164 (${parsed.classification.name})")

        if (Settings.isEffectivelyPaused(context, atMs)) {
            trace.put("Master auto-reply is off or temporarily paused")
            return JSONObject()
                .put("decision", "cancel")
                .put("reason", "auto-reply is off or paused")
                .put("trace", trace)
                .put("renderedMessages", JSONArray())
        }

        listVeto(context, e164)?.let { veto ->
            trace.put("Number list veto: $veto")
            return JSONObject()
                .put("decision", "cancel")
                .put("reason", veto)
                .put("trace", trace)
                .put("renderedMessages", JSONArray())
        }

        val cal = Calendar.getInstance().apply { timeInMillis = atMs }
        val minuteOfDay = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        val isoWeekday = calendarToIsoWeekday(cal.get(Calendar.DAY_OF_WEEK))
        val inQuiet = Settings.inQuietHours(context, minuteOfDay)
        if (inQuiet) trace.put("Quiet hours active at ${format12h(minuteOfDay)}")

        val known = knownOverride ?: Contacts.isKnown(context, e164)
        val contactName = Contacts.displayName(context, e164)
        val attempt = attemptOverride ?: attemptIndex(context, e164, atMs)
        trace.put("Caller is ${if (known) "in contacts" else "unknown"}; simulated attempt #$attempt")

        val rules = loadOrderedRules(context, enabledOnly = false)
        var matched: MatchedRule? = null

        val activeModeId = Settings.long(context, Settings.ACTIVE_MODE_ID, 0L)
        if (!inQuiet) {
            val favMatch = matchFavorite(context, e164, activeModeId)
            if (favMatch != null) {
                trace.put("Matched ${favMatch.name} (overrides schedule & default reply)")
                matched = favMatch
            } else {
                val modeMatch = matchActiveModeTemplate(context, activeModeId)
                if (modeMatch != null) {
                    trace.put("Matched active ${modeMatch.name} (channel=${modeMatch.channel})")
                    matched = modeMatch
                }
            }
        }

        if (matched == null) {
            for (rule in rules) {
            val skipReasons = mutableListOf<String>()
            if (!rule.enabled) skipReasons.add("disabled")
            if (rule.pausedUntil != null && rule.pausedUntil > atMs) skipReasons.add("paused")
            if (inQuiet && !rule.allowInQuietHours) skipReasons.add("quiet hours")
            if (rule.attemptMin != null && attempt < rule.attemptMin) skipReasons.add("attempt < ${rule.attemptMin}")
            if (rule.attemptMax != null && attempt > rule.attemptMax) skipReasons.add("attempt > ${rule.attemptMax}")
            if (rule.daysOfWeek != null && isoWeekday !in rule.daysOfWeek) skipReasons.add("day not selected")
            if (rule.timeStart != null && rule.timeEnd != null &&
                !Settings.inMinuteWindow(minuteOfDay, rule.timeStart, rule.timeEnd)
            ) skipReasons.add("outside time window")
            if (rule.specificNumbers.isNotEmpty() &&
                rule.specificNumbers.none { PhoneNumbers.sameNumber(it, e164, cc) }
            ) skipReasons.add("not in specific numbers")
            if (rule.contactFilter == "known" && !known) skipReasons.add("not in contacts")
            if (rule.contactFilter == "unknown" && known) skipReasons.add("caller is in contacts")
            if (rule.messages.isEmpty()) skipReasons.add("no messages")

            if (skipReasons.isEmpty()) {
                trace.put("Matched rule '${rule.name}' (channel=${rule.channel})")
                matched = MatchedRule(
                    id = rule.id,
                    name = rule.name,
                    channel = rule.channel,
                    messages = rule.messages,
                    delaySeconds = rule.delaySeconds,
                    allowInQuietHours = rule.allowInQuietHours,
                )
                break
            } else {
                trace.put("Skipped '${rule.name}': ${skipReasons.joinToString(", ")}")
            }
            }
        }

        if (matched == null) {
            if (inQuiet) {
                return JSONObject()
                    .put("decision", "cancel")
                    .put("reason", "quiet hours")
                    .put("trace", trace)
                    .put("renderedMessages", JSONArray())
            }
            if (Settings.bool(context, Settings.DEFAULT_SMS_ENABLED, true)) {
                val body = Settings.str(context, Settings.DEFAULT_SMS_MESSAGE, "").trim()
                if (body.isNotEmpty()) {
                    val ch = defaultChannel(context)
                    val name = defaultRuleName(ch)
                    trace.put("Matched fallback '$name' (channel=$ch)")
                    matched = MatchedRule(0L, name, ch, listOf(body), null)
                }
            }
        }

        if (matched == null) {
            return JSONObject()
                .put("decision", "skip")
                .put("reason", "no rule matches call #$attempt")
                .put("trace", trace)
                .put("renderedMessages", JSONArray())
        }

        val tplData = TemplateEngine.fromSettings(context, contactName, atMs, attempt)
        val renderedArr = JSONArray()
        matched.messages.forEach { rawMsg ->
            val rendered = TemplateEngine.render(rawMsg, tplData)
            val (chars, parts, unicode) = SmsSender.describe(context, rendered)
            renderedArr.put(
                JSONObject()
                    .put("body", rendered)
                    .put("chars", chars)
                    .put("parts", parts)
                    .put("unicode", unicode)
            )
        }

        val effectiveDelay = matched.delaySeconds ?: Settings.int(context, Settings.DEFAULT_DELAY_SECONDS, 0)
        return JSONObject()
            .put("decision", "send")
            .put("reason", "matched '${matched.name}'")
            .put("ruleName", matched.name)
            .put("channel", matched.channel)
            .put("delaySeconds", effectiveDelay)
            .put("trace", trace)
            .put("renderedMessages", renderedArr)
    }

    /** Detects overlapping/shadowed/invalid rules so the Rules screen can warn the user. */
    fun detectConflicts(rules: List<StoredRule>): List<String> {
        val warnings = mutableListOf<String>()
        val enabled = rules.filter { it.enabled }

        for (i in enabled.indices) {
            val a = enabled[i]
            if (a.timeStart != null && a.timeEnd != null && a.timeStart == a.timeEnd) {
                warnings.add("'${a.name}' has identical start and end times and will never match.")
            }
            if (a.attemptMin != null && a.attemptMax != null && a.attemptMax < a.attemptMin) {
                warnings.add("'${a.name}' has max attempt (${a.attemptMax}) lower than min attempt (${a.attemptMin}) and will never match.")
            }
            for (j in i + 1 until enabled.size) {
                val b = enabled[j]
                if (shadows(a, b)) {
                    warnings.add("'${a.name}' shadows '${b.name}' (same or broader conditions higher in priority).")
                }
            }
        }
        return warnings.distinct()
    }

    private fun shadows(higher: StoredRule, lower: StoredRule): Boolean {
        if (higher.specificNumbers.isNotEmpty()) return false
        if (higher.contactFilter != "any" && higher.contactFilter != lower.contactFilter) return false
        if (higher.daysOfWeek != null &&
            (lower.daysOfWeek == null || !higher.daysOfWeek.containsAll(lower.daysOfWeek))
        ) return false
        if (higher.timeStart != null && higher.timeEnd != null) {
            if (lower.timeStart == null || lower.timeEnd == null) return false
            if (!windowContains(higher.timeStart, higher.timeEnd, lower.timeStart, lower.timeEnd)) return false
        }
        val minOk = higher.attemptMin == null || (lower.attemptMin != null && higher.attemptMin <= lower.attemptMin)
        val maxOk = higher.attemptMax == null || (lower.attemptMax != null && higher.attemptMax >= lower.attemptMax)
        return minOk && maxOk
    }

    private fun windowContains(outerStart: Int, outerEnd: Int, innerStart: Int, innerEnd: Int): Boolean {
        if (outerStart == outerEnd || innerStart == innerEnd) return false
        // Sample inner boundaries and midpoint for overnight-safe containment check.
        val probePoints = if (innerStart < innerEnd) {
            listOf(innerStart, (innerStart + innerEnd) / 2, innerEnd - 1)
        } else {
            listOf(innerStart, (innerStart + 1) % 1440, 0, (innerEnd - 1 + 1440) % 1440)
        }
        return probePoints.all { Settings.inMinuteWindow(it, outerStart, outerEnd) }
    }

    fun calendarToIsoWeekday(calendarDayOfWeek: Int): Int = when (calendarDayOfWeek) {
        Calendar.MONDAY -> 1
        Calendar.TUESDAY -> 2
        Calendar.WEDNESDAY -> 3
        Calendar.THURSDAY -> 4
        Calendar.FRIDAY -> 5
        Calendar.SATURDAY -> 6
        Calendar.SUNDAY -> 7
        else -> 1
    }

    /**
     * Returns true when an active time-windowed schedule applies right now so an incoming
     * ringing call should be automatically cut after 6 seconds and replied to.
     */
    fun shouldAutoCutForCall(
        context: Context,
        rawNumber: String?,
        now: Long = System.currentTimeMillis(),
    ): Boolean {
        if (!Settings.bool(context, Settings.AUTO_CUT_ON_SCHEDULE, true)) return false
        if (Settings.isEffectivelyPaused(context, now)) return false

        val cal = Calendar.getInstance().apply { timeInMillis = now }
        val minuteOfDay = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        val isoWeekday = calendarToIsoWeekday(cal.get(Calendar.DAY_OF_WEEK))
        val inQuiet = Settings.inQuietHours(context, minuteOfDay)

        val activeScheduledRules = loadOrderedRules(context, enabledOnly = true).filter { rule ->
            rule.timeStart != null &&
                rule.timeEnd != null &&
                (rule.pausedUntil == null || rule.pausedUntil <= now) &&
                (!inQuiet || rule.allowInQuietHours) &&
                (rule.daysOfWeek == null || isoWeekday in rule.daysOfWeek) &&
                Settings.inMinuteWindow(minuteOfDay, rule.timeStart, rule.timeEnd) &&
                rule.messages.isNotEmpty()
        }
        if (activeScheduledRules.isEmpty()) return false

        // If caller number is not yet known at ring time, cut only when at least one active
        // schedule targets callers broadly (not restricted to specific numbers).
        if (rawNumber.isNullOrBlank()) {
            return activeScheduledRules.any { it.specificNumbers.isEmpty() }
        }

        val cc = Settings.countryCode(context)
        val parsed = PhoneNumbers.classify(rawNumber, cc, context)
        if (!parsed.isReplyAllowed || parsed.e164 == null) return false
        val e164 = parsed.e164
        if (PhoneNumbers.isOwnDeviceNumber(context, e164)) return false
        if (listVeto(context, e164) != null) return false
        if (dedupeVeto(context, e164, now) != null) return false

        val nextAttempt = attemptIndex(context, e164, now) + 1
        val matched = match(
            context = context,
            e164 = e164,
            attemptIndex = nextAttempt,
            at = now,
            inQuietHoursNow = inQuiet,
        ) ?: return false

        return activeScheduledRules.any { it.id == matched.id }
    }

    private fun format12h(minuteOfDay: Int): String {
        val total = ((minuteOfDay % 1440) + 1440) % 1440
        val h24 = total / 60
        val m = total % 60
        val period = if (h24 >= 12) "PM" else "AM"
        val h12 = when (h24 % 12) {
            0 -> 12
            else -> h24 % 12
        }
        return "$h12:${m.toString().padStart(2, '0')} $period"
    }

    fun parseDays(raw: String?): Set<Int>? {
        if (raw.isNullOrBlank()) return null
        val parsed = raw.split(",").mapNotNull { it.trim().toIntOrNull() }.filter { it in 1..7 }.toSet()
        return parsed.ifEmpty { null }
    }

    fun parseSpecificNumbers(raw: String?): List<String> {
        if (raw.isNullOrBlank()) return emptyList()
        return raw.split(",").map { it.trim() }.filter { it.isNotEmpty() }
    }
}
