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
import java.util.concurrent.Executors

/**
 * MethodChannel surface between Flutter and the native Kotlin engine.
 * Preserves all existing contracts including the excluded WhatsApp bridge/automation APIs.
 */
class NativeApi(private val context: Context, private val activity: () -> Activity?) {

    private val io = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())

    fun shutdown() {
        io.shutdown()
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // ---- state & pause ----------------------------------------------------
            "getStatus" -> reply(result) { status() }
            "getSettings" -> reply(result) { Db.get(context).allSettings() }
            "setSetting" -> reply(result) {
                val key = call.argument<String>("key")!!
                val value = call.argument<String>("value")!!
                applySetting(key, value)
                Db.get(context).allSettings()
            }
            "setPause" -> reply(result) {
                val untilMs = call.argument<Number>("untilMs")?.toLong() ?: 0L
                val masterEnabled = call.argument<Boolean>("masterEnabled")
                val db = Db.get(context)
                if (masterEnabled != null) {
                    db.setSetting(Settings.MASTER_ENABLED, if (masterEnabled) "1" else "0")
                }
                db.setSetting(Settings.PAUSE_UNTIL, untilMs.coerceAtLeast(0L).toString())
                if (Settings.bool(context, Settings.MASTER_ENABLED, true)) {
                    WatchdogService.ensureRunning(context)
                } else {
                    WatchdogService.stop(context)
                }
                WatchdogService.requestTileRefresh(context)
                ModeSwitcher.requestModeTileRefresh(context)
                ReplyXWidgetProvider.refreshAll(context)
                ReplyXModeWidgetProvider.refreshAll(context)
                status()
            }

            // ---- rules & simulator ------------------------------------------------
            "getRules" -> reply(result) {
                JSONObject()
                    .put("rules", rulesJson())
                    .put("conflicts", conflictsJson())
            }
            "saveRule" -> reply(result) {
                val id = saveRule(JSONObject(call.argument<String>("rule")!!))
                JSONObject()
                    .put("id", id)
                    .put("rules", rulesJson())
                    .put("conflicts", conflictsJson())
            }
            "deleteRule" -> reply(result) {
                val id = call.argument<Int>("id")!!.toLong()
                val oldVoice = Db.get(context).readableDatabase.rawQuery(
                    "SELECT voicemail_file_path FROM rules WHERE id = ?",
                    arrayOf(id.toString()),
                ).use { c -> if (c.moveToFirst()) c.strOrNull("voicemail_file_path") else null }
                Db.get(context).writableDatabase.delete(
                    "rules", "id = ?", arrayOf(id.toString())
                )
                VoicemailAudio.deleteGreetingIfUnreferenced(context, oldVoice)
                JSONObject()
                    .put("rules", rulesJson())
                    .put("conflicts", conflictsJson())
            }
            "toggleRule" -> reply(result) {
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
            "reorderRules" -> reply(result) {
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
            "simulateRule" -> reply(result) {
                RuleEngine.simulate(
                    context = context,
                    rawNumber = call.argument<String>("number") ?: "",
                    attemptOverride = call.argument<Int>("attempt"),
                    atMs = call.argument<Number>("atMs")?.toLong() ?: System.currentTimeMillis(),
                    knownOverride = call.argument<Boolean>("known"),
                )
            }

            // ---- templates --------------------------------------------------------
            "getTemplates" -> reply(result) { JSONObject().put("templates", templates()) }
            "saveTemplate" -> reply(result) {
                val id = saveTemplate(
                    id = call.argument<Number>("id")?.toLong(),
                    body = call.argument<String>("body")!!,
                    modeId = call.argument<Number>("modeId")?.toLong(),
                    voiceFilePath = call.argument<String>("voiceFilePath"),
                    updateVoiceFile = call.hasArgument("voiceFilePath"),
                )
                JSONObject().put("id", id).put("templates", templates())
            }
            "deleteTemplate" -> reply(result) {
                val id = call.argument<Int>("id")!!.toLong()
                val oldVoice = Db.get(context).readableDatabase.rawQuery(
                    "SELECT voice_file_path FROM message_templates WHERE id = ?",
                    arrayOf(id.toString()),
                ).use { c -> if (c.moveToFirst()) c.strOrNull("voice_file_path") else null }
                Db.get(context).writableDatabase.delete(
                    "message_templates", "id = ?", arrayOf(id.toString())
                )
                VoicemailAudio.deleteGreetingIfUnreferenced(context, oldVoice)
                JSONObject().put("templates", templates())
            }

            // ---- modes ------------------------------------------------------------
            "getModes" -> reply(result) { modesPayload() }
            "saveMode" -> reply(result) {
                val id = saveMode(
                    id = call.argument<Number>("id")?.toLong(),
                    name = call.argument<String>("name")!!,
                )
                ModeSwitcher.notifyAllSurfaces(context)
                modesPayload().put("id", id)
            }
            "saveModeVoicemail" -> reply(result) {
                saveModeVoicemail(
                    modeId = call.argument<Number>("id")!!.toLong(),
                    voicemailEnabled = call.argument<Boolean>("voicemailEnabled") != false,
                    greetingMode = call.argument<String>("voicemailGreetingMode") ?: "inherit",
                    voicemailText = call.argument<String>("voicemailText"),
                    voicemailFilePath = call.argument<String>("voicemailFilePath"),
                    updateFilePath = call.hasArgument("voicemailFilePath"),
                )
                ModeSwitcher.notifyAllSurfaces(context)
                modesPayload()
            }
            "deleteMode" -> reply(result) {
                deleteMode(call.argument<Number>("id")!!.toLong())
                ModeSwitcher.notifyAllSurfaces(context)
                modesPayload()
            }
            "setActiveMode" -> reply(result) {
                val modeId = call.argument<Number>("modeId")?.toLong() ?: 0L
                ModeSwitcher.setActiveMode(context, modeId)
                status()
            }
            "requestPinModeWidget" -> reply(result) {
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
            "getFavorites" -> reply(result) { JSONObject().put("favorites", favoritesJson()) }
            "saveFavorite" -> reply(result) {
                val id = saveFavorite(
                    id = call.argument<Number>("id")?.toLong(),
                    rawNumber = call.argument<String>("number")!!,
                    rawName = call.argument<String>("name"),
                )
                JSONObject().put("id", id).put("favorites", favoritesJson())
            }
            "deleteFavorite" -> reply(result) {
                val favId = call.argument<Number>("id")!!.toLong()
                val oldFiles = mutableListOf<String>()
                Db.get(context).readableDatabase.rawQuery(
                    "SELECT voice_file_path FROM favorite_messages WHERE favorite_id = ? AND voice_file_path IS NOT NULL",
                    arrayOf(favId.toString()),
                ).use { c -> while (c.moveToNext()) oldFiles.add(c.getString(0)) }
                Db.get(context).writableDatabase.delete(
                    "favorites", "id = ?", arrayOf(favId.toString())
                )
                oldFiles.forEach { VoicemailAudio.deleteGreetingIfUnreferenced(context, it) }
                JSONObject().put("favorites", favoritesJson())
            }
            "saveFavoriteMessage" -> reply(result) {
                val id = saveFavoriteMessage(
                    id = call.argument<Number>("id")?.toLong(),
                    favoriteId = call.argument<Number>("favoriteId")!!.toLong(),
                    body = call.argument<String>("body")!!,
                    modeId = call.argument<Number>("modeId")?.toLong(),
                    isSelected = call.argument<Boolean>("isSelected") == true,
                    voiceFilePath = call.argument<String>("voiceFilePath"),
                    updateVoiceFile = call.hasArgument("voiceFilePath"),
                    voicemailText = call.argument<String>("voicemailText"),
                    updateVoicemailText = call.hasArgument("voicemailText"),
                )
                JSONObject().put("id", id).put("favorites", favoritesJson())
            }
            "selectFavoriteMessage" -> reply(result) {
                selectFavoriteMessage(
                    favoriteId = call.argument<Number>("favoriteId")!!.toLong(),
                    messageId = call.argument<Number>("messageId")!!.toLong(),
                )
                JSONObject().put("favorites", favoritesJson())
            }
            "deleteFavoriteMessage" -> reply(result) {
                val msgId = call.argument<Number>("id")!!.toLong()
                val oldVoice = Db.get(context).readableDatabase.rawQuery(
                    "SELECT voice_file_path FROM favorite_messages WHERE id = ?",
                    arrayOf(msgId.toString()),
                ).use { c -> if (c.moveToFirst()) c.strOrNull("voice_file_path") else null }
                Db.get(context).writableDatabase.delete(
                    "favorite_messages",
                    "id = ?",
                    arrayOf(msgId.toString()),
                )
                VoicemailAudio.deleteGreetingIfUnreferenced(context, oldVoice)
                JSONObject().put("favorites", favoritesJson())
            }

            // ---- voicemail inbox, greetings & playback ----------------------------
            "getVoicemails" -> reply(result) { voicemailsPayload() }
            "markVoicemailRead" -> reply(result) {
                val vmId = call.argument<Number>("id")!!.toLong()
                val isRead = if (call.argument<Boolean>("isRead") == true) 1 else 0
                Db.get(context).writableDatabase.update(
                    "voicemails",
                    ContentValues().apply { put("is_read", isRead) },
                    "id = ?",
                    arrayOf(vmId.toString()),
                )
                voicemailsPayload()
            }
            "deleteVoicemail" -> reply(result) {
                val vmId = call.argument<Number>("id")!!.toLong()
                val path = Db.get(context).readableDatabase.rawQuery(
                    "SELECT file_path FROM voicemails WHERE id = ?",
                    arrayOf(vmId.toString()),
                ).use { c -> if (c.moveToFirst()) c.strOrNull("file_path") else null }
                Db.get(context).writableDatabase.delete("voicemails", "id = ?", arrayOf(vmId.toString()))
                VoicemailAudio.deleteManagedFile(context, path)
                voicemailsPayload()
            }
            "clearVoicemails" -> reply(result) {
                val paths = mutableListOf<String>()
                Db.get(context).readableDatabase.rawQuery("SELECT file_path FROM voicemails", null)
                    .use { c -> while (c.moveToNext()) paths.add(c.getString(0)) }
                Db.get(context).writableDatabase.delete("voicemails", null, null)
                paths.forEach { VoicemailAudio.deleteManagedFile(context, it) }
                voicemailsPayload()
            }
            "setVoicemailGreetingFile" -> reply(result) {
                val rawPath = call.argument<String>("filePath")?.trim().orEmpty()
                if (rawPath.isNotEmpty() && !VoicemailAudio.isManagedGreetingPath(context, rawPath)) {
                    throw IllegalArgumentException("Greeting file must be recorded inside ReplyX")
                }
                val oldPath = Settings.str(context, Settings.VOICEMAIL_GREETING_FILE, "")
                Db.get(context).setSetting(Settings.VOICEMAIL_GREETING_FILE, rawPath)
                if (rawPath.isNotEmpty()) {
                    Db.get(context).setSetting(Settings.VOICEMAIL_GREETING_MODE, Settings.VM_MODE_RECORDING)
                } else {
                    Db.get(context).setSetting(Settings.VOICEMAIL_GREETING_MODE, Settings.VM_MODE_TTS)
                }
                if (oldPath.isNotBlank() && oldPath != rawPath) {
                    VoicemailAudio.deleteGreetingIfUnreferenced(context, oldPath)
                }
                status()
            }
            "startGreetingRecording" -> reply(result) {
                VoicemailAudio.startGreetingRecording(
                    context,
                    call.argument<String>("prefix") ?: "greeting",
                )
            }
            "stopGreetingRecording" -> reply(result) {
                VoicemailAudio.stopGreetingRecording(
                    context,
                    save = call.argument<Boolean>("save") != false,
                )
            }
            "getGreetingRecordingStatus" -> reply(result) {
                VoicemailAudio.greetingRecordingStatus()
            }
            "playVoicemailAudio" -> replyAsync(result) {
                VoicemailAudio.playFile(
                    context,
                    call.argument<String>("filePath")!!,
                    markVoicemailId = call.argument<Number>("voicemailId")?.toLong(),
                )
            }
            "stopVoicemailPlayback" -> reply(result) {
                VoicemailAudio.stopPlayback()
            }
            "getVoicemailPlaybackStatus" -> reply(result) {
                VoicemailAudio.playbackStatus()
            }
            "previewVoicemailTts" -> replyAsync(result) {
                VoicemailAudio.speakPreview(
                    context,
                    call.argument<String>("text") ?: Settings.DEFAULT_VOICEMAIL_GREETING,
                    withBeep = call.argument<Boolean>("withBeep") == true,
                )
            }
            "getVoicemailStorageStats" -> reply(result) {
                VoicemailAudio.storageStats(context)
            }
            "cleanupVoicemailStorage" -> replyAsync(result) {
                val retention = Settings.int(context, Settings.VOICEMAIL_RETENTION_DAYS, 30)
                val expiredDeleted = VoicemailAudio.pruneExpiredVoicemails(context, retention)
                val orphansDeleted = VoicemailAudio.pruneOrphanFiles(context)
                VoicemailAudio.storageStats(context)
                    .put("expiredDeleted", expiredDeleted)
                    .put("orphansDeleted", orphansDeleted)
            }

            // ---- history & callbacks ----------------------------------------------
            "getLog" -> reply(result) {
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
            "getLogEntry" -> reply(result) { logEntry(call.argument<Int>("id")!!.toLong()) }
            "findEntryForOutbox" -> reply(result) {
                val outboxId = call.argument<Int>("outboxId")!!.toLong()
                val callId = Db.get(context).readableDatabase.rawQuery(
                    "SELECT missed_call_id FROM outbox WHERE id = ?",
                    arrayOf(outboxId.toString()),
                ).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else -1L }
                if (callId < 0) JSONObject() else logEntry(callId)
            }
            "markCallbackDone" -> reply(result) {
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
            "clearHistory" -> reply(result) {
                Db.get(context).writableDatabase.apply {
                    execSQL("DELETE FROM outbox")
                    execSQL("DELETE FROM missed_calls")
                }
                JSONObject().put("ok", true)
            }

            // ---- number list ------------------------------------------------------
            "getNumberList" -> reply(result) { JSONObject().put("numbers", numberList()) }
            "addNumber" -> reply(result) {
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
            "removeNumber" -> reply(result) {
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
            "exportDiagnostics" -> reply(result) { exportDiagnostics() }

            // ---- device setup -----------------------------------------------------
            "getSetupStatus" -> reply(result) {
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
            "completeSetup" -> reply(result) {
                Db.get(context).setSetting(Settings.SETUP_COMPLETE, "1")
                WatchdogService.ensureRunning(context)
                AlarmScheduler.scheduleDailySummary(context)
                WatchdogService.requestTileRefresh(context)
                ReplyXWidgetProvider.refreshAll(context)
                status()
            }

            // ---- SIM / message / country helpers ----------------------------------
            "getSims" -> reply(result) {
                val sims = JSONArray()
                SmsSender.subscriptions(context).forEach { (id, label) ->
                    sims.put(JSONObject().put("id", id).put("label", label))
                }
                JSONObject().put("sims", sims)
            }
            "getCountries" -> reply(result) {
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
            "describeMessage" -> reply(result) {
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

            // ---- on-device Linked Devices WhatsApp (whatsmeow) --------------------
            "localWaStatus" -> replyAsync(result) {
                LocalWhatsAppClient.status(context)
            }
            "localWaStartPairing" -> replyAsync(result) {
                val code = LocalWhatsAppClient.startPairing(context, call.argument<String>("phone")!!)
                JSONObject().put("code", code)
            }
            "localWaReconnect" -> replyAsync(result) {
                LocalWhatsAppClient.reconnect(context)
            }
            "localWaLogout" -> replyAsync(result) {
                LocalWhatsAppClient.logout(context)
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
        val activeModeId = Settings.long(context, Settings.ACTIVE_MODE_ID, 0L)
        val activeModeInfo = activeModeSummary(activeModeId)
        val favCount = Db.get(context).readableDatabase.rawQuery("SELECT COUNT(*) FROM favorites", null)
            .use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
        val tplCount = Db.get(context).readableDatabase.rawQuery("SELECT COUNT(*) FROM message_templates", null)
            .use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
        val unreadVmCount = Db.get(context).readableDatabase.rawQuery(
            "SELECT COUNT(*) FROM voicemails WHERE is_read = 0",
            null,
        ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }

        return JSONObject()
            .put("appVersion", pkg.versionName ?: "?")
            .put("settings", Db.get(context).allSettings())
            .put("today", Stats.asJson(today))
            .put("health", Stats.health(context))
            .put("resolvedCountryCode", Settings.countryCode(context))
            .put("legacyCountryWarning", rawCc == "90" && detectedCc != "90")
            .put("pauseUntil", Settings.pauseUntilMs(context, now))
            .put("bridgeLinked", BridgeClient.isLinked(context))
            .put("localWaLinked", LocalWhatsAppClient.isLinked(context))
            .put("whatsappInstalled", WhatsAppAutomationService.isWhatsAppInstalled(context))
            .put("accessibilityEnabled", WhatsAppAutomationService.isEnabled(context))
            .put("setupComplete", Settings.bool(context, Settings.SETUP_COMPLETE))
            .put("activeModeId", activeModeId)
            .putOrNull("activeModeName", activeModeInfo?.first)
            .putOrNull("activeModeTemplate", activeModeInfo?.second)
            .put("favoritesCount", favCount)
            .put("templatesCount", tplCount)
            .put("voicemailEnabled", Settings.bool(context, Settings.VOICEMAIL_ENABLED, false))
            .put("unreadVoicemailsCount", unreadVmCount)
            .put("recent", logEntries(limit = 5, offset = 0, beforeOccurredAt = null, beforeId = null, dayStart = null, statusFilter = null, channelFilter = null, search = null, pendingCallbacksOnly = false))
    }

    private fun applySetting(key: String, value: String) {
        val db = Db.get(context)
        db.setSetting(key, value)
        when (key) {
            Settings.MASTER_ENABLED -> {
                if (value == "1") {
                    db.setSetting(Settings.PAUSE_UNTIL, "0")
                    WatchdogService.ensureRunning(context)
                } else {
                    WatchdogService.stop(context)
                }
                WatchdogService.requestTileRefresh(context)
                ReplyXWidgetProvider.refreshAll(context)
            }

            Settings.PAUSE_UNTIL -> {
                WatchdogService.ensureRunning(context)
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

            Settings.HISTORY_RETENTION_DAYS -> {
                val days = value.toIntOrNull() ?: 0
                if (days > 0) db.pruneExpiredHistory(days)
            }

            Settings.VOICEMAIL_RETENTION_DAYS -> {
                val days = value.toIntOrNull() ?: 0
                if (days > 0) VoicemailAudio.pruneExpiredVoicemails(context, days)
            }

            Settings.VOICEMAIL_ENABLED -> {
                ReplyXModeWidgetProvider.refreshAll(context)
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
                    .put("voicemailEnabled", r.voicemailEnabled)
                    .put("voicemailGreetingMode", r.voicemailGreetingMode)
                    .putOrNull("voicemailText", r.voicemailText)
                    .putOrNull("voicemailFilePath", r.voicemailFilePath)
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

        val vmEnabled = json.optBoolean("voicemailEnabled", true)
        val rawVmMode = json.optString("voicemailGreetingMode", "inherit")
        val vmMode = if (rawVmMode in setOf("inherit", Settings.VM_MODE_TTS, Settings.VM_MODE_RECORDING)) {
            rawVmMode
        } else {
            "inherit"
        }
        val vmText = if (json.isNull("voicemailText")) null else json.optString("voicemailText").trim().takeIf { it.isNotEmpty() }
        val updateVmFile = json.has("voicemailFilePath")
        val vmFilePath = if (!updateVmFile || json.isNull("voicemailFilePath")) {
            null
        } else {
            json.optString("voicemailFilePath").trim().takeIf { it.isNotEmpty() }
        }
        if (vmFilePath != null && !VoicemailAudio.isManagedGreetingPath(context, vmFilePath)) {
            throw IllegalArgumentException("Voice recording must be stored inside ReplyX")
        }

        val values = ContentValues().apply {
            put("name", json.optString("name", "Rule").trim().take(120).ifEmpty { "Rule" })
            put("enabled", if (json.optBoolean("enabled", true)) 1 else 0)
            put("contact_filter", contactFilter)
            put("channel", channel)
            put("allow_in_quiet_hours", if (json.optBoolean("allowInQuietHours", false)) 1 else 0)
            put("voicemail_enabled", if (vmEnabled) 1 else 0)
            put("voicemail_greeting_mode", vmMode)
            if (vmText == null) putNull("voicemail_text") else put("voicemail_text", vmText)
            if (updateVmFile) {
                if (vmFilePath == null) putNull("voicemail_file_path") else put("voicemail_file_path", vmFilePath)
            }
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
        var oldVmFile: String? = null
        db.beginTransaction()
        try {
            if (json.isNull("id") || json.optLong("id", -1L) <= 0L) {
                val nextPosition = db.rawQuery("SELECT COALESCE(MAX(position), -1) + 1 FROM rules", null)
                    .use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
                values.put("position", nextPosition)
                id = db.insert("rules", null, values)
            } else {
                id = json.getLong("id")
                if (updateVmFile) {
                    oldVmFile = db.rawQuery(
                        "SELECT voicemail_file_path FROM rules WHERE id = ?",
                        arrayOf(id.toString()),
                    ).use { c -> if (c.moveToFirst()) c.strOrNull("voicemail_file_path") else null }
                }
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
        if (updateVmFile && !oldVmFile.isNullOrBlank() && oldVmFile != vmFilePath) {
            VoicemailAudio.deleteGreetingIfUnreferenced(context, oldVmFile)
        }
        return id
    }

    private fun templates(): JSONArray {
        val out = JSONArray()
        Db.get(context).readableDatabase
            .rawQuery(
                """
                SELECT t.id, t.body, t.mode_id, t.voice_file_path, m.name AS mode_name, t.created_at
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
                            .putOrNull("voiceFilePath", c.strOrNull("voice_file_path"))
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
        voiceFilePath: String? = null,
        updateVoiceFile: Boolean = false,
    ): Long {
        val trimmed = body.trim()
        if (trimmed.isEmpty()) throw IllegalArgumentException("Template message cannot be empty")
        val cleanModeId = modeId?.takeIf { it > 0L }
        val cleanVoicePath = voiceFilePath?.trim()?.takeIf { it.isNotEmpty() }
        if (cleanVoicePath != null && !VoicemailAudio.isManagedGreetingPath(context, cleanVoicePath)) {
            throw IllegalArgumentException("Voice recording must be stored inside ReplyX")
        }

        val db = Db.get(context).writableDatabase
        var oldVoicePath: String? = null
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
                    if (cleanVoicePath != null) put("voice_file_path", cleanVoicePath) else putNull("voice_file_path")
                    put("created_at", System.currentTimeMillis())
                })
            } else {
                if (updateVoiceFile) {
                    oldVoicePath = db.rawQuery(
                        "SELECT voice_file_path FROM message_templates WHERE id = ?",
                        arrayOf(id.toString()),
                    ).use { c -> if (c.moveToFirst()) c.strOrNull("voice_file_path") else null }
                }
                db.update(
                    "message_templates",
                    ContentValues().apply {
                        put("body", trimmed)
                        if (cleanModeId != null) put("mode_id", cleanModeId) else putNull("mode_id")
                        if (updateVoiceFile) {
                            if (cleanVoicePath != null) put("voice_file_path", cleanVoicePath) else putNull("voice_file_path")
                        }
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
        if (updateVoiceFile && !oldVoicePath.isNullOrBlank() && oldVoicePath != cleanVoicePath) {
            VoicemailAudio.deleteGreetingIfUnreferenced(context, oldVoicePath)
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
                   m.voicemail_enabled, m.voicemail_greeting_mode, m.voicemail_text, m.voicemail_file_path,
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
                        .put("voicemailEnabled", c.int("voicemail_enabled", 1) != 0)
                        .put("voicemailGreetingMode", c.str("voicemail_greeting_mode", "inherit"))
                        .putOrNull("voicemailText", c.strOrNull("voicemail_text"))
                        .putOrNull("voicemailFilePath", c.strOrNull("voicemail_file_path"))
                        .putOrNull("templateId", c.longOrNull("template_id"))
                        .putOrNull("templateBody", c.strOrNull("template_body"))
                )
            }
        }
        return JSONObject().put("activeModeId", activeId).put("modes", arr)
    }

    private fun saveModeVoicemail(
        modeId: Long,
        voicemailEnabled: Boolean,
        greetingMode: String,
        voicemailText: String?,
        voicemailFilePath: String?,
        updateFilePath: Boolean,
    ) {
        val validMode = if (greetingMode in setOf("inherit", Settings.VM_MODE_TTS, Settings.VM_MODE_RECORDING)) {
            greetingMode
        } else {
            "inherit"
        }
        val cleanText = voicemailText?.trim()?.takeIf { it.isNotEmpty() }
        val cleanFile = voicemailFilePath?.trim()?.takeIf { it.isNotEmpty() }
        if (cleanFile != null && !VoicemailAudio.isManagedGreetingPath(context, cleanFile)) {
            throw IllegalArgumentException("Voice recording must be stored inside ReplyX")
        }

        val db = Db.get(context).writableDatabase
        val oldFile = if (updateFilePath) {
            db.rawQuery(
                "SELECT voicemail_file_path FROM modes WHERE id = ?",
                arrayOf(modeId.toString()),
            ).use { c -> if (c.moveToFirst()) c.strOrNull("voicemail_file_path") else null }
        } else null

        db.update(
            "modes",
            ContentValues().apply {
                put("voicemail_enabled", if (voicemailEnabled) 1 else 0)
                put("voicemail_greeting_mode", validMode)
                if (cleanText != null) put("voicemail_text", cleanText) else putNull("voicemail_text")
                if (updateFilePath) {
                    if (cleanFile != null) put("voicemail_file_path", cleanFile) else putNull("voicemail_file_path")
                }
            },
            "id = ?",
            arrayOf(modeId.toString()),
        )
        if (updateFilePath && !oldFile.isNullOrBlank() && oldFile != cleanFile) {
            VoicemailAudio.deleteGreetingIfUnreferenced(context, oldFile)
        }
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
        val oldFile = db.readableDatabase.rawQuery(
            "SELECT voicemail_file_path FROM modes WHERE id = ?",
            arrayOf(modeId.toString()),
        ).use { c -> if (c.moveToFirst()) c.strOrNull("voicemail_file_path") else null }
        db.writableDatabase.delete("modes", "id = ?", arrayOf(modeId.toString()))
        VoicemailAudio.deleteGreetingIfUnreferenced(context, oldFile)
        if (Settings.long(context, Settings.ACTIVE_MODE_ID, 0L) == modeId) {
            db.setSetting(Settings.ACTIVE_MODE_ID, "0")
        }
    }

    private fun favoritesJson(): JSONArray {
        val db = Db.get(context).readableDatabase
        val messagesByFav = mutableMapOf<Long, JSONArray>()
        db.rawQuery(
            """
            SELECT fm.id, fm.favorite_id, fm.body, fm.mode_id, fm.voice_file_path, fm.voicemail_text,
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
                        .putOrNull("voiceFilePath", mc.strOrNull("voice_file_path"))
                        .putOrNull("voicemailText", mc.strOrNull("voicemail_text"))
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
        voiceFilePath: String? = null,
        updateVoiceFile: Boolean = false,
        voicemailText: String? = null,
        updateVoicemailText: Boolean = false,
    ): Long {
        val trimmed = body.trim()
        if (trimmed.isEmpty()) throw IllegalArgumentException("Message cannot be empty")
        val cleanModeId = modeId?.takeIf { it > 0L }
        val cleanVoicePath = voiceFilePath?.trim()?.takeIf { it.isNotEmpty() }
        val cleanVoicemailText = voicemailText?.trim()?.takeIf { it.isNotEmpty() }
        if (cleanVoicePath != null && !VoicemailAudio.isManagedGreetingPath(context, cleanVoicePath)) {
            throw IllegalArgumentException("Voice recording must be stored inside ReplyX")
        }

        val db = Db.get(context).writableDatabase
        var oldVoicePath: String? = null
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
                    if (cleanVoicePath != null) put("voice_file_path", cleanVoicePath) else putNull("voice_file_path")
                    if (cleanVoicemailText != null) put("voicemail_text", cleanVoicemailText) else putNull("voicemail_text")
                    put("is_selected", if (effectiveSelected) 1 else 0)
                    put("created_at", System.currentTimeMillis())
                })
            } else {
                if (updateVoiceFile) {
                    oldVoicePath = db.rawQuery(
                        "SELECT voice_file_path FROM favorite_messages WHERE id = ? AND favorite_id = ?",
                        arrayOf(id.toString(), favoriteId.toString()),
                    ).use { c -> if (c.moveToFirst()) c.strOrNull("voice_file_path") else null }
                }
                db.update(
                    "favorite_messages",
                    ContentValues().apply {
                        put("body", trimmed)
                        if (cleanModeId != null) put("mode_id", cleanModeId) else putNull("mode_id")
                        if (updateVoiceFile) {
                            if (cleanVoicePath != null) put("voice_file_path", cleanVoicePath) else putNull("voice_file_path")
                        }
                        if (updateVoicemailText) {
                            if (cleanVoicemailText != null) put("voicemail_text", cleanVoicemailText) else putNull("voicemail_text")
                        }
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
        if (updateVoiceFile && !oldVoicePath.isNullOrBlank() && oldVoicePath != cleanVoicePath) {
            VoicemailAudio.deleteGreetingIfUnreferenced(context, oldVoicePath)
        }
        return resultId
    }

    private fun voicemailsPayload(): JSONObject {
        val out = JSONArray()
        var unreadCount = 0
        Db.get(context).readableDatabase.rawQuery(
            "SELECT * FROM voicemails ORDER BY created_at DESC, id DESC LIMIT 500",
            null,
        ).use { c ->
            while (c.moveToNext()) {
                val e164 = c.strOrNull("e164")
                val isRead = c.bool("is_read")
                if (!isRead) unreadCount++
                out.put(
                    JSONObject()
                        .put("id", c.long("id"))
                        .putOrNull("missedCallId", c.longOrNull("missed_call_id"))
                        .putOrNull("e164", e164)
                        .put("display", c.strOrNull("contact_name") ?: e164?.let { PhoneNumbers.pretty(it) } ?: c.strOrNull("number") ?: "Unknown caller")
                        .put("prettyNumber", e164?.let { PhoneNumbers.pretty(it) } ?: c.strOrNull("number") ?: "")
                        .put("filePath", c.str("file_path"))
                        .put("durationMs", c.long("duration_ms"))
                        .put("greetingSource", c.str("greeting_source", Settings.VM_MODE_TTS))
                        .putOrNull("greetingLabel", c.strOrNull("greeting_label"))
                        .putOrNull("greetingText", c.strOrNull("greeting_text"))
                        .put("createdAt", c.long("created_at"))
                        .put("isRead", isRead)
                )
            }
        }
        return JSONObject()
            .put("unreadCount", unreadCount)
            .put("voicemails", out)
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
            Settings.ACTIVE_MODE_ID,
            Settings.VOICEMAIL_ENABLED, Settings.VOICEMAIL_ANSWER_DELAY_SECONDS,
            Settings.VOICEMAIL_MAX_DURATION_SECONDS, Settings.VOICEMAIL_GREETING_MODE,
            Settings.VOICEMAIL_GREETING_TEXT, Settings.VOICEMAIL_TTS_RATE,
            Settings.VOICEMAIL_BEEP_ENABLED, Settings.VOICEMAIL_AUDIENCE,
            Settings.VOICEMAIL_RETENTION_DAYS,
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

        AlarmScheduler.rescheduleAll(context)
        WatchdogService.ensureRunning(context)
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

    private fun replyAsync(result: MethodChannel.Result, block: () -> JSONObject) {
        io.execute {
            try {
                val value = block().toString()
                main.post { result.success(value) }
            } catch (e: Exception) {
                AppLog.w(TAG, "async channel call failed", e)
                main.post { result.error(errorCode(e), e.message ?: e.javaClass.simpleName, null) }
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
