package arm.sri.cbe

import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.provider.Settings as AndroidSettings
import java.util.Calendar
import java.util.UUID

/**
 * Orchestrates missed-call validation, transactional job claiming, cancellation checks,
 * rule matching, durable outbox persistence, and independent transport transmission.
 */
object Dispatcher {

    private const val TAG = "Dispatcher"
    private const val GAP_BETWEEN_MESSAGES_MS = 3_000L
    private const val CALL_LOG_SETTLE_MS = 350L

    internal class DefinitiveUnavailableException(message: String) : IllegalStateException(message)

    private val DEFINITIVE_BRIDGE_CODES = setOf(
        "no_token",
        "not_linked",
        "not_connected",
        "not_on_whatsapp",
        "invalid_token",
    )

    private val DEFINITIVE_LOCAL_CODES = setOf(
        "not_linked",
        "not_on_whatsapp",
        "invalid_phone",
    )

    fun dispatch(context: Context, callId: Long) {
        val db = Db.get(context)

        // Transactional job claim: only one worker/alarm can transition scheduled -> dispatching.
        val claimed = db.writableDatabase.update(
            "missed_calls",
            ContentValues().apply { put("state", Db.STATE_DISPATCHING) },
            "id = ? AND state = ?",
            arrayOf(callId.toString(), Db.STATE_SCHEDULED),
        )
        if (claimed == 0) {
            AppLog.i(TAG, "call $callId already claimed or settled, skipping")
            return
        }

        val call = loadCall(context, callId) ?: run {
            AppLog.w(TAG, "dispatch for unknown call $callId")
            return
        }

        val now = System.currentTimeMillis()
        if (call.expiresAt != null && now > call.expiresAt) {
            return cancel(context, callId, "expired before dispatch")
        }

        val e164 = call.e164 ?: return cancel(context, callId, "caller id was withheld")

        if (Settings.isEffectivelyPaused(context, now)) {
            return cancel(context, callId, "auto-reply is paused or switched off")
        }

        // Reconcile CallLog if initial outcome at IDLE was still pending OS write.
        if (call.callOutcome == null || call.callOutcome == Db.OUTCOME_UNKNOWN) {
            var refined = CallLogReader.classifyOutcome(
                context, e164, call.occurredAt - 10_000L, call.occurredAt,
            )
            if (refined == Db.OUTCOME_UNKNOWN &&
                context.checkSelfPermission(android.Manifest.permission.READ_CALL_LOG) ==
                PackageManager.PERMISSION_GRANTED
            ) {
                val remainingMs = CALL_LOG_SETTLE_MS - (now - call.occurredAt)
                if (remainingMs > 15L) {
                    try {
                        Thread.sleep(remainingMs)
                    } catch (_: InterruptedException) {
                        Thread.currentThread().interrupt()
                    }
                    refined = CallLogReader.classifyOutcome(
                        context, e164, call.occurredAt - 10_000L, call.occurredAt,
                    )
                }
            }
            if (refined != Db.OUTCOME_UNKNOWN) {
                db.writableDatabase.update(
                    "missed_calls",
                    ContentValues().apply { put("call_outcome", refined) },
                    "id = ?",
                    arrayOf(callId.toString()),
                )
            }
            if (refined == "answered") {
                return cancel(context, callId, "call was answered")
            }
            if (refined == Db.OUTCOME_REJECTED &&
                !Settings.bool(context, Settings.REPLY_ON_REJECTED, false)
            ) {
                return cancel(context, callId, "call was intentionally rejected")
            }
        }

        RuleEngine.listVeto(context, e164)?.let { return cancel(context, callId, it) }

        CallLogReader.handledSince(context, e164, call.occurredAt)?.let {
            return cancel(context, callId, it)
        }

        RuleEngine.dedupeVeto(context, e164, now)?.let { return cancel(context, callId, it) }

        val minuteOfDay = Calendar.getInstance().apply { timeInMillis = now }.let {
            it.get(Calendar.HOUR_OF_DAY) * 60 + it.get(Calendar.MINUTE)
        }
        val inQuiet = Settings.inQuietHours(context, minuteOfDay)

        val attempt = RuleEngine.attemptIndex(context, e164, call.occurredAt)
        val rule = RuleEngine.match(
            context = context,
            e164 = e164,
            attemptIndex = attempt,
            at = now,
            knownOverride = if (call.contactName != null) true else null,
            inQuietHoursNow = inQuiet,
        ) ?: return if (inQuiet) {
            cancel(context, callId, "quiet hours")
        } else {
            skip(context, callId, attempt, "no rule matches call #$attempt")
        }

        if (rule.messages.isEmpty()) {
            return skip(context, callId, attempt, "rule '${rule.name}' has no messages")
        }

        if (rule.channel != Db.CHANNEL_WHATSAPP) {
            SafetyLimits.check(context, e164, now)?.let { limitReason ->
                return cancel(context, callId, limitReason)
            }
        }

        val whatsappEnabled = Settings.bool(context, Settings.WHATSAPP_ENABLED, true)
        val channels = when (rule.channel) {
            Db.CHANNEL_BOTH -> if (whatsappEnabled) listOf(Db.CHANNEL_SMS, Db.CHANNEL_WHATSAPP) else listOf(Db.CHANNEL_SMS)
            else -> listOf(rule.channel)
        }

        val explanation = "Matched '${rule.name}' on attempt #$attempt via ${channels.joinToString("+")}"
        db.writableDatabase.update(
            "missed_calls",
            ContentValues().apply {
                put("attempt_index", attempt)
                put("rule_id", rule.id)
                put("rule_name", rule.name)
                put("state", Db.STATE_DISPATCHED)
                put("dispatched_at", now)
                put("explanation", explanation)
            },
            "id = ?",
            arrayOf(callId.toString()),
        )

        AppLog.i(TAG, "dispatching call $callId attempt=$attempt rule='${rule.name}' channels=$channels")

        val tplData = TemplateEngine.fromSettings(context, call.contactName, now, attempt)
        var isFirst = true
        for ((index, rawBody) in rule.messages.withIndex()) {
            val renderedBody = TemplateEngine.render(rawBody, tplData)
            for (channel in channels) {
                if (!isFirst) {
                    try {
                        Thread.sleep(GAP_BETWEEN_MESSAGES_MS)
                    } catch (_: InterruptedException) {
                        Thread.currentThread().interrupt()
                        return
                    }
                    // Revalidate before subsequent bursts in case user paused or called back.
                    val pauseAbort = Settings.isEffectivelyPaused(context)
                    val callbackAbort = if (!pauseAbort) {
                        CallLogReader.handledSince(context, e164, call.occurredAt)
                    } else null
                    if (pauseAbort || callbackAbort != null) {
                        val reason = if (pauseAbort) "paused mid-burst" else callbackAbort!!
                        db.writableDatabase.update(
                            "missed_calls",
                            ContentValues().apply {
                                put("explanation", "$explanation · remaining messages stopped ($reason)")
                            },
                            "id = ?",
                            arrayOf(callId.toString()),
                        )
                        AppLog.i(TAG, "burst aborted on call $callId: $reason")
                        return
                    }
                }
                isFirst = false
                sendOne(
                    context = context,
                    callId = callId,
                    rule = rule,
                    messageIndex = index,
                    channel = channel,
                    toE164 = e164,
                    body = renderedBody,
                    contactName = call.contactName,
                    incomingSubscriptionId = call.subscriptionId,
                    allowSmsFallback = rule.channel == Db.CHANNEL_WHATSAPP &&
                        Settings.bool(context, Settings.WHATSAPP_FALLBACK_TO_SMS, false),
                    explanationPrefix = explanation,
                )
            }
        }
    }

