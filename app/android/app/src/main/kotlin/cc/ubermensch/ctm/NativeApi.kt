package cc.ubermensch.ctm

import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicBoolean

/**
 * MethodChannel surface between Flutter and the native Kotlin engine.
 * Preserves all existing contracts including the excluded WhatsApp bridge/automation APIs.
 */
class NativeApi(private val context: Context, private val activity: () -> Activity?) {

    private val main = Handler(Looper.getMainLooper())
    private val disposed = AtomicBoolean(false)

    fun shutdown() {
        disposed.set(true)
        main.removeCallbacksAndMessages(null)
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // ---- state & pause ----------------------------------------------------
            "getStatus" -> replyAsync(result) { status() }
            "getSettings" -> replyAsync(result) { Db.get(context).allSettings() }
            "setSetting" -> replyAsync(result) {
                val key = call.argument<String>("key")!!
                val value = call.argument<String>("value")!!
                applySetting(key, value)
                status()
            }
            "setPause" -> replyAsync(result) {
                val untilMs = call.argument<Number>("untilMs")?.toLong() ?: 0L
                val masterEnabled = call.argument<Boolean>("masterEnabled")
                val db = Db.get(context)
                if (masterEnabled != null) {
                    db.setSetting(Settings.MASTER_ENABLED, if (masterEnabled) "1" else "0")
                }
                val clampedUntil = untilMs.coerceAtLeast(0L)
                db.setSetting(Settings.PAUSE_UNTIL, clampedUntil.toString())
                if (!Settings.bool(context, Settings.MASTER_ENABLED, true)) {
                    AlarmScheduler.cancelPendingWork(context)
                    WatchdogService.stop(context)
                } else if (clampedUntil > System.currentTimeMillis()) {
                    AlarmScheduler.cancelPendingDispatches(context)
                    WatchdogService.requestTileRefresh(context)
                    ReplyXWidgetProvider.refreshAll(context)
                } else {
                    AlarmScheduler.rescheduleAll(context)
                    WatchdogService.requestTileRefresh(context)
                    ReplyXWidgetProvider.refreshAll(context)
                }
                status()
            }

            // ---- rules & simulator ------------------------------------------------
            "getRules" -> replyAsync(result) {
                JSONObject()
                    .put("rules", rulesJson())
                    .put("conflicts", conflictsJson())
            }
            "saveRule" -> replyAsync(result) {
                val id = saveRule(JSONObject(call.argument<String>("rule")!!))
                JSONObject()
                    .put("id", id)
                    .put("rules", rulesJson())
                    .put("conflicts", conflictsJson())
            }
            "deleteRule" -> replyAsync(result) {
                Db.get(context).writableDatabase.delete(
                    "rules", "id = ?", arrayOf(call.argument<Int>("id")!!.toString())
                )
                JSONObject()
                    .put("rules", rulesJson())
                    .put("conflicts", conflictsJson())
            }
            "toggleRule" -> replyAsync(result) {
                val id = call.argument<Int>("id")!!.toLong()
                val enabled = if (call.argument<Boolean>("enabled") == true) 1 else 0
                Db.get(context).writableDatabase.update(
                    "rules",
                    ContentValues().apply { put("enabled", enabled) },
                    "id = ?",
                    arrayOf(id.toString()),
                )
                JSONObject()
                    .put("rules", rulesJson())
                    .put("conflicts", conflictsJson())
            }
            "reorderRules" -> replyAsync(result) {
                val ids = call.argument<List<Int>>("ids")!!
                val db = Db.get(context).writableDatabase
                db.beginTransaction()
                try {
                    ids.forEachIndexed { position, id ->
                        db.execSQL("UPDATE rules SET position = ? WHERE id = ?", arrayOf(position, id))
                    }
                    db.setTransactionSuccessful()
                } finally {
                    db.endTransaction()
                }
                JSONObject()
                    .put("rules", rulesJson())
                    .put("conflicts", conflictsJson())
            }
            "simulateRule" -> replyAsync(result) {
                RuleEngine.simulate(
                    context = context,
                    rawNumber = call.argument<String>("number") ?: "",
                    attemptOverride = call.argument<Int>("attempt"),
                    atMs = call.argument<Number>("atMs")?.toLong() ?: System.currentTimeMillis(),
                    knownOverride = call.argument<Boolean>("known"),
                )
            }

            // ---- templates --------------------------------------------------------
            "getTemplates" -> replyAsync(result) { JSONObject().put("templates", templates()) }
            "saveTemplate" -> replyAsync(result) {
                val id = saveTemplate(
                    id = call.argument<Int>("id")?.toLong(),
                    body = call.argument<String>("body")!!,
                )
                JSONObject().put("id", id).put("templates", templates())
            }
            "deleteTemplate" -> replyAsync(result) {
                Db.get(context).writableDatabase.delete(
                    "message_templates", "id = ?", arrayOf(call.argument<Int>("id")!!.toString())
                )
                JSONObject().put("templates", templates())
            }

            // ---- history & callbacks ----------------------------------------------
            "getLog" -> replyAsync(result) {
                JSONObject().put(
                    "entries",
                    logEntries(
                        limit = call.argument<Int>("limit") ?: 100,
                        offset = call.argument<Int>("offset") ?: 0,
                        beforeOccurredAt = call.argument<Number>("beforeOccurredAt")?.toLong(),
                        beforeId = call.argument<Number>("beforeId")?.toLong(),
                        dayStart = call.argument<Number>("dayStart")?.toLong(),
                        statusFilter = call.argument<String>("status"),
                        channelFilter = call.argument<String>("channel"),
                        search = call.argument<String>("search"),
                        pendingCallbacksOnly = call.argument<Boolean>("pendingCallbacksOnly") == true,
                    )
                )
            }
            "getLogEntry" -> replyAsync(result) { logEntry(call.argument<Int>("id")!!.toLong()) }
            "findEntryForOutbox" -> replyAsync(result) {
                val outboxId = call.argument<Int>("outboxId")!!.toLong()
                val callId = Db.get(context).readableDatabase.rawQuery(
                    "SELECT missed_call_id FROM outbox WHERE id = ?",
                    arrayOf(outboxId.toString()),
                ).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else -1L }
                if (callId < 0) JSONObject() else logEntry(callId)
            }
            "markCallbackDone" -> replyAsync(result) {
                val callId = call.argument<Int>("id")!!.toLong()
                val done = if (call.argument<Boolean>("done") == true) 1 else 0
                Db.get(context).writableDatabase.update(
                    "missed_calls",
                    ContentValues().apply { put("callback_done", done) },
                    "id = ?",
                    arrayOf(callId.toString()),
                )
                JSONObject().put("ok", true)
            }
            // Executed off the main thread so WhatsApp retries cannot throw NetworkOnMainThreadException.
            "retryOutbox" -> replyAsync(result) {
                Dispatcher.retry(context, call.argument<Int>("outboxId")!!.toLong())
                JSONObject().put("ok", true)
            }
            "clearHistory" -> replyAsync(result) {
                Db.get(context).writableDatabase.apply {
                    execSQL("DELETE FROM outbox")
                    execSQL("DELETE FROM missed_calls")
                }
                JSONObject().put("ok", true)
            }

