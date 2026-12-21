package arm.sri.cbe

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
            "bootstrap" -> replyAsync(result) {
                val (rulesArr, conflictsArr) = rulesAndConflictsJson()
                JSONObject()
                    .put("status", status())
                    .put("rules", rulesArr)
                    .put("conflicts", conflictsArr)
                    .put("templates", templates())
            }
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
                WatchdogService.requestTileRefresh(context)
                ModeSwitcher.requestModeTileRefresh(context)
                ReplyXWidgetProvider.refreshAll(context)
                ReplyXModeWidgetProvider.refreshAll(context)
                AutomationState.notifyAllSurfaces(context)
                status()
            }

            // ---- rules & simulator ------------------------------------------------
            "getRules" -> replyAsync(result) {
                val (rulesArr, conflictsArr) = rulesAndConflictsJson()
                JSONObject()
                    .put("rules", rulesArr)
                    .put("conflicts", conflictsArr)
            }
            "saveRule" -> replyAsync(result) {
                val id = saveRule(JSONObject(call.argument<String>("rule")!!))
                val (rulesArr, conflictsArr) = rulesAndConflictsJson()
                JSONObject()
                    .put("id", id)
                    .put("rules", rulesArr)
                    .put("conflicts", conflictsArr)
            }
            "deleteRule" -> replyAsync(result) {
                val id = call.argument<Number>("id")!!.toLong()
                Db.get(context).writableDatabase.delete(
                    "rules", "id = ?", arrayOf(id.toString())
                )
                val (rulesArr, conflictsArr) = rulesAndConflictsJson()
                JSONObject()
                    .put("rules", rulesArr)
                    .put("conflicts", conflictsArr)
            }
            "toggleRule" -> replyAsync(result) {
                val id = call.argument<Number>("id")!!.toLong()
                val enabled = if (call.argument<Boolean>("enabled") == true) 1 else 0
                Db.get(context).writableDatabase.update(
                    "rules",
                    ContentValues().apply { put("enabled", enabled) },
                    "id = ?",
                    arrayOf(id.toString()),
                )
                val (rulesArr, conflictsArr) = rulesAndConflictsJson()
                JSONObject()
                    .put("rules", rulesArr)
                    .put("conflicts", conflictsArr)
            }
            "reorderRules" -> replyAsync(result) {
                val ids = call.argument<List<Number>>("ids")!!
                val db = Db.get(context).writableDatabase
                db.beginTransaction()
                try {
                    ids.forEachIndexed { position, id ->
                        db.execSQL("UPDATE rules SET position = ? WHERE id = ?", arrayOf<Any>(position, id.toLong()))
                    }
                    db.setTransactionSuccessful()
                } finally {
                    db.endTransaction()
                }
                val (rulesArr, conflictsArr) = rulesAndConflictsJson()
                JSONObject()
                    .put("rules", rulesArr)
                    .put("conflicts", conflictsArr)
            }
            "simulateRule" -> replyAsync(result) {
                RuleEngine.simulate(
                    context = context,
                    rawNumber = call.argument<String>("number") ?: "",
                    attemptOverride = call.argument<Number>("attempt")?.toInt(),
                    atMs = call.argument<Number>("atMs")?.toLong() ?: System.currentTimeMillis(),
                    knownOverride = call.argument<Boolean>("known"),
                )
            }

            // ---- templates --------------------------------------------------------
            "getTemplates" -> replyAsync(result) { JSONObject().put("templates", templates()) }
            "saveTemplate" -> replyAsync(result) {
                val id = saveTemplate(
                    id = call.argument<Number>("id")?.toLong(),
                    body = call.argument<String>("body")!!,
                    modeId = call.argument<Number>("modeId")?.toLong(),
                )
                JSONObject().put("id", id).put("templates", templates())
            }
            "deleteTemplate" -> replyAsync(result) {
                val id = call.argument<Number>("id")!!.toLong()
                Db.get(context).writableDatabase.delete(
                    "message_templates", "id = ?", arrayOf(id.toString())
                )
                JSONObject().put("templates", templates())
            }

            // ---- modes ------------------------------------------------------------
            "getModes" -> replyAsync(result) { modesPayload() }
            "getAutoModeStatus" -> replyAsync(result) { autoModeStatus() }
            "getBondedDevices" -> replyAsync(result) { bondedDevices() }
            "requestAutoPermission" -> {
                val permission = call.argument<String>("permission")
                val activity = activity()
                val allowed = setOf(
                    android.Manifest.permission.READ_CALENDAR,
                    android.Manifest.permission.BLUETOOTH_CONNECT,
                )
                if (permission == null || permission !in allowed) {
                    result.error("invalid_input", "Unsupported permission", null)
                } else if (activity == null) {
                    result.error("no_activity", "The app window is not available", null)
                } else {
                    if (context.checkSelfPermission(permission) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        activity.requestPermissions(arrayOf(permission), MainActivity.PERMISSION_REQUEST_CODE)
                    }
                    result.success(JSONObject().put("ok", true).toString())
                }
            }
            "getReplyStats" -> replyAsync(result) { replyStats(call.argument<Number>("days")?.toInt() ?: 7) }
            "saveMode" -> replyAsync(result) {
                val id = saveMode(
                    id = call.argument<Number>("id")?.toLong(),
                    name = call.argument<String>("name")!!,
                )
                ModeSwitcher.notifyAllSurfaces(context)
                modesPayload().put("id", id)
            }
            "deleteMode" -> replyAsync(result) {
                deleteMode(call.argument<Number>("id")!!.toLong())
                ModeSwitcher.notifyAllSurfaces(context)
                modesPayload()
            }
            "setActiveMode" -> replyAsync(result) {
                val modeId = call.argument<Number>("modeId")?.toLong() ?: 0L
                val outcome = AutomationState.selectMode(context, modeId)
                if (!outcome.ok) {
                    val message = when (outcome.reason) {
                        "permissions_missing" ->
                            "Grant Phone, Call log, and SMS permissions before activating a mode."
                        "mode_not_found" -> "That mode no longer exists."
                        else -> "Could not activate mode."
                    }
                    throw IllegalStateException(message)
                }
                status()
            }
            "requestPinModeWidget" -> replyAsync(result) {
                val ok = requestPinModeWidget()
                JSONObject().put("supported", ok).put("ok", ok)
            }

            // ---- favorites & contacts ---------------------------------------------
            "getContacts" -> replyAsync(result) {
                val search = call.argument<String>("search")
                val granted = Contacts.hasReadPermission(context)
                val list = JSONArray()
                if (granted) {
                    Contacts.listPhoneContacts(context, search).forEach { c ->
                        list.put(
                            JSONObject()
                                .put("name", c.name)
                                .put("e164", c.e164)
                                .put("pretty", c.pretty)
                        )
                    }
                }
                JSONObject().put("granted", granted).put("contacts", list)
            }
            "getFavorites" -> replyAsync(result) { JSONObject().put("favorites", favoritesJson()) }
            "saveFavorite" -> replyAsync(result) {
                val id = saveFavorite(
                    id = call.argument<Number>("id")?.toLong(),
                    rawNumber = call.argument<String>("number")!!,
                    rawName = call.argument<String>("name"),
                )
                JSONObject().put("id", id).put("favorites", favoritesJson())
            }
            "deleteFavorite" -> replyAsync(result) {
                val favId = call.argument<Number>("id")!!.toLong()
                Db.get(context).writableDatabase.delete(
                    "favorites", "id = ?", arrayOf(favId.toString())
                )
                JSONObject().put("favorites", favoritesJson())
            }
            "saveFavoriteMessage" -> replyAsync(result) {
                val id = saveFavoriteMessage(
                    id = call.argument<Number>("id")?.toLong(),
                    favoriteId = call.argument<Number>("favoriteId")!!.toLong(),
                    body = call.argument<String>("body")!!,
                    modeId = call.argument<Number>("modeId")?.toLong(),
                    isSelected = call.argument<Boolean>("isSelected") == true,
                )
                JSONObject().put("id", id).put("favorites", favoritesJson())
            }
            "selectFavoriteMessage" -> replyAsync(result) {
                selectFavoriteMessage(
                    favoriteId = call.argument<Number>("favoriteId")!!.toLong(),
                    messageId = call.argument<Number>("messageId")!!.toLong(),
                )
                JSONObject().put("favorites", favoritesJson())
            }
            "deleteFavoriteMessage" -> replyAsync(result) {
                val msgId = call.argument<Number>("id")!!.toLong()
                Db.get(context).writableDatabase.delete(
                    "favorite_messages",
                    "id = ?",
                    arrayOf(msgId.toString()),
                )
                JSONObject().put("favorites", favoritesJson())
            }

            // ---- history & callbacks ----------------------------------------------
            "getLog" -> replyAsync(result) {
                JSONObject().put(
                    "entries",
                    logEntries(
                        limit = call.argument<Number>("limit")?.toInt() ?: 100,
                        offset = call.argument<Number>("offset")?.toInt() ?: 0,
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
            "getLogEntry" -> replyAsync(result) { logEntry(call.argument<Number>("id")!!.toLong()) }
            "findEntryForOutbox" -> replyAsync(result) {
                val outboxId = call.argument<Number>("outboxId")!!.toLong()
                val callId = Db.get(context).readableDatabase.rawQuery(
                    "SELECT missed_call_id FROM outbox WHERE id = ?",
                    arrayOf(outboxId.toString()),
                ).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else -1L }
                if (callId < 0) JSONObject() else logEntry(callId)
            }
            "markCallbackDone" -> replyAsync(result) {
                val callId = call.argument<Number>("id")!!.toLong()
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
            "retryOutbox" -> replyIoAsync(result) {
                Dispatcher.retry(context, call.argument<Number>("outboxId")!!.toLong())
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
                val id = call.argument<Number>("id")!!.toLong()
                Db.get(context).writableDatabase.delete(
                    "number_list", "id = ?", arrayOf(id.toString())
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
                    val requestedOne = call.argument<String>("permission")
                    val targets = if (!requestedOne.isNullOrBlank() &&
                        requestedOne in DeviceSetup.RUNTIME_PERMISSIONS
                    ) {
                        listOf(requestedOne)
                    } else {
                        DeviceSetup.RUNTIME_PERMISSIONS
                    }
                    val missing = targets.filterNot { perm ->
                        (perm == android.Manifest.permission.POST_NOTIFICATIONS &&
                            Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) ||
                            DeviceSetup.isGranted(context, perm)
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
            "requestSinglePermission" -> {
                val permission = call.argument<String>("permission")
                val activity = activity()
                if (permission.isNullOrBlank() || permission !in DeviceSetup.RUNTIME_PERMISSIONS) {
                    result.error("invalid_input", "Unsupported permission", null)
                } else if (activity == null) {
                    result.error("no_activity", "The app window is not available", null)
                } else if (DeviceSetup.isGranted(context, permission)) {
                    result.success(JSONObject().put("granted", true).put("requested", false).toString())
                } else {
                    val shouldShow = activity.shouldShowRequestPermissionRationale(permission)
                    activity.requestPermissions(
                        arrayOf(permission),
                        MainActivity.PERMISSION_REQUEST_CODE,
                    )
                    result.success(
                        JSONObject()
                            .put("granted", false)
                            .put("requested", true)
                            .put("shouldShowRationale", shouldShow)
                            .toString()
                    )
                }
            }
            "openSystemPage" -> reply(result) {
                openSystemPage(call.argument<String>("key")!!)
                JSONObject().put("ok", true)
            }
            "completeSetup" -> replyAsync(result) {
                val db = Db.get(context)
                when (call.argument<String>("selectedMode")) {
                    "bridge" -> {
                        db.setSetting(Settings.DEFAULT_SMS_ENABLED, "1")
                        db.setSetting(Settings.WHATSAPP_ENABLED, "1")
                        db.setSetting(Settings.WHATSAPP_MODE, Settings.WA_MODE_BRIDGE)
                    }
                    "device" -> {
                        db.setSetting(Settings.DEFAULT_SMS_ENABLED, "1")
                        db.setSetting(Settings.WHATSAPP_ENABLED, "1")
                        db.setSetting(Settings.WHATSAPP_MODE, Settings.WA_MODE_DEVICE)
                    }
                    else -> {
                        db.setSetting(Settings.DEFAULT_SMS_ENABLED, "1")
                        db.setSetting(Settings.DEFAULT_CHANNEL, Db.CHANNEL_SMS)
                    }
                }
                db.setSetting(Settings.SETUP_COMPLETE, "1")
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
            "bridgeRegister" -> replyIoAsync(result) {
                BridgeClient.registerDevice(
                    context,
                    call.argument<String>("inviteCode")!!.trim(),
                    call.argument<String>("name") ?: Build.MODEL,
                )
                status()
            }
            "bridgeCreateSession" -> replyIoAsync(result) {
                val handle = BridgeClient.createSession(context, call.argument<String>("phone")!!)
                JSONObject()
                    .put("sessionId", handle.sessionId)
                    .put("linkUrl", handle.linkUrl)
                    .put("expiresAt", handle.expiresAt)
            }
            "bridgeSessionStatus" -> replyIoAsync(result) {
                val sessionId = Settings.str(context, Settings.BRIDGE_SESSION_ID, "")
                if (sessionId.isBlank()) JSONObject().put("status", "none")
                else BridgeClient.sessionStatus(context, sessionId)
            }
            "bridgePairingCode" -> replyIoAsync(result) {
                val sessionId = Settings.str(context, Settings.BRIDGE_SESSION_ID, "")
                if (sessionId.isBlank()) throw IllegalStateException("Start linking first")
                val code = BridgeClient.requestPairingCode(context, sessionId)
                JSONObject().put("code", code ?: JSONObject.NULL).put("pending", code == null)
            }
            "bridgeStats" -> replyIoAsync(result) { BridgeClient.stats(context) }
            "bridgeReconnect" -> replyIoAsync(result) { BridgeClient.reconnect(context) }
            "bridgeLogout" -> replyIoAsync(result) {
                BridgeClient.logout(context)
                status()
            }

            // ---- on-device Linked Devices WhatsApp (whatsmeow) --------------------
            "localWaStatus" -> replyIoAsync(result) {
                LocalWhatsAppClient.status(context)
            }
            "localWaStartPairing" -> replyIoAsync(result) {
                val code = LocalWhatsAppClient.startPairing(context, call.argument<String>("phone")!!)
                JSONObject().put("code", code)
            }
            "localWaReconnect" -> replyIoAsync(result) {
                LocalWhatsAppClient.reconnect(context)
            }
            "localWaLogout" -> replyIoAsync(result) {
                LocalWhatsAppClient.logout(context)
                status()
            }
            "disableAccessibility" -> replyAsync(result) {
                val disabled = WhatsAppAutomationService.disableAccessibility(context)
                JSONObject()
                    .put("disabled", disabled)
                    .put("status", status())
            }

            "testSend" -> replyIoAsync(result) {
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
        val db = Db.get(context)
        val rdb = db.readableDatabase
        val today = Stats.today(context)
        val pkg = context.packageManager.getPackageInfo(context.packageName, 0)
        val now = System.currentTimeMillis()
        val rawCc = Settings.str(context, Settings.DEFAULT_COUNTRY_CODE, "auto").trim()
        val detectedCc = PhoneNumbers.detectDeviceCountryCode(context)
        val activeModeId = Settings.long(context, Settings.ACTIVE_MODE_ID, 0L)
        val activeModeInfo = activeModeSummary(activeModeId)

        var favCount = 0
        var tplCount = 0
        rdb.rawQuery(
            "SELECT (SELECT COUNT(*) FROM favorites), (SELECT COUNT(*) FROM message_templates)",
            null,
        ).use { c ->
            if (c.moveToFirst()) {
                favCount = c.getInt(0)
                tplCount = c.getInt(1)
            }
        }

        val smsAvailable = SmsSender.canSend(context)
        val bridgeLinked = BridgeClient.isLinked(context)
        val localStatus = LocalWhatsAppClient.status(context)
        val localLinked = localStatus.optBoolean("linked", false)
        val waInstalled = WhatsAppAutomationService.isWhatsAppInstalled(context)
        val a11yEnabled = WhatsAppAutomationService.isEnabled(context)

        return JSONObject()
            .put("appVersion", pkg.versionName ?: "?")
            .put("settings", db.allSettings())
            .put("today", Stats.asJson(today))
            .put("health", Stats.health(context, smsAvailable = smsAvailable))
            .put("resolvedCountryCode", Settings.countryCode(context))
            .put("legacyCountryWarning", rawCc == "90" && detectedCc != "90")
            .put("pauseUntil", Settings.pauseUntilMs(context, now))
            .put("bridgeLinked", bridgeLinked)
            .put("localWaLinked", localLinked)
            .put("whatsappInstalled", waInstalled)
            .put("accessibilityEnabled", a11yEnabled)
            .put("setupComplete", Settings.bool(context, Settings.SETUP_COMPLETE))
            .put("activeModeId", activeModeId)
            .putOrNull("activeModeName", activeModeInfo?.first)
            .putOrNull("activeModeTemplate", activeModeInfo?.second)
            .put("favoritesCount", favCount)
            .put("templatesCount", tplCount)
            .put(
                "transports",
                TransportStatus.toJson(
                    context = context,
                    smsPermission = smsAvailable,
                    waInstalled = waInstalled,
                    a11yEnabled = a11yEnabled,
                    bridgeLinked = bridgeLinked,
                    localStatus = localStatus,
                ),
            )
            .put("recent", logEntries(limit = 5, offset = 0, beforeOccurredAt = null, beforeId = null, dayStart = null, statusFilter = null, channelFilter = null, search = null, pendingCallbacksOnly = false))
    }

    private fun autoModeStatus(): JSONObject = JSONObject()
        .put("calendarGranted", AutoModes.calendarGranted(context))
        .put("bluetoothGranted", AutoModes.bluetoothGranted(context))
        .put("calendarBusy", AutoModes.calendarBusy(context))
        .put("drivingConnected", Settings.bool(context, Settings.DRIVING_CONNECTED, false))
        .put("appliedModeId", Settings.long(context, Settings.AUTO_MODE_APPLIED, 0L))

    /** Paired Bluetooth devices, for picking the car. Empty without permission. */
    @Suppress("MissingPermission")
    private fun bondedDevices(): JSONObject {
        val arr = JSONArray()
        if (AutoModes.bluetoothGranted(context)) {
            try {
                context.getSystemService(android.bluetooth.BluetoothManager::class.java)
                    ?.adapter?.bondedDevices?.sortedBy { it.name ?: it.address }?.forEach {
                        arr.put(JSONObject().put("name", it.name ?: it.address).put("address", it.address))
                    }
            } catch (_: SecurityException) {
            }
        }
        return JSONObject().put("devices", arr)
    }

    /** Replies sent and missed calls per day, plus the most frequent callers. */
    private fun replyStats(daysIn: Int): JSONObject {
        val days = daysIn.coerceIn(1, 90)
        val dayMs = 24 * 60 * 60 * 1000L
        val todayStart = Stats.startOfToday()
        val from = todayStart - (days - 1) * dayMs
        val db = Db.get(context).readableDatabase
        val missed = IntArray(days)
        val sent = IntArray(days)
        fun bucket(ts: Long) = ((Stats.startOfDay(ts) - from) / dayMs).toInt().coerceIn(0, days - 1)
        db.rawQuery("SELECT occurred_at FROM missed_calls WHERE occurred_at >= ?", arrayOf(from.toString()))
            .use { c -> while (c.moveToNext()) missed[bucket(c.getLong(0))]++ }
        db.rawQuery(
            "SELECT scheduled_at FROM outbox WHERE scheduled_at >= ? AND status IN (?,?,?,?)",
            arrayOf(from.toString(), Db.STATUS_SENT, Db.STATUS_DELIVERED, Db.STATUS_PARTIALLY_SENT, Db.STATUS_PARTIALLY_DELIVERED),
        ).use { c -> while (c.moveToNext()) sent[bucket(c.getLong(0))]++ }
        val perDay = JSONArray()
        for (i in 0 until days) {
            perDay.put(JSONObject().put("day", from + i * dayMs).put("missed", missed[i]).put("sent", sent[i]))
        }
        val top = JSONArray()
        db.rawQuery(
            "SELECT COALESCE(e164, number), MAX(contact_name), COUNT(*) AS n FROM missed_calls " +
                "WHERE occurred_at >= ? AND COALESCE(e164, number) IS NOT NULL " +
                "GROUP BY COALESCE(e164, number) ORDER BY n DESC LIMIT 5",
            arrayOf(from.toString()),
        ).use { c ->
            while (c.moveToNext()) {
                top.put(JSONObject().put("number", c.getString(0)).putOrNull("name", c.getString(1)).put("count", c.getInt(2)))
            }
        }
        return JSONObject().put("days", perDay).put("topCallers", top)
            .put("totalMissed", missed.sum()).put("totalSent", sent.sum())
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

            Settings.DEFAULT_CHANNEL -> {
                if (value !in setOf(Db.CHANNEL_SMS, Db.CHANNEL_WHATSAPP, Db.CHANNEL_BOTH)) {
                    throw IllegalArgumentException("Unsupported reply channel: $value")
                }
                db.writableDatabase.execSQL("UPDATE rules SET channel = ?", arrayOf(value))
            }

            Settings.DAILY_SUMMARY_ENABLED, Settings.DAILY_SUMMARY_MINUTE ->
                AlarmScheduler.scheduleDailySummary(context)

            Settings.CALENDAR_MODE_ENABLED, Settings.CALENDAR_MODE_ID,
            Settings.DRIVING_MODE_ENABLED, Settings.DRIVING_MODE_ID, Settings.DRIVING_BT_ADDRESS ->
                AutoModes.sync(context)

            Settings.HISTORY_RETENTION_DAYS -> {
                val days = value.toIntOrNull() ?: 0
                if (days > 0) db.pruneExpiredHistory(days)
            }

        }
    }

    private fun rulesAndConflictsJson(): Pair<JSONArray, JSONArray> {
        val loaded = RuleEngine.loadOrderedRules(context, enabledOnly = false)
        val out = JSONArray()
        loaded.forEach { r ->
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
        val warnings = RuleEngine.detectConflicts(loaded)
        return out to JSONArray(warnings)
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
            .rawQuery(
                """
                SELECT t.id, t.body, t.mode_id, m.name AS mode_name, t.created_at
                FROM message_templates t
                LEFT JOIN modes m ON m.id = t.mode_id
                ORDER BY t.id DESC
                """.trimIndent(),
                null,
            )
            .use { c ->
                while (c.moveToNext()) {
                    out.put(
                        JSONObject()
                            .put("id", c.long("id"))
                            .put("body", c.str("body"))
                            .putOrNull("modeId", c.longOrNull("mode_id"))
                            .putOrNull("modeName", c.strOrNull("mode_name"))
                            .put("createdAt", c.long("created_at"))
                    )
                }
            }
        return out
    }

    private fun saveTemplate(
        id: Long?,
        body: String,
        modeId: Long?,
    ): Long {
        val trimmed = body.trim()
        if (trimmed.isEmpty()) throw IllegalArgumentException("Template message cannot be empty")
        val cleanModeId = modeId?.takeIf { it > 0L }

        val db = Db.get(context).writableDatabase
        val resultId: Long
        db.beginTransaction()
        try {
            if (cleanModeId != null) {
                // One mode maps to at most one template; unmap any previous owner cleanly.
                db.execSQL(
                    "UPDATE message_templates SET mode_id = NULL WHERE mode_id = ? AND id != ?",
                    arrayOf(cleanModeId, id ?: -1L),
                )
            }
            resultId = if (id == null || id <= 0L) {
                db.insert("message_templates", null, ContentValues().apply {
                    put("body", trimmed)
                    if (cleanModeId != null) put("mode_id", cleanModeId) else putNull("mode_id")
                    put("created_at", System.currentTimeMillis())
                })
            } else {
                db.update(
                    "message_templates",
                    ContentValues().apply {
                        put("body", trimmed)
                        if (cleanModeId != null) put("mode_id", cleanModeId) else putNull("mode_id")
                    },
                    "id = ?",
                    arrayOf(id.toString()),
                )
                id
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        return resultId
    }

    private fun activeModeSummary(activeModeId: Long): Pair<String, String?>? {
        if (activeModeId <= 0L) return null
        Db.get(context).readableDatabase.rawQuery(
            """
            SELECT m.name, t.body
            FROM modes m
            LEFT JOIN message_templates t ON t.mode_id = m.id
            WHERE m.id = ?
            LIMIT 1
            """.trimIndent(),
            arrayOf(activeModeId.toString()),
        ).use { c ->
            if (!c.moveToFirst()) return null
            return c.getString(0) to if (c.isNull(1)) null else c.getString(1)
        }
    }

    private fun modesPayload(): JSONObject {
        val activeId = Settings.long(context, Settings.ACTIVE_MODE_ID, 0L)
        val arr = JSONArray()
        Db.get(context).readableDatabase.rawQuery(
            """
            SELECT m.id, m.name, m.created_at,
                   t.id AS template_id, t.body AS template_body
            FROM modes m
            LEFT JOIN message_templates t ON t.mode_id = m.id
            ORDER BY m.name COLLATE NOCASE ASC, m.id ASC
            """.trimIndent(),
            null,
        ).use { c ->
            while (c.moveToNext()) {
                arr.put(
                    JSONObject()
                        .put("id", c.long("id"))
                        .put("name", c.str("name"))
                        .put("createdAt", c.long("created_at"))
                        .putOrNull("templateId", c.longOrNull("template_id"))
                        .putOrNull("templateBody", c.strOrNull("template_body"))
                )
            }
        }
        return JSONObject().put("activeModeId", activeId).put("modes", arr)
    }

    private fun requestPinModeWidget(): Boolean {
        val mgr = android.appwidget.AppWidgetManager.getInstance(context)
        if (!mgr.isRequestPinAppWidgetSupported) return false
        val provider = android.content.ComponentName(context, ReplyXModeWidgetProvider::class.java)
        return mgr.requestPinAppWidget(provider, null, null)
    }

    private fun saveMode(id: Long?, name: String): Long {
        val trimmed = name.trim()
        if (trimmed.isEmpty()) throw IllegalArgumentException("Mode name cannot be empty")
        val db = Db.get(context).writableDatabase
        return try {
            if (id == null || id <= 0L) {
                db.insertOrThrow("modes", null, ContentValues().apply {
                    put("name", trimmed)
                    put("created_at", System.currentTimeMillis())
                })
            } else {
                db.update(
                    "modes",
                    ContentValues().apply { put("name", trimmed) },
                    "id = ?",
                    arrayOf(id.toString()),
                )
                id
            }
        } catch (e: android.database.sqlite.SQLiteConstraintException) {
            throw IllegalArgumentException("A mode named '$trimmed' already exists")
        }
    }

    private fun deleteMode(modeId: Long) {
        val db = Db.get(context)
        db.writableDatabase.delete("modes", "id = ?", arrayOf(modeId.toString()))
        if (Settings.long(context, Settings.ACTIVE_MODE_ID, 0L) == modeId) {
            db.setSetting(Settings.ACTIVE_MODE_ID, "0")
        }
    }

    private fun favoritesJson(): JSONArray {
        val db = Db.get(context).readableDatabase
        val messagesByFav = mutableMapOf<Long, JSONArray>()
        db.rawQuery(
            """
            SELECT fm.id, fm.favorite_id, fm.body, fm.mode_id,
                   m.name AS mode_name, fm.is_selected, fm.created_at
            FROM favorite_messages fm
            LEFT JOIN modes m ON m.id = fm.mode_id
            ORDER BY fm.is_selected DESC, fm.id DESC
            """.trimIndent(),
            null,
        ).use { mc ->
            while (mc.moveToNext()) {
                val favId = mc.long("favorite_id")
                messagesByFav.getOrPut(favId) { JSONArray() }.put(
                    JSONObject()
                        .put("id", mc.long("id"))
                        .put("favoriteId", favId)
                        .put("body", mc.str("body"))
                        .putOrNull("modeId", mc.longOrNull("mode_id"))
                        .putOrNull("modeName", mc.strOrNull("mode_name"))
                        .put("isSelected", mc.bool("is_selected"))
                        .put("createdAt", mc.long("created_at"))
                )
            }
        }

        val out = JSONArray()
        db.rawQuery(
            "SELECT * FROM favorites ORDER BY display_name COLLATE NOCASE ASC, id ASC",
            null,
        ).use { c ->
            while (c.moveToNext()) {
                val id = c.long("id")
                val e164 = c.str("e164")
                out.put(
                    JSONObject()
                        .put("id", id)
                        .put("e164", e164)
                        .put("pretty", PhoneNumbers.pretty(e164))
                        .put("displayName", c.str("display_name"))
                        .put("createdAt", c.long("created_at"))
                        .put("messages", messagesByFav[id] ?: JSONArray())
                )
            }
        }
        return out
    }

    private fun saveFavorite(id: Long?, rawNumber: String, rawName: String?): Long {
        val parsed = PhoneNumbers.classify(rawNumber, Settings.countryCode(context), context)
        val e164 = if (parsed.isReplyAllowed) parsed.e164 else null
        e164 ?: throw IllegalArgumentException(
            parsed.blockReason ?: "That does not look like a valid phone number"
        )
        val resolvedName = rawName?.trim()?.takeIf { it.isNotEmpty() }
            ?: Contacts.displayName(context, e164)
            ?: PhoneNumbers.pretty(e164)
        val db = Db.get(context).writableDatabase

        val existingId = db.rawQuery(
            "SELECT id FROM favorites WHERE e164 = ? LIMIT 1",
            arrayOf(e164),
        ).use { c -> if (c.moveToFirst()) c.getLong(0) else null }

        return if (id != null && id > 0L) {
            db.update(
                "favorites",
                ContentValues().apply {
                    put("e164", e164)
                    put("display_name", resolvedName)
                },
                "id = ?",
                arrayOf(id.toString()),
            )
            id
        } else if (existingId != null) {
            db.update(
                "favorites",
                ContentValues().apply { put("display_name", resolvedName) },
                "id = ?",
                arrayOf(existingId.toString()),
            )
            existingId
        } else {
            db.insert("favorites", null, ContentValues().apply {
                put("e164", e164)
                put("display_name", resolvedName)
                put("created_at", System.currentTimeMillis())
            })
        }
    }

    private fun saveFavoriteMessage(
        id: Long?,
        favoriteId: Long,
        body: String,
        modeId: Long?,
        isSelected: Boolean,
    ): Long {
        val trimmed = body.trim()
        if (trimmed.isEmpty()) throw IllegalArgumentException("Message cannot be empty")
        val cleanModeId = modeId?.takeIf { it > 0L }

        val db = Db.get(context).writableDatabase
        val resultId: Long
        db.beginTransaction()
        try {
            val hasAnyGeneral = db.rawQuery(
                "SELECT COUNT(*) FROM favorite_messages WHERE favorite_id = ? AND mode_id IS NULL",
                arrayOf(favoriteId.toString()),
            ).use { c -> c.moveToFirst() && c.getInt(0) > 0 }
            val effectiveSelected = isSelected || (cleanModeId == null && !hasAnyGeneral && (id == null || id <= 0L))

            if (effectiveSelected) {
                if (cleanModeId == null) {
                    db.execSQL(
                        "UPDATE favorite_messages SET is_selected = 0 WHERE favorite_id = ? AND mode_id IS NULL",
                        arrayOf(favoriteId),
                    )
                } else {
                    db.execSQL(
                        "UPDATE favorite_messages SET is_selected = 0 WHERE favorite_id = ? AND mode_id = ?",
                        arrayOf(favoriteId, cleanModeId),
                    )
                }
            }

            resultId = if (id == null || id <= 0L) {
                db.insert("favorite_messages", null, ContentValues().apply {
                    put("favorite_id", favoriteId)
                    put("body", trimmed)
                    if (cleanModeId != null) put("mode_id", cleanModeId) else putNull("mode_id")
                    put("is_selected", if (effectiveSelected) 1 else 0)
                    put("created_at", System.currentTimeMillis())
                })
            } else {
                db.update(
                    "favorite_messages",
                    ContentValues().apply {
                        put("body", trimmed)
                        if (cleanModeId != null) put("mode_id", cleanModeId) else putNull("mode_id")
                        put("is_selected", if (effectiveSelected) 1 else 0)
                    },
                    "id = ? AND favorite_id = ?",
                    arrayOf(id.toString(), favoriteId.toString()),
                )
                id
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        return resultId
    }

    private fun selectFavoriteMessage(favoriteId: Long, messageId: Long) {
        val db = Db.get(context).writableDatabase
        db.beginTransaction()
        try {
            val modeId = db.rawQuery(
                "SELECT mode_id FROM favorite_messages WHERE id = ? AND favorite_id = ?",
                arrayOf(messageId.toString(), favoriteId.toString()),
            ).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else null }

            if (modeId == null) {
                db.execSQL(
                    "UPDATE favorite_messages SET is_selected = 0 WHERE favorite_id = ? AND mode_id IS NULL",
                    arrayOf(favoriteId),
                )
            } else {
                db.execSQL(
                    "UPDATE favorite_messages SET is_selected = 0 WHERE favorite_id = ? AND mode_id = ?",
                    arrayOf(favoriteId, modeId),
                )
            }
            db.execSQL(
                "UPDATE favorite_messages SET is_selected = 1 WHERE id = ? AND favorite_id = ?",
                arrayOf(messageId, favoriteId),
            )
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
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

        val db = Db.get(context).readableDatabase
        val rows = ArrayList<JSONObject>()
        val callIds = ArrayList<Long>()
        db.rawQuery(
            """
            SELECT mc.id, mc.e164, mc.contact_name, mc.occurred_at, mc.attempt_index,
                   mc.state, mc.cancel_reason, mc.rule_name, mc.call_outcome,
                   mc.callback_done, mc.explanation
            FROM missed_calls mc
            WHERE $where
            ORDER BY mc.occurred_at DESC, mc.id DESC
            $tailClause
            """.trimIndent(),
            queryArgs,
        ).use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                val e164 = if (c.isNull(1)) null else c.getString(1)
                val contactName = if (c.isNull(2)) null else c.getString(2)
                callIds.add(id)
                rows.add(
                    JSONObject()
                        .put("id", id)
                        .putOrNull("e164", e164)
                        .put("display", contactName ?: PhoneNumbers.pretty(e164))
                        .putOrNull("contactName", contactName)
                        .put("occurredAt", c.getLong(3))
                        .putOrNull("attemptIndex", if (c.isNull(4)) null else c.getInt(4))
                        .put("state", c.getString(5))
                        .putOrNull("cancelReason", if (c.isNull(6)) null else c.getString(6))
                        .putOrNull("ruleName", if (c.isNull(7)) null else c.getString(7))
                        .putOrNull("callOutcome", if (c.isNull(8)) null else c.getString(8))
                        .put("callbackDone", c.getInt(9) != 0)
                        .putOrNull("explanation", if (c.isNull(10)) null else c.getString(10))
                )
            }
        }

        // Batch-aggregate outbox stats in a single indexed query instead of 3*N correlated subqueries.
        val msgCounts = HashMap<Long, Int>()
        val failCounts = HashMap<Long, Int>()
        val channelMap = HashMap<Long, String?>()
        if (callIds.isNotEmpty()) {
            val placeholders = callIds.joinToString(",") { "?" }
            val idArgs = Array(callIds.size) { idx -> callIds[idx].toString() }
            db.rawQuery(
                """
                SELECT missed_call_id,
                       COUNT(*),
                       SUM(CASE WHEN status = '${Db.STATUS_FAILED}' THEN 1 ELSE 0 END),
                       GROUP_CONCAT(DISTINCT channel)
                FROM outbox
                WHERE missed_call_id IN ($placeholders)
                GROUP BY missed_call_id
                """.trimIndent(),
                idArgs,
            ).use { oc ->
                while (oc.moveToNext()) {
                    val callId = oc.getLong(0)
                    msgCounts[callId] = oc.getInt(1)
                    failCounts[callId] = oc.getInt(2)
                    channelMap[callId] = if (oc.isNull(3)) null else oc.getString(3)
                }
            }
        }

        val out = JSONArray()
        rows.forEach { row ->
            val callId = row.getLong("id")
            row.put("messageCount", msgCounts[callId] ?: 0)
            row.put("failedCount", failCounts[callId] ?: 0)
            row.putOrNull("channels", channelMap[callId])
            out.put(row)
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
            .put("rules", rulesAndConflictsJson().first)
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
            Settings.DEFAULT_SMS_MESSAGE, Settings.DEFAULT_SMS_ENABLED, Settings.DEFAULT_CHANNEL,
            Settings.COUNTER_RESET_MODE, Settings.AUTO_CUT_ON_SCHEDULE,
            Settings.QUIET_ENABLED, Settings.QUIET_START, Settings.QUIET_END,
            Settings.DAILY_SUMMARY_ENABLED, Settings.DAILY_SUMMARY_MINUTE, Settings.THEME,
            // BRIDGE_URL is deliberately not importable: a crafted backup could redirect the
            // bearer token to an attacker's host.
            Settings.WHATSAPP_MODE, Settings.DEFAULT_COUNTRY_CODE,
            Settings.DEDUPE_MINUTES, Settings.LIST_MODE, Settings.SIM_SUBSCRIPTION_ID,
            Settings.REPLY_ON_REJECTED, Settings.REPLY_EXPIRY_MINUTES, Settings.RULE_PRIORITY_MODE,
            Settings.AVAILABILITY_REASON, Settings.FALLBACK_NAME, Settings.CALLBACK_ETA_MINUTES,
            Settings.MAX_REPLIES_PER_NUMBER_DAY, Settings.MAX_SMS_PER_DAY,
            Settings.AUTO_RETRY_SMS, Settings.NOTIFICATION_PRIVACY, Settings.HISTORY_RETENTION_DAYS,
            Settings.ACTIVE_MODE_ID, Settings.WHATSAPP_ENABLED, Settings.WHATSAPP_FALLBACK_TO_SMS,
            Settings.BRIDGE_CONSENT_ACCEPTED, Settings.CALENDAR_MODE_ENABLED, Settings.CALENDAR_MODE_ID,
            Settings.DRIVING_MODE_ENABLED, Settings.DRIVING_MODE_ID,
            Settings.DRIVING_BT_ADDRESS, Settings.DRIVING_BT_NAME,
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
                Dispatcher.sendWhatsAppChannel(context, toE164, text)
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

    private fun replyAsync(result: MethodChannel.Result, block: () -> JSONObject) =
        executeAsync(AppExecutors.ui, result, block)

    private fun replyIoAsync(result: MethodChannel.Result, block: () -> JSONObject) =
        executeAsync(AppExecutors.io, result, block)

    private fun executeAsync(
        executor: java.util.concurrent.Executor,
        result: MethodChannel.Result,
        block: () -> JSONObject,
    ) {
        executor.execute {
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
        is LocalWhatsAppClient.LocalWhatsAppError -> e.code
        is SmsSender.SmsFailure -> "sms_failed"
        is IllegalArgumentException -> "invalid_input"
        is IllegalStateException -> "invalid_state"
        else -> "native_error"
    }

    companion object {
        private const val TAG = "NativeApi"
        const val CHANNEL = "arm.sri.cbe/native"
    }
}