    private fun sendOne(
        context: Context,
        callId: Long,
        rule: MatchedRule,
        messageIndex: Int,
        channel: String,
        toE164: String,
        body: String,
        contactName: String?,
        incomingSubscriptionId: Int?,
        allowSmsFallback: Boolean = false,
        explanationPrefix: String? = null,
    ) {
        val db = Db.get(context)
        val outboxId = db.writableDatabase.insert("outbox", null, ContentValues().apply {
            put("missed_call_id", callId)
            put("rule_id", rule.id)
            put("message_index", messageIndex)
            put("channel", channel)
            put("to_e164", toE164)
            put("body", body)
            put("status", Db.STATUS_DISPATCHING)
            put("scheduled_at", System.currentTimeMillis())
            put("dispatch_uid", UUID.randomUUID().toString())
            put("attempt_count", 1)
        })

        try {
            when (channel) {
                Db.CHANNEL_SMS -> {
                    SmsSender.send(context, outboxId, toE164, body, incomingSubscriptionId)
                }

                Db.CHANNEL_WHATSAPP -> {
                    sendWhatsAppChannel(context, toE164, body)
                    markSent(context, outboxId)
                }
            }
        } catch (e: Exception) {
            val reason = e.message ?: e.javaClass.simpleName
            db.writableDatabase.update(
                "outbox",
                ContentValues().apply {
                    put("status", Db.STATUS_FAILED)
                    put("error", reason)
                },
                "id = ?",
                arrayOf(outboxId.toString()),
            )
            AppLog.w(TAG, "send failed on $channel for outbox=$outboxId: $reason")

            // Optional user-configured SMS fallback ONLY when WhatsApp definitively did not send.
            if (channel == Db.CHANNEL_WHATSAPP &&
                allowSmsFallback &&
                isDefinitivePreSendFailure(e) &&
                trySmsFallback(
                    context = context,
                    callId = callId,
                    rule = rule,
                    messageIndex = messageIndex,
                    toE164 = toE164,
                    body = body,
                    contactName = contactName,
                    incomingSubscriptionId = incomingSubscriptionId,
                    whatsappReason = reason,
                    explanationPrefix = explanationPrefix,
                )
            ) {
                return
            }

            Notifications.replyFailed(
                context,
                outboxId,
                buildString {
                    append("Couldn't reply to ")
                    append(contactName ?: PhoneNumbers.pretty(toE164))
                    append(" — ")
                    append(reason)
                },
            )
        }
    }