            // ---- number list ------------------------------------------------------
            "getNumberList" -> replyAsync(result) { JSONObject().put("numbers", numberList()) }
            "addNumber" -> replyAsync(result) {
                val parsed = PhoneNumbers.classify(
                    call.argument<String>("number"), Settings.countryCode(context), context
                )
                val e164 = if (parsed.isReplyAllowed) parsed.e164 else null
                e164 ?: throw IllegalArgumentException(
                    parsed.blockReason ?: "That does not look like a valid phone number"
                )
                Db.get(context).writableDatabase.insertWithOnConflict(
                    "number_list", null,
                    ContentValues().apply {
                        put("e164", e164)
                        put("note", call.argument<String>("note"))
                    },
                    android.database.sqlite.SQLiteDatabase.CONFLICT_IGNORE,
                )
                JSONObject().put("numbers", numberList())
            }
            "removeNumber" -> replyAsync(result) {
                Db.get(context).writableDatabase.delete(
                    "number_list", "id = ?", arrayOf(call.argument<Int>("id")!!.toString())
                )
                JSONObject().put("numbers", numberList())
            }

            // ---- backup & diagnostics ---------------------------------------------
            "exportConfig" -> replyAsync(result) {
                val passphrase = call.argument<String>("passphrase") ?: ""
                exportEncryptedConfig(passphrase)
            }
            "importConfig" -> replyAsync(result) {
                val raw = call.argument<String>("json")
                    ?: throw IllegalArgumentException("Missing backup payload")
                val passphrase = call.argument<String>("passphrase")
                val allowPlaintext = call.argument<Boolean>("allowPlaintext") == true
                importBackupPayload(raw, passphrase, allowPlaintext)
                status()
            }
            "exportDiagnostics" -> replyAsync(result) { exportDiagnostics() }

            // ---- device setup -----------------------------------------------------
            "getSetupStatus" -> replyAsync(result) {
                DeviceSetup.status(context).put("vendorSteps", DeviceSetup.vendorSteps(context))
            }
            "requestPermissions" -> {
                val activity = activity()
                if (activity == null) {
                    result.error("no_activity", "The app window is not available", null)
                } else {
                    val missing = DeviceSetup.RUNTIME_PERMISSIONS.filterNot {
                        DeviceSetup.isGranted(context, it)
                    }
                    if (missing.isNotEmpty()) {
                        activity.requestPermissions(
                            missing.toTypedArray(),
                            MainActivity.PERMISSION_REQUEST_CODE,
                        )
                    }
                    result.success(JSONObject().put("requested", missing.isNotEmpty()).toString())
                }
            }
            "openSystemPage" -> reply(result) {
                openSystemPage(call.argument<String>("key")!!)
                JSONObject().put("ok", true)
            }
            "completeSetup" -> replyAsync(result) {
                Db.get(context).setSetting(Settings.SETUP_COMPLETE, "1")
                AlarmScheduler.scheduleDailySummary(context)
                WatchdogService.requestTileRefresh(context)
                ReplyXWidgetProvider.refreshAll(context)
                status()
            }

