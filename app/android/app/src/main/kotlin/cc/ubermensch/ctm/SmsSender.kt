package cc.ubermensch.ctm

import android.app.PendingIntent
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.telephony.SmsManager
import android.telephony.SmsMessage
import android.telephony.SubscriptionManager

/**
 * Silent SMS transport via Android's [SmsManager] with multipart tracking, collision-free
 * PendingIntent identities, and SIM routing.
 */
object SmsSender {

    private const val TAG = "SmsSender"
    private const val NS_SENT = 0x3000_0000
    private const val NS_DELIVERED = 0x4000_0000

    class SmsFailure(message: String, val retriable: Boolean = false) : Exception(message)

    internal fun partRequestCode(outboxId: Long, part: Int, action: String): Int {
        val ns = if (action == SmsResultReceiver.ACTION_SENT) NS_SENT else NS_DELIVERED
        val safeRow = (outboxId and 0x000F_FFFFL).toInt()
        val safePart = part and 0xFF
        return ns or (safeRow shl 8) or safePart
    }

    fun canSend(context: Context): Boolean =
        context.checkSelfPermission(android.Manifest.permission.SEND_SMS) ==
            PackageManager.PERMISSION_GRANTED

    @Suppress("DEPRECATION")
    private fun managerFor(context: Context, incomingSubscriptionId: Int? = null): SmsManager {
        val configuredSubId = Settings.int(context, Settings.SIM_SUBSCRIPTION_ID, Settings.SIM_DEFAULT)
        val targetSubId = when {
            configuredSubId == Settings.SIM_MATCH_INCOMING && incomingSubscriptionId != null && incomingSubscriptionId >= 0 ->
                incomingSubscriptionId
            configuredSubId >= 0 -> configuredSubId
            else -> Settings.SIM_DEFAULT
        }

        if (targetSubId >= 0 && context.checkSelfPermission(android.Manifest.permission.READ_PHONE_STATE) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            val activeIds = subscriptions(context).map { it.first }
            if (activeIds.isNotEmpty() && targetSubId !in activeIds) {
                throw SmsFailure("Selected SIM card is no longer available")
            }
        }

        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val base = context.getSystemService(SmsManager::class.java)
                ?: throw SmsFailure("SMS service unavailable on this device")
            if (targetSubId >= 0) base.createForSubscriptionId(targetSubId) else base
        } else {
            if (targetSubId >= 0) SmsManager.getSmsManagerForSubscriptionId(targetSubId)
            else SmsManager.getDefault()
        }
    }

    /**
     * Persists multipart expectations in `outbox_parts` and hands the message to [SmsManager].
     * @return number of SMS parts submitted.
     */
    fun send(
        context: Context,
        outboxId: Long,
        toE164: String,
        body: String,
        incomingSubscriptionId: Int? = null,
    ): Int {
        if (!canSend(context)) throw SmsFailure("SMS permission not granted")

        val parsed = PhoneNumbers.classify("+$toE164", Settings.countryCode(context), context)
        if (!parsed.isReplyAllowed) {
            throw SmsFailure(parsed.blockReason ?: "Destination is not permitted for SMS")
        }

        val destination = "+$toE164"
        val sms = managerFor(context, incomingSubscriptionId)
        val parts = sms.divideMessage(body)
        if (parts.isEmpty()) throw SmsFailure("Message cannot be empty")

        val db = Db.get(context).writableDatabase
        val now = System.currentTimeMillis()
        db.beginTransaction()
        try {
            db.update(
                "outbox",
                ContentValues().apply {
                    put("status", Db.STATUS_SUBMITTED)
                    put("parts_total", parts.size)
                    put("parts_sent", 0)
                    put("parts_delivered", 0)
                    put("parts_failed", 0)
                },
                "id = ?",
                arrayOf(outboxId.toString()),
            )
            db.delete("outbox_parts", "outbox_id = ?", arrayOf(outboxId.toString()))
            for (i in parts.indices) {
                db.insert("outbox_parts", null, ContentValues().apply {
                    put("outbox_id", outboxId)
                    put("part_index", i)
                    put("status", Db.STATUS_PENDING)
                    put("updated_at", now)
                })
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }

        val sentIntents = ArrayList<PendingIntent>(parts.size)
        val deliveredIntents = ArrayList<PendingIntent>(parts.size)
        for (i in parts.indices) {
            sentIntents.add(resultIntent(context, outboxId, i, SmsResultReceiver.ACTION_SENT))
            deliveredIntents.add(resultIntent(context, outboxId, i, SmsResultReceiver.ACTION_DELIVERED))
        }

        try {
            if (parts.size == 1) {
                sms.sendTextMessage(destination, null, parts[0], sentIntents[0], deliveredIntents[0])
            } else {
                sms.sendMultipartTextMessage(destination, null, parts, sentIntents, deliveredIntents)
            }
            AppLog.i(TAG, "sms handed to radio: outbox=$outboxId parts=${parts.size}")
            return parts.size
        } catch (e: Exception) {
            val reason = e.message ?: "SmsManager rejected the message"
            db.beginTransaction()
            try {
                db.update(
                    "outbox",
                    ContentValues().apply {
                        put("status", Db.STATUS_FAILED)
                        put("error", reason)
                    },
                    "id = ?",
                    arrayOf(outboxId.toString()),
                )
                db.update(
                    "outbox_parts",
                    ContentValues().apply {
                        put("status", Db.STATUS_FAILED)
                        put("error", reason)
                        put("updated_at", System.currentTimeMillis())
                    },
                    "outbox_id = ?",
                    arrayOf(outboxId.toString()),
                )
                db.setTransactionSuccessful()
            } finally {
                db.endTransaction()
            }
            throw SmsFailure(reason)
        }
    }

    private fun resultIntent(context: Context, outboxId: Long, part: Int, action: String): PendingIntent {
        val intent = Intent(context, SmsResultReceiver::class.java).apply {
            this.action = action
            putExtra(SmsResultReceiver.EXTRA_OUTBOX_ID, outboxId)
            putExtra(SmsResultReceiver.EXTRA_PART, part)
            data = android.net.Uri.parse("replyx://sms/$action/$outboxId/$part")
        }
        return PendingIntent.getBroadcast(
            context,
            partRequestCode(outboxId, part, action),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /**
     * Accurate GSM-7 / extended GSM-7 / UCS-2 segmentation calculation.
     */
    fun describe(context: Context, body: String): Triple<Int, Int, Boolean> {
        if (body.isEmpty()) return Triple(0, 1, false)
        return try {
            @Suppress("DEPRECATION")
            val calc = SmsMessage.calculateLength(body, false)
            val parts = calc.getOrNull(0)?.coerceAtLeast(1) ?: 1
            val encoding = calc.getOrNull(3) ?: SmsMessage.ENCODING_7BIT
            val unicode = encoding == SmsMessage.ENCODING_16BIT
            Triple(body.length, parts, unicode)
        } catch (_: Throwable) {
            val unicode = body.any { it.code > 127 }
            val perPart = if (unicode) 70 else 160
            val parts = ((body.length - 1) / perPart) + 1
            Triple(body.length, parts.coerceAtLeast(1), unicode)
        }
    }

    /** Active SIMs, for the dual-SIM picker in Settings. */
    fun subscriptions(context: Context): List<Pair<Int, String>> {
        if (context.checkSelfPermission(android.Manifest.permission.READ_PHONE_STATE)
            != PackageManager.PERMISSION_GRANTED
        ) return emptyList()

        return try {
            val sm = context.getSystemService(SubscriptionManager::class.java) ?: return emptyList()
            @Suppress("DEPRECATION")
            sm.activeSubscriptionInfoList?.map { info ->
                val label = info.displayName?.toString()?.takeIf { it.isNotBlank() }
                    ?: info.carrierName?.toString()?.takeIf { it.isNotBlank() }
                    ?: "SIM ${info.simSlotIndex + 1}"
                info.subscriptionId to label
            } ?: emptyList()
        } catch (e: Exception) {
            AppLog.w(TAG, "subscription lookup failed", e)
            emptyList()
        }
    }
}