    internal fun isDefinitivePreSendFailure(error: Throwable): Boolean = when (error) {
        is DefinitiveUnavailableException -> true
        is WhatsAppAutomationService.UnavailableException -> error.definitivePreSend
        is BridgeClient.BridgeError -> error.code in DEFINITIVE_BRIDGE_CODES
        is LocalWhatsAppClient.LocalWhatsAppError -> error.code in DEFINITIVE_LOCAL_CODES
        else -> false
    }

    private fun trySmsFallback(
        context: Context,
        callId: Long,
        rule: MatchedRule,
        messageIndex: Int,
        toE164: String,
        body: String,
        contactName: String?,
        incomingSubscriptionId: Int?,
        whatsappReason: String,
        explanationPrefix: String?,
    ): Boolean {
        val now = System.currentTimeMillis()
        if (Settings.isEffectivelyPaused(context, now)) return false
        val call = loadCall(context, callId)
        if (call?.expiresAt != null && now > call.expiresAt) return false
        if (CallLogReader.handledSince(context, toE164, call?.occurredAt ?: now) != null) return false
        if (SafetyLimits.check(context, toE164, now) != null) return false
        if (!SmsSender.canSend(context)) return false

        val db = Db.get(context).writableDatabase
        val fallbackOutboxId = db.insert("outbox", null, ContentValues().apply {
            put("missed_call_id", callId)
            put("rule_id", rule.id)
            put("message_index", messageIndex)
            put("channel", Db.CHANNEL_SMS)
            put("to_e164", toE164)
            put("body", body)
            put("status", Db.STATUS_DISPATCHING)
            put("scheduled_at", now)
            put("dispatch_uid", UUID.randomUUID().toString())
            put("attempt_count", 1)
        })

        return try {
            SmsSender.send(context, fallbackOutboxId, toE164, body, incomingSubscriptionId)
            val note = "${explanationPrefix ?: "WhatsApp fallback"} · SMS fallback sent ($whatsappReason)"
            db.update(
                "missed_calls",
                ContentValues().apply { put("explanation", note) },
                "id = ?",
                arrayOf(callId.toString()),
            )
            AppLog.i(TAG, "call $callId fell back to SMS cleanly after definitive WhatsApp error: $whatsappReason")
            true
        } catch (smsErr: Exception) {
            val errMsg = smsErr.message ?: smsErr.javaClass.simpleName
            db.update(
                "outbox",
                ContentValues().apply {
                    put("status", Db.STATUS_FAILED)
                    put("error", errMsg)
                },
                "id = ?",
                arrayOf(fallbackOutboxId.toString()),
            )
            Notifications.replyFailed(
                context,
                fallbackOutboxId,
                "Couldn't reply to ${contactName ?: PhoneNumbers.pretty(toE164)} via SMS fallback — $errMsg",
            )
            true
        }
    }