            // ---- SIM / message / country helpers ----------------------------------
            "getSims" -> replyAsync(result) {
                val sims = JSONArray()
                SmsSender.subscriptions(context).forEach { (id, label) ->
                    sims.put(JSONObject().put("id", id).put("label", label))
                }
                JSONObject().put("sims", sims)
            }
            "getCountries" -> replyAsync(result) {
                val list = JSONArray()
                PhoneNumbers.supportedCountries().forEach { c ->
                    list.put(
                        JSONObject()
                            .put("iso", c.iso)
                            .put("code", c.callingCode)
                            .put("name", c.name)
                    )
                }
                JSONObject()
                    .put("detected", PhoneNumbers.detectDeviceCountryCode(context))
                    .put("countries", list)
            }
            "describeMessage" -> replyAsync(result) {
                val raw = call.argument<String>("body") ?: ""
                val substitute = call.argument<Boolean>("substitute") == true
                val effective = if (substitute) {
                    TemplateEngine.render(raw, TemplateEngine.fromSettings(context, "Alex"))
                } else raw
                val (chars, parts, unicode) = SmsSender.describe(context, effective)
                val unknown = TemplateEngine.unknownPlaceholders(raw)
                JSONObject()
                    .put("chars", chars)
                    .put("parts", parts)
                    .put("unicode", unicode)
                    .put("preview", effective)
                    .put("unknownPlaceholders", JSONArray(unknown))
            }

            // ---- preserved excluded WhatsApp bridge surface -----------------------
            "bridgeRegister" -> replyAsync(result) {
                BridgeClient.registerDevice(
                    context,
                    call.argument<String>("inviteCode")!!.trim(),
                    call.argument<String>("name") ?: Build.MODEL,
                )
                status()
            }
            "bridgeCreateSession" -> replyAsync(result) {
                val handle = BridgeClient.createSession(context, call.argument<String>("phone")!!)
                JSONObject()
                    .put("sessionId", handle.sessionId)
                    .put("linkUrl", handle.linkUrl)
                    .put("expiresAt", handle.expiresAt)
            }
            "bridgeSessionStatus" -> replyAsync(result) {
                val sessionId = Settings.str(context, Settings.BRIDGE_SESSION_ID, "")
                if (sessionId.isBlank()) JSONObject().put("status", "none")
                else BridgeClient.sessionStatus(context, sessionId)
            }
            "bridgePairingCode" -> replyAsync(result) {
                val sessionId = Settings.str(context, Settings.BRIDGE_SESSION_ID, "")
                if (sessionId.isBlank()) throw IllegalStateException("Start linking first")
                val code = BridgeClient.requestPairingCode(context, sessionId)
                JSONObject().put("code", code ?: JSONObject.NULL).put("pending", code == null)
            }
            "bridgeStats" -> replyAsync(result) { BridgeClient.stats(context) }
            "bridgeReconnect" -> replyAsync(result) { BridgeClient.reconnect(context) }
            "bridgeLogout" -> replyAsync(result) {
                BridgeClient.logout(context)
                status()
            }

            "testSend" -> replyAsync(result) {
                val channel = call.argument<String>("channel")!!
                val parsed = PhoneNumbers.classify(
                    call.argument<String>("to"), Settings.countryCode(context), context
                )
                val to = if (parsed.isReplyAllowed) parsed.e164 else null
                to ?: throw IllegalArgumentException(
                    parsed.blockReason ?: "That does not look like a valid phone number"
                )
                val text = call.argument<String>("text") ?: "Test from ReplyX."
                testSend(channel, to, text)
                JSONObject().put("ok", true)
            }