    /** Routes WhatsApp through on-device Linked Devices, remote bridge, or on-screen Accessibility without cross-fallback. */
    internal fun sendWhatsAppChannel(context: Context, toE164: String, body: String) {
        if (!Settings.bool(context, Settings.WHATSAPP_ENABLED, true)) {
            throw DefinitiveUnavailableException(
                "WhatsApp replies are turned off in Communication settings"
            )
        }
        when (Settings.str(context, Settings.WHATSAPP_MODE, Settings.WA_MODE_LOCAL)) {
            Settings.WA_MODE_LOCAL -> {
                if (!LocalWhatsAppClient.isLinked(context)) {
                    throw DefinitiveUnavailableException(
                        "WhatsApp is not linked — open ReplyX › WhatsApp delivery to pair this phone"
                    )
                }
                LocalWhatsAppClient.sendWhatsApp(context, toE164, body)
            }
            Settings.WA_MODE_BRIDGE -> {
                if (!BridgeClient.isLinked(context)) {
                    throw DefinitiveUnavailableException(
                        "WhatsApp bridge is not linked — open ReplyX › WhatsApp delivery to pair"
                    )
                }
                BridgeClient.sendWhatsApp(context, toE164, body)
            }
            else -> WhatsAppAutomationService.send(context, toE164, body)
        }
    }

    private fun markSent(context: Context, outboxId: Long) {
        Db.get(context).writableDatabase.update(
            "outbox",
            ContentValues().apply {
                put("status", Db.STATUS_SENT)
                put("sent_at", System.currentTimeMillis())
                putNull("error")
            },
            "id = ?",
            arrayOf(outboxId.toString()),
        )
    }

    /** Re-sends a single failed/pending outbox row with atomic claim to prevent concurrent double-send. */
    fun retry(context: Context, outboxId: Long) {
        val db = Db.get(context)
        val claimed = db.writableDatabase.update(
            "outbox",
            ContentValues().apply {
                put("status", Db.STATUS_DISPATCHING)
                putNull("error")
                putNull("next_retry_at")
            },
            "id = ? AND status IN (?, ?)",
            arrayOf(outboxId.toString(), Db.STATUS_FAILED, Db.STATUS_PENDING),
        )
        if (claimed == 0) {
            throw IllegalStateException("Message is already dispatching or cannot be retried")
        }

        val row = db.readableDatabase.rawQuery(
            "SELECT channel, to_e164, body, attempt_count, missed_call_id FROM outbox WHERE id = ?",
            arrayOf(outboxId.toString()),
        ).use { c ->
            if (!c.moveToFirst()) return
            RetryRow(
                channel = c.getString(0),
                toE164 = c.getString(1),
                body = c.getString(2),
                attemptCount = c.getInt(3),
                missedCallId = if (c.isNull(4)) null else c.getLong(4),
            )
        }

        val incomingSubId = row.missedCallId?.let { loadCall(context, it)?.subscriptionId }

        db.writableDatabase.update(
            "outbox",
            ContentValues().apply { put("attempt_count", row.attemptCount + 1) },
            "id = ?",
            arrayOf(outboxId.toString()),
        )

        try {
            when (row.channel) {
                Db.CHANNEL_SMS -> {
                    SafetyLimits.check(context, row.toE164)?.let { throw SmsSender.SmsFailure(it) }
                    SmsSender.send(context, outboxId, row.toE164, row.body, incomingSubId)
                }
                else -> {
                    sendWhatsAppChannel(context, row.toE164, row.body)
                    markSent(context, outboxId)
                }
            }
        } catch (e: Exception) {
            db.writableDatabase.update(
                "outbox",
                ContentValues().apply {
                    put("status", Db.STATUS_FAILED)
                    put("error", e.message ?: "retry failed")
                },
                "id = ?",
                arrayOf(outboxId.toString()),
            )
            throw e
        }
    }

    /**
     * Bounded automatic retry invoked by AlarmScheduler for safe transient SMS radio failures
     * (NO_SERVICE / RADIO_OFF). Never retries if paused, called back, or WhatsApp.
     */
    fun retryIfSafe(context: Context, outboxId: Long) {
        if (!Settings.bool(context, Settings.AUTO_RETRY_SMS, true)) return
        if (Settings.isEffectivelyPaused(context)) return
        val airplaneOn = AndroidSettings.Global.getInt(
            context.contentResolver,
            AndroidSettings.Global.AIRPLANE_MODE_ON,
            0,
        ) != 0
        if (airplaneOn) return

        val db = Db.get(context).readableDatabase
        val info = db.rawQuery(
            "SELECT status, channel, to_e164, scheduled_at FROM outbox WHERE id = ?",
            arrayOf(outboxId.toString()),
        ).use { c ->
            if (!c.moveToFirst()) null
            else listOf(c.getString(0), c.getString(1), c.getString(2), c.getLong(3).toString())
        } ?: return

        if (info[0] != Db.STATUS_FAILED || info[1] != Db.CHANNEL_SMS) return
        val toE164 = info[2]
        val scheduledAt = info[3].toLongOrNull() ?: 0L
        if (CallLogReader.handledSince(context, toE164, scheduledAt) != null) return

        try {
            retry(context, outboxId)
        } catch (e: Exception) {
            AppLog.w(TAG, "bounded auto-retry failed for outbox=$outboxId", e)
        }
    }

    // ---- outcomes that are not sends -------------------------------------------------

    private fun cancel(context: Context, callId: Long, reason: String) {
        AppLog.i(TAG, "call $callId cancelled: $reason")
        Db.get(context).writableDatabase.update(
            "missed_calls",
            ContentValues().apply {
                put("state", Db.STATE_CANCELLED)
                put("cancel_reason", reason)
                put("explanation", "Cancelled: $reason")
            },
            "id = ?",
            arrayOf(callId.toString()),
        )
    }

    private fun skip(context: Context, callId: Long, attempt: Int, reason: String) {
        AppLog.i(TAG, "call $callId skipped: $reason")
        Db.get(context).writableDatabase.update(
            "missed_calls",
            ContentValues().apply {
                put("state", Db.STATE_SKIPPED)
                put("attempt_index", attempt)
                put("cancel_reason", reason)
                put("explanation", "Skipped on attempt #$attempt: $reason")
            },
            "id = ?",
            arrayOf(callId.toString()),
        )
    }

    private data class RetryRow(
        val channel: String,
        val toE164: String,
        val body: String,
        val attemptCount: Int,
        val missedCallId: Long?,
    )

    private data class Call(
        val id: Long,
        val e164: String?,
        val contactName: String?,
        val occurredAt: Long,
        val state: String,
        val callOutcome: String?,
        val subscriptionId: Int?,
        val expiresAt: Long?,
    )

    private fun loadCall(context: Context, callId: Long): Call? =
        Db.get(context).readableDatabase.rawQuery(
            "SELECT * FROM missed_calls WHERE id = ?",
            arrayOf(callId.toString()),
        ).use { c ->
            if (!c.moveToFirst()) null
            else Call(
                id = c.long("id"),
                e164 = c.strOrNull("e164"),
                contactName = c.strOrNull("contact_name"),
                occurredAt = c.long("occurred_at"),
                state = c.str("state"),
                callOutcome = c.strOrNull("call_outcome"),
                subscriptionId = c.intOrNull("subscription_id"),
                expiresAt = c.longOrNull("expires_at"),
            )
        }
}