            else -> result.notImplemented()
        }
    }

    private fun status(): JSONObject {
        val today = Stats.today(context)
        val pkg = context.packageManager.getPackageInfo(context.packageName, 0)
        val now = System.currentTimeMillis()
        val rawCc = Settings.str(context, Settings.DEFAULT_COUNTRY_CODE, "auto").trim()
        val detectedCc = PhoneNumbers.detectDeviceCountryCode(context)
        return JSONObject()
            .put("appVersion", pkg.versionName ?: "?")
            .put("settings", Db.get(context).allSettings())
            .put("today", Stats.asJson(today))
            .put("health", Stats.health(context))
            .put("resolvedCountryCode", Settings.countryCode(context))
            .put("legacyCountryWarning", rawCc == "90" && detectedCc != "90")
            .put("pauseUntil", Settings.pauseUntilMs(context, now))
            .put("bridgeLinked", BridgeClient.isLinked(context))
            .put("whatsappInstalled", WhatsAppAutomationService.isWhatsAppInstalled(context))
            .put("accessibilityEnabled", WhatsAppAutomationService.isEnabled(context))
            .put("setupComplete", Settings.bool(context, Settings.SETUP_COMPLETE))
            .put("recent", logEntries(limit = 5, offset = 0, beforeOccurredAt = null, beforeId = null, dayStart = null, statusFilter = null, channelFilter = null, search = null, pendingCallbacksOnly = false))
    }

    private fun applySetting(key: String, value: String) {
        val db = Db.get(context)
        db.setSetting(key, value)
        when (key) {
            Settings.MASTER_ENABLED -> {
                if (value == "1") {
                    db.setSetting(Settings.PAUSE_UNTIL, "0")
                    AlarmScheduler.rescheduleAll(context)
                } else {
                    AlarmScheduler.cancelPendingWork(context)
                    WatchdogService.stop(context)
                }
                WatchdogService.requestTileRefresh(context)
                ReplyXWidgetProvider.refreshAll(context)
            }

            Settings.PAUSE_UNTIL -> {
                val until = value.toLongOrNull() ?: 0L
                if (until > System.currentTimeMillis()) {
                    AlarmScheduler.cancelPendingDispatches(context)
                } else {
                    AlarmScheduler.rescheduleAll(context)
                }
                WatchdogService.requestTileRefresh(context)
                ReplyXWidgetProvider.refreshAll(context)
            }

            Settings.DAILY_SUMMARY_ENABLED, Settings.DAILY_SUMMARY_MINUTE ->
                AlarmScheduler.scheduleDailySummary(context)

            Settings.HISTORY_RETENTION_DAYS -> {
                val days = value.toIntOrNull() ?: 0
                if (days > 0) db.pruneExpiredHistory(days)
            }
        }
    }

    private fun rulesJson(): JSONArray {
        val out = JSONArray()
        RuleEngine.loadOrderedRules(context, enabledOnly = false).forEach { r ->
            val messages = JSONArray().apply { r.messages.forEach { put(it) } }
            val days = r.daysOfWeek?.sorted()?.let { JSONArray(it) }
            val nums = JSONArray().apply { r.specificNumbers.forEach { put(it) } }
            out.put(
                JSONObject()
                    .put("id", r.id)
                    .put("position", r.position)
                    .put("enabled", r.enabled)
                    .put("name", r.name)
                    .putOrNull("attemptMin", r.attemptMin)
                    .putOrNull("attemptMax", r.attemptMax)
                    .putOrNull("timeStart", r.timeStart)
                    .putOrNull("timeEnd", r.timeEnd)
                    .putOrNull("daysOfWeek", days)
                    .put("allowInQuietHours", r.allowInQuietHours)
                    .putOrNull("pausedUntil", r.pausedUntil)
                    .put("specificNumbers", nums)
                    .put("contactFilter", r.contactFilter)
                    .put("channel", r.channel)
                    .putOrNull("delaySeconds", r.delaySeconds)
                    .put("messages", messages)
            )
        }
        return out
    }

    private fun conflictsJson(): JSONArray {
        val warnings = RuleEngine.detectConflicts(RuleEngine.loadOrderedRules(context, enabledOnly = false))
        return JSONArray(warnings)
    }

    private fun saveRule(json: JSONObject): Long {
        val db = Db.get(context).writableDatabase
        val cc = Settings.countryCode(context)

        val daysStr = if (json.isNull("daysOfWeek")) null else {
            val arr = json.optJSONArray("daysOfWeek")
            if (arr == null || arr.length() == 0) null
            else (0 until arr.length()).map { arr.getInt(it) }.filter { it in 1..7 }.distinct().sorted().joinToString(",")
        }

        val numbersStr = if (json.isNull("specificNumbers")) null else {
            val arr = json.optJSONArray("specificNumbers")
            if (arr == null || arr.length() == 0) null
            else (0 until arr.length()).mapNotNull {
                PhoneNumbers.toReplyE164(arr.optString(it), cc, context)
            }.distinct().joinToString(",").ifEmpty { null }
        }

        val channel = json.optString("channel", Db.CHANNEL_SMS)
        if (channel !in setOf(Db.CHANNEL_SMS, Db.CHANNEL_WHATSAPP, Db.CHANNEL_BOTH)) {
            throw IllegalArgumentException("Unsupported rule channel: $channel")
        }
        val contactFilter = json.optString("contactFilter", "any")
        if (contactFilter !in setOf("any", "known", "unknown")) {
            throw IllegalArgumentException("Unsupported contact filter: $contactFilter")
        }
        val attemptMin = if (json.isNull("attemptMin")) null else json.getInt("attemptMin")
        val attemptMax = if (json.isNull("attemptMax")) null else json.getInt("attemptMax")
        if (attemptMin != null && attemptMin < 1) {
            throw IllegalArgumentException("Minimum call attempt must be at least 1")
        }
        if (attemptMin != null && attemptMax != null && attemptMax < attemptMin) {
            throw IllegalArgumentException("Maximum attempt cannot be below minimum attempt")
        }
        val delaySeconds = if (json.isNull("delaySeconds")) null else json.getInt("delaySeconds")
        if (delaySeconds != null && delaySeconds !in 0..86_400) {
            throw IllegalArgumentException("Delay must be between 0 and 86400 seconds")
        }

        val values = ContentValues().apply {
            put("name", json.optString("name", "Rule").trim().take(120).ifEmpty { "Rule" })
            put("enabled", if (json.optBoolean("enabled", true)) 1 else 0)
            put("contact_filter", contactFilter)
            put("channel", channel)
            put("allow_in_quiet_hours", if (json.optBoolean("allowInQuietHours", false)) 1 else 0)
            if (daysStr == null) putNull("days_of_week") else put("days_of_week", daysStr)
            if (numbersStr == null) putNull("specific_numbers") else put("specific_numbers", numbersStr)
            if (json.isNull("pausedUntil")) putNull("paused_until") else put("paused_until", json.getLong("pausedUntil"))
            fun optInt(key: String, column: String) {
                if (json.isNull(key)) putNull(column) else put(column, json.getInt(key))
            }
            optInt("attemptMin", "attempt_min")
            optInt("attemptMax", "attempt_max")
            optInt("timeStart", "time_start")
            optInt("timeEnd", "time_end")
            optInt("delaySeconds", "delay_seconds")
        }

        val id: Long
        db.beginTransaction()
        try {
            if (json.isNull("id") || json.optLong("id", -1L) <= 0L) {
                val nextPosition = db.rawQuery("SELECT COALESCE(MAX(position), -1) + 1 FROM rules", null)
                    .use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
                values.put("position", nextPosition)
                id = db.insert("rules", null, values)
            } else {
                id = json.getLong("id")
                db.update("rules", values, "id = ?", arrayOf(id.toString()))
                db.delete("rule_messages", "rule_id = ?", arrayOf(id.toString()))
            }

            val messages = json.optJSONArray("messages") ?: JSONArray()
            for (i in 0 until messages.length()) {
                val body = messages.getString(i).trim()
                if (body.isEmpty()) continue
                db.insert("rule_messages", null, ContentValues().apply {
                    put("rule_id", id)
                    put("position", i)
                    put("body", body)
                })
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        return id
    }

    private fun templates(): JSONArray {
        val out = JSONArray()
        Db.get(context).readableDatabase
            .rawQuery("SELECT * FROM message_templates ORDER BY id DESC", null)
            .use { c ->
                while (c.moveToNext()) {
                    out.put(
                        JSONObject()
                            .put("id", c.long("id"))
                            .put("body", c.str("body"))
                            .put("createdAt", c.long("created_at"))
                    )
                }
            }
        return out
    }

    private fun saveTemplate(id: Long?, body: String): Long {
        val trimmed = body.trim()
        if (trimmed.isEmpty()) throw IllegalArgumentException("Template message cannot be empty")
        val db = Db.get(context).writableDatabase
        return if (id == null || id <= 0L) {
            db.insert("message_templates", null, ContentValues().apply {
                put("body", trimmed)
                put("created_at", System.currentTimeMillis())
            })
        } else {
            db.update(
                "message_templates",
                ContentValues().apply { put("body", trimmed) },
                "id = ?",
                arrayOf(id.toString()),
            )
            id
        }
    }

    private fun logEntries(
        limit: Int,
        offset: Int,
        beforeOccurredAt: Long?,
        beforeId: Long?,
        dayStart: Long?,
        statusFilter: String?,
        channelFilter: String?,
        search: String?,
        pendingCallbacksOnly: Boolean,
    ): JSONArray {
        val where = StringBuilder("1 = 1")
        val args = mutableListOf<String>()

        if (beforeOccurredAt != null && beforeId != null) {
            where.append(" AND (mc.occurred_at < ? OR (mc.occurred_at = ? AND mc.id < ?))")
            args.add(beforeOccurredAt.toString())
            args.add(beforeOccurredAt.toString())
            args.add(beforeId.toString())
        }
        if (dayStart != null) {
            where.append(" AND mc.occurred_at >= ? AND mc.occurred_at < ?")
            args.add(dayStart.toString())
            args.add((dayStart + 24 * 60 * 60 * 1000L).toString())
        }
        if (pendingCallbacksOnly) {
            where.append(" AND mc.callback_done = 0 AND mc.e164 IS NOT NULL")
        }
        if (!statusFilter.isNullOrBlank() && statusFilter != "all") {
            when (statusFilter) {
                "cancelled" -> where.append(" AND mc.state IN ('cancelled', 'skipped')")
                "sent" -> where.append(
                    " AND EXISTS (SELECT 1 FROM outbox o WHERE o.missed_call_id = mc.id AND o.status IN ('sent', 'delivered', 'partially_sent', 'partially_delivered'))"
                )
                else -> {
                    where.append(
                        " AND EXISTS (SELECT 1 FROM outbox o WHERE o.missed_call_id = mc.id AND o.status = ?)"
                    )
                    args.add(statusFilter)
                }
            }
        }
        if (!channelFilter.isNullOrBlank() && channelFilter != "all") {
            where.append(
                " AND EXISTS (SELECT 1 FROM outbox o WHERE o.missed_call_id = mc.id AND o.channel = ?)"
            )
            args.add(channelFilter)
        }
        if (!search.isNullOrBlank()) {
            val q = "%${search.trim()}%"
            where.append(
                " AND (mc.contact_name LIKE ? OR mc.e164 LIKE ? OR mc.number LIKE ? OR mc.rule_name LIKE ?)"
            )
            args.add(q); args.add(q); args.add(q); args.add(q)
        }

        val useKeyset = beforeOccurredAt != null && beforeId != null
        val tailClause = if (useKeyset) "LIMIT ?" else "LIMIT ? OFFSET ?"
        val queryArgs = if (useKeyset) {
            (args + listOf(limit.coerceIn(1, 500).toString())).toTypedArray()
        } else {
            (args + listOf(limit.coerceIn(1, 500).toString(), offset.coerceAtLeast(0).toString())).toTypedArray()
        }

        val out = JSONArray()
        Db.get(context).readableDatabase.rawQuery(
            """
            SELECT mc.*,
                   (SELECT COUNT(*) FROM outbox o WHERE o.missed_call_id = mc.id) AS message_count,
                   (SELECT COUNT(*) FROM outbox o WHERE o.missed_call_id = mc.id AND o.status = '${Db.STATUS_FAILED}') AS failed_count,
                   (SELECT GROUP_CONCAT(DISTINCT o.channel) FROM outbox o WHERE o.missed_call_id = mc.id) AS channels
            FROM missed_calls mc
            WHERE $where
            ORDER BY mc.occurred_at DESC, mc.id DESC
            $tailClause
            """.trimIndent(),
            queryArgs,
        ).use { c ->
            while (c.moveToNext()) {
                out.put(
                    JSONObject()
                        .put("id", c.long("id"))
                        .putOrNull("e164", c.strOrNull("e164"))
                        .put("display", c.strOrNull("contact_name") ?: PhoneNumbers.pretty(c.strOrNull("e164")))
                        .putOrNull("contactName", c.strOrNull("contact_name"))
                        .put("occurredAt", c.long("occurred_at"))
                        .putOrNull("attemptIndex", c.intOrNull("attempt_index"))
                        .put("state", c.str("state"))
                        .putOrNull("cancelReason", c.strOrNull("cancel_reason"))
                        .putOrNull("ruleName", c.strOrNull("rule_name"))
                        .putOrNull("callOutcome", c.strOrNull("call_outcome"))
                        .put("callbackDone", c.bool("callback_done"))
                        .putOrNull("explanation", c.strOrNull("explanation"))
                        .put("messageCount", c.int("message_count"))
                        .put("failedCount", c.int("failed_count"))
                        .putOrNull("channels", c.strOrNull("channels"))
                )
            }
        }
        return out
    }

    private fun logEntry(callId: Long): JSONObject {
        val db = Db.get(context).readableDatabase
        val entry = db.rawQuery("SELECT * FROM missed_calls WHERE id = ?", arrayOf(callId.toString()))
            .use { c ->
                if (!c.moveToFirst()) return JSONObject()
                JSONObject()
                    .put("id", c.long("id"))
                    .putOrNull("e164", c.strOrNull("e164"))
                    .putOrNull("rawNumber", c.strOrNull("number"))
                    .put("display", c.strOrNull("contact_name") ?: PhoneNumbers.pretty(c.strOrNull("e164")))
                    .putOrNull("contactName", c.strOrNull("contact_name"))
                    .put("prettyNumber", PhoneNumbers.pretty(c.strOrNull("e164")))
                    .put("occurredAt", c.long("occurred_at"))
                    .putOrNull("attemptIndex", c.intOrNull("attempt_index"))
                    .put("state", c.str("state"))
                    .putOrNull("cancelReason", c.strOrNull("cancel_reason"))
                    .putOrNull("ruleName", c.strOrNull("rule_name"))
                    .putOrNull("ruleId", c.intOrNull("rule_id"))
                    .putOrNull("dispatchedAt", c.longOrNull("dispatched_at"))
                    .putOrNull("callOutcome", c.strOrNull("call_outcome"))
                    .put("callbackDone", c.bool("callback_done"))
                    .putOrNull("explanation", c.strOrNull("explanation"))
            }

        val messages = JSONArray()
        db.rawQuery(
            "SELECT * FROM outbox WHERE missed_call_id = ? ORDER BY message_index ASC, id ASC",
            arrayOf(callId.toString()),
        ).use { c ->
            while (c.moveToNext()) {
                messages.put(
                    JSONObject()
                        .put("id", c.long("id"))
                        .put("channel", c.str("channel"))
                        .put("body", c.str("body"))
                        .put("status", c.str("status"))
                        .putOrNull("error", c.strOrNull("error"))
                        .put("scheduledAt", c.long("scheduled_at"))
                        .putOrNull("sentAt", c.longOrNull("sent_at"))
                        .putOrNull("deliveredAt", c.longOrNull("delivered_at"))
                        .put("partsTotal", c.int("parts_total", 1))
                        .put("partsSent", c.int("parts_sent", 0))
                        .put("partsDelivered", c.int("parts_delivered", 0))
                        .put("partsFailed", c.int("parts_failed", 0))
                )
            }
        }
        return entry.put("messages", messages)
    }

    private fun numberList(): JSONArray {
        val out = JSONArray()
        Db.get(context).readableDatabase
            .rawQuery("SELECT * FROM number_list ORDER BY id DESC", null)
            .use { c ->
                while (c.moveToNext()) {
                    out.put(
                        JSONObject()
                            .put("id", c.long("id"))
                            .put("e164", c.str("e164"))
                            .put("pretty", PhoneNumbers.pretty(c.str("e164")))
                            .putOrNull("note", c.strOrNull("note"))
                    )
                }
            }
        return out
    }

    private fun exportPlainConfig(): JSONObject {
        val allSettings = Db.get(context).allSettings()
        val safeSettings = JSONObject()
        val excluded = setOf(
            Settings.BRIDGE_TOKEN,
            Settings.BRIDGE_DEVICE_ID,
            Settings.BRIDGE_SESSION_ID,
        )
        allSettings.keys().forEach { k ->
            if (k !in excluded) safeSettings.put(k, allSettings.get(k))
        }
        return JSONObject()
            .put("schemaVersion", Db.VERSION)
            .put("exportedAt", System.currentTimeMillis())
            .put("settings", safeSettings)
            .put("rules", rulesJson())
            .put("templates", templates())
            .put("numbers", numberList())
    }

    internal fun exportEncryptedConfig(passphrase: String): JSONObject =
        BackupCrypto.encrypt(exportPlainConfig().toString(), passphrase)

    internal fun importBackupPayload(rawJson: String, passphrase: String?, allowPlaintext: Boolean) {
        if (rawJson.toByteArray(Charsets.UTF_8).size > BackupCrypto.MAX_PAYLOAD_BYTES) {
            throw IllegalArgumentException("Backup payload exceeds 2 MiB safety limit")
        }
        val parsed = try {
            JSONObject(rawJson)
        } catch (_: Exception) {
            throw IllegalArgumentException("Backup is not valid JSON")
        }

        if (BackupCrypto.isEncryptedEnvelope(parsed)) {
            val plain = BackupCrypto.decrypt(parsed, passphrase ?: "")
            val inner = try {
                JSONObject(plain)
            } catch (_: Exception) {
                throw IllegalArgumentException("Decrypted backup is corrupted")
            }
            importConfig(inner)
        } else {
            if (!allowPlaintext) {
                throw IllegalStateException("UNENCRYPTED_LEGACY_BACKUP")
            }
            importConfig(parsed)
        }
    }

    private fun importConfig(payload: JSONObject) {
        val settingsObj = payload.optJSONObject("settings")
        val rulesArr = payload.optJSONArray("rules")
        val templatesArr = payload.optJSONArray("templates")
        val numbersArr = payload.optJSONArray("numbers")
        if (settingsObj == null && rulesArr == null && templatesArr == null && numbersArr == null) {
            throw IllegalArgumentException("Backup file contains no ReplyX configuration data")
        }
        if (rulesArr != null && rulesArr.length() > 200) {
            throw IllegalArgumentException("Too many rules in backup (max 200)")
        }
        if (templatesArr != null && templatesArr.length() > 200) {
            throw IllegalArgumentException("Too many templates in backup (max 200)")
        }
        if (numbersArr != null && numbersArr.length() > 2000) {
            throw IllegalArgumentException("Too many numbers in backup (max 2000)")
        }

        val allowedSettings = setOf(
            Settings.MASTER_ENABLED, Settings.PAUSE_UNTIL, Settings.DEFAULT_DELAY_SECONDS,
            Settings.DEFAULT_SMS_MESSAGE, Settings.DEFAULT_SMS_ENABLED, Settings.COUNTER_RESET_MODE,
            Settings.QUIET_ENABLED, Settings.QUIET_START, Settings.QUIET_END,
            Settings.DAILY_SUMMARY_ENABLED, Settings.DAILY_SUMMARY_MINUTE, Settings.THEME,
            Settings.WHATSAPP_MODE, Settings.BRIDGE_URL, Settings.DEFAULT_COUNTRY_CODE,
            Settings.DEDUPE_MINUTES, Settings.LIST_MODE, Settings.SIM_SUBSCRIPTION_ID,
            Settings.REPLY_ON_REJECTED, Settings.REPLY_EXPIRY_MINUTES, Settings.RULE_PRIORITY_MODE,
            Settings.AVAILABILITY_REASON, Settings.CALLBACK_ETA_MINUTES,
            Settings.MAX_REPLIES_PER_NUMBER_DAY, Settings.MAX_SMS_PER_DAY,
            Settings.AUTO_RETRY_SMS, Settings.NOTIFICATION_PRIVACY, Settings.HISTORY_RETENTION_DAYS,
        )

        val db = Db.get(context).writableDatabase
        db.beginTransaction()
        try {
            settingsObj?.keys()?.forEach { key ->
                if (key in allowedSettings) {
                    val v = settingsObj.optString(key, "").take(2000)
                    db.insertWithOnConflict(
                        "settings", null,
                        ContentValues().apply {
                            put("key", key)
                            put("value", v)
                        },
                        android.database.sqlite.SQLiteDatabase.CONFLICT_REPLACE,
                    )
                }
            }

            if (rulesArr != null) {
                db.delete("rule_messages", null, null)
                db.delete("rules", null, null)
                for (i in 0 until rulesArr.length()) {
                    val obj = rulesArr.getJSONObject(i)
                    val clone = JSONObject(obj.toString()).apply { remove("id") }
                    saveRule(clone)
                }
            }

            if (templatesArr != null) {
                db.delete("message_templates", null, null)
                for (i in 0 until templatesArr.length()) {
                    val body = templatesArr.getJSONObject(i).optString("body", "").trim().take(2000)
                    if (body.isNotEmpty()) {
                        db.insert("message_templates", null, ContentValues().apply {
                            put("body", body)
                            put("created_at", System.currentTimeMillis() + i)
                        })
                    }
                }
            }

            if (numbersArr != null) {
                db.delete("number_list", null, null)
                val cc = Settings.countryCode(context)
                for (i in 0 until numbersArr.length()) {
                    val obj = numbersArr.getJSONObject(i)
                    val e164 = PhoneNumbers.toReplyE164(obj.optString("e164", ""), cc, context) ?: continue
                    db.insertWithOnConflict(
                        "number_list", null,
                        ContentValues().apply {
                            put("e164", e164)
                            if (!obj.isNull("note")) put("note", obj.optString("note").take(200))
                        },
                        android.database.sqlite.SQLiteDatabase.CONFLICT_IGNORE,
                    )
                }
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }

        Db.get(context).invalidateSettingsCache()
        AlarmScheduler.rescheduleAll(context)
        ReplyXWidgetProvider.refreshAll(context)
    }

    /** Produces a PII-redacted diagnostics JSON snapshot for troubleshooting. */
    private fun exportDiagnostics(): JSONObject {
        val pkg = context.packageManager.getPackageInfo(context.packageName, 0)
        val recentEvents = JSONArray()
        val phoneLike = Regex("\\+?\\d[\\d\\s\\-()]{5,}\\d")
        Db.get(context).readableDatabase.rawQuery(
            "SELECT kind, detail, created_at FROM health_events ORDER BY created_at DESC LIMIT 30",
            null,
        ).use { c ->
            while (c.moveToNext()) {
                val rawDetail = c.getString(1)
                val safeDetail = rawDetail?.let { d ->
                    phoneLike.replace(d) { m -> AppLog.redactNumber(m.value) }
                }
                recentEvents.put(
                    JSONObject()
                        .put("kind", c.getString(0))
                        .putOrNull("detail", safeDetail)
                        .put("createdAt", c.getLong(2))
                )
            }
        }

        return JSONObject()
            .put("app", "ReplyX")
            .put("version", pkg.versionName ?: "?")
            .put("dbVersion", Db.VERSION)
            .put("backupEncryption", "${BackupCrypto.CIPHER_NAME} / ${BackupCrypto.KDF_NAME}")
            .put("manufacturer", Build.MANUFACTURER)
            .put("model", Build.MODEL)
            .put("android", Build.VERSION.RELEASE)
            .put("sdkInt", Build.VERSION.SDK_INT)
            .put("health", Stats.health(context))
            .put("today", Stats.asJson(Stats.today(context)))
            .put("ruleCount", RuleEngine.loadOrderedRules(context, enabledOnly = false).size)
            .put("recentHealthEvents", recentEvents)
    }

    private fun testSend(channel: String, toE164: String, text: String) {
        when (channel) {
            Db.CHANNEL_SMS -> {
                val outboxId = Db.get(context).writableDatabase.insert("outbox", null,
                    ContentValues().apply {
                        put("channel", Db.CHANNEL_SMS)
                        put("to_e164", toE164)
                        put("body", text)
                        put("status", Db.STATUS_PENDING)
                        put("scheduled_at", System.currentTimeMillis())
                        put("attempt_count", 1)
                    })
                SmsSender.send(context, outboxId, toE164, text)
            }
            else -> {
                val mode = Settings.str(context, Settings.WHATSAPP_MODE, Settings.WA_MODE_BRIDGE)
                if (mode == Settings.WA_MODE_DEVICE) {
                    WhatsAppAutomationService.send(context, toE164, text)
                } else {
                    BridgeClient.sendWhatsApp(context, toE164, text)
                }
            }
        }
    }

    private fun openSystemPage(key: String) {
        val intent = when (key) {
            "battery" -> DeviceSetup.batteryOptimizationIntent(context)
            "exact_alarms" -> DeviceSetup.exactAlarmIntent(context)
                ?: DeviceSetup.appSettingsIntent(context)
            "autostart" -> DeviceSetup.autostartIntent(context)
            "battery_saver" -> DeviceSetup.batterySaverIntent(context)
            "accessibility" -> WhatsAppAutomationService.settingsIntent()
            else -> DeviceSetup.appSettingsIntent(context)
        }
        (activity() ?: context).startActivity(intent)
    }

    private fun reply(result: MethodChannel.Result, block: () -> JSONObject) {
        try {
            result.success(block().toString())
        } catch (e: Exception) {
            AppLog.w(TAG, "channel call failed", e)
            result.error(errorCode(e), e.message ?: e.javaClass.simpleName, null)
        }
    }

    private fun replyAsync(result: MethodChannel.Result, block: () -> JSONObject) {
        AppExecutors.io.execute {
            if (disposed.get()) return@execute
            try {
                val value = block().toString()
                if (!disposed.get()) {
                    main.post {
                        if (!disposed.get()) result.success(value)
                    }
                }
            } catch (e: Exception) {
                AppLog.w(TAG, "async channel call failed", e)
                if (!disposed.get()) {
                    main.post {
                        if (!disposed.get()) result.error(errorCode(e), e.message ?: e.javaClass.simpleName, null)
                    }
                }
            }
        }
    }

    private fun errorCode(e: Exception): String = when (e) {
        is BridgeClient.BridgeError -> e.code
        is SmsSender.SmsFailure -> "sms_failed"
        is IllegalArgumentException -> "invalid_input"
        is IllegalStateException -> "invalid_state"
        else -> "native_error"
    }

    companion object {
        private const val TAG = "NativeApi"
        const val CHANNEL = "cc.ubermensch.ctm/native"
    }
}
