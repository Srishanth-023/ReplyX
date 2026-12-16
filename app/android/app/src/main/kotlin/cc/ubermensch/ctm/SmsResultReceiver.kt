package cc.ubermensch.ctm

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.telephony.SmsManager
import android.telephony.SmsMessage
import java.util.concurrent.Executors

/**
 * Reconciles per-part SMS transmission and delivery reports into durable [outbox] states on a
 * background worker, distinguishing submitted, partially sent, sent, partially delivered,
 * delivered, and failed without blindly retrying partially transmitted multipart messages.
 */
class SmsResultReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val code = resultCode
        val pending = goAsync()
        worker.execute {
            try {
                processIntent(context.applicationContext, intent, code)
            } finally {
                pending.finish()
            }
        }
    }

    internal fun processIntent(context: Context, intent: Intent, sentResultCode: Int) {
        val outboxId = intent.getLongExtra(EXTRA_OUTBOX_ID, -1L)
        if (outboxId < 0) return
        val partIndex = intent.getIntExtra(EXTRA_PART, 0)
        val db = Db.get(context).writableDatabase
        val now = System.currentTimeMillis()

        var notifyFailureReason: String? = null
        var transientFailureCode: Int? = null
        var currentAttempts = 0
        var scheduleRetryDelayMs: Long? = null

        db.beginTransaction()
        try {
            val outboxMeta = db.rawQuery(
                "SELECT parts_total, attempt_count, status FROM outbox WHERE id = ?",
                arrayOf(outboxId.toString()),
            ).use { c ->
                if (!c.moveToFirst()) null
                else Triple(c.getInt(0).coerceAtLeast(1), c.getInt(1), c.getString(2))
            } ?: return

            val (partsTotal, attemptCount, currentStatus) = outboxMeta
            currentAttempts = attemptCount
            if (currentStatus == Db.STATUS_CANCELLED) {
                db.setTransactionSuccessful()
                return
            }

            when (intent.action) {
                ACTION_SENT -> {
                    if (sentResultCode == Activity.RESULT_OK) {
                        upsertPart(db, outboxId, partIndex, Db.STATUS_SENT, null, now, onlyIfNot = Db.STATUS_DELIVERED)
                    } else {
                        val reason = describeFailure(sentResultCode)
                        upsertPart(db, outboxId, partIndex, Db.STATUS_FAILED, reason, now, onlyIfNot = null)
                        notifyFailureReason = reason
                        if (isSafeTransientFailure(sentResultCode)) {
                            transientFailureCode = sentResultCode
                        }
                    }
                }

                ACTION_DELIVERED -> {
                    val deliveryError = inspectDeliveryPduFailure(intent)
                    if (deliveryError != null) {
                        upsertPart(db, outboxId, partIndex, Db.STATUS_FAILED, deliveryError, now, onlyIfNot = null)
                        notifyFailureReason = deliveryError
                    } else {
                        upsertPart(db, outboxId, partIndex, Db.STATUS_DELIVERED, null, now, onlyIfNot = Db.STATUS_FAILED)
                    }
                }
            }

            // Re-aggregate part statuses atomically.
            var sentCount = 0
            var deliveredCount = 0
            var failedCount = 0
            var firstError: String? = null
            db.rawQuery(
                "SELECT status, error FROM outbox_parts WHERE outbox_id = ?",
                arrayOf(outboxId.toString()),
            ).use { pc ->
                while (pc.moveToNext()) {
                    when (pc.getString(0)) {
                        Db.STATUS_DELIVERED -> {
                            deliveredCount++
                            sentCount++
                        }
                        Db.STATUS_SENT -> sentCount++
                        Db.STATUS_FAILED -> {
                            failedCount++
                            if (firstError == null) firstError = pc.getString(1)
                        }
                    }
                }
            }

            val nextStatus = when {
                failedCount > 0 -> Db.STATUS_FAILED
                deliveredCount >= partsTotal -> Db.STATUS_DELIVERED
                deliveredCount > 0 -> Db.STATUS_PARTIALLY_DELIVERED
                sentCount >= partsTotal -> Db.STATUS_SENT
                sentCount > 0 -> Db.STATUS_PARTIALLY_SENT
                else -> Db.STATUS_SUBMITTED
            }

            // CRITICAL: Only auto-retry if ZERO parts succeeded; never re-transmit already-sent
            // multipart prefixes automatically.
            if (nextStatus == Db.STATUS_FAILED &&
                transientFailureCode != null &&
                sentCount == 0 &&
                deliveredCount == 0 &&
                Settings.bool(context, Settings.AUTO_RETRY_SMS, true) &&
                currentAttempts < MAX_AUTO_RETRIES
            ) {
                scheduleRetryDelayMs = (currentAttempts.coerceAtLeast(1)) * 60_000L
            }

            val update = ContentValues().apply {
                put("status", nextStatus)
                put("parts_sent", sentCount)
                put("parts_delivered", deliveredCount)
                put("parts_failed", failedCount)
                if (nextStatus == Db.STATUS_SENT || nextStatus == Db.STATUS_PARTIALLY_SENT ||
                    nextStatus == Db.STATUS_DELIVERED || nextStatus == Db.STATUS_PARTIALLY_DELIVERED
                ) {
                    put("sent_at", now)
                    putNull("error")
                }
                if (nextStatus == Db.STATUS_DELIVERED) {
                    put("delivered_at", now)
                }
                if (nextStatus == Db.STATUS_FAILED) {
                    put("error", firstError ?: notifyFailureReason ?: "SMS delivery failed")
                    if (scheduleRetryDelayMs != null) {
                        put("next_retry_at", now + scheduleRetryDelayMs)
                    } else {
                        putNull("next_retry_at")
                    }
                }
            }
            db.update("outbox", update, "id = ?", arrayOf(outboxId.toString()))
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }

        if (scheduleRetryDelayMs != null) {
            AlarmScheduler.scheduleOutboxRetry(context, outboxId, scheduleRetryDelayMs)
        } else if (notifyFailureReason != null) {
            AppLog.w(TAG, "sms failed for outbox=$outboxId: $notifyFailureReason")
            Notifications.replyFailed(context, outboxId, notifyFailureReason)
        }
    }

    private fun inspectDeliveryPduFailure(intent: Intent): String? {
        val pdu = intent.getByteArrayExtra("pdu") ?: return null
        val format = intent.getStringExtra("format")
        return try {
            @Suppress("DEPRECATION")
            val msg = if (format != null) SmsMessage.createFromPdu(pdu, format) else SmsMessage.createFromPdu(pdu)
            val status = msg?.status ?: 0
            if (status >= 64) "carrier delivery error (status $status)" else null
        } catch (_: Throwable) {
            null
        }
    }

    private fun upsertPart(
        db: android.database.sqlite.SQLiteDatabase,
        outboxId: Long,
        partIndex: Int,
        status: String,
        error: String?,
        now: Long,
        onlyIfNot: String?,
    ) {
        val current = db.rawQuery(
            "SELECT status FROM outbox_parts WHERE outbox_id = ? AND part_index = ?",
            arrayOf(outboxId.toString(), partIndex.toString()),
        ).use { c -> if (c.moveToFirst()) c.getString(0) else null }

        if (onlyIfNot != null && current == onlyIfNot) return

        db.insertWithOnConflict(
            "outbox_parts",
            null,
            ContentValues().apply {
                put("outbox_id", outboxId)
                put("part_index", partIndex)
                put("status", status)
                put("error", error)
                put("updated_at", now)
            },
            android.database.sqlite.SQLiteDatabase.CONFLICT_REPLACE,
        )
    }

    private fun isSafeTransientFailure(code: Int): Boolean =
        code == SmsManager.RESULT_ERROR_NO_SERVICE ||
            code == SmsManager.RESULT_ERROR_RADIO_OFF

    private fun describeFailure(code: Int): String = when (code) {
        SmsManager.RESULT_ERROR_GENERIC_FAILURE -> "generic radio failure"
        SmsManager.RESULT_ERROR_NO_SERVICE -> "no network service"
        SmsManager.RESULT_ERROR_NULL_PDU -> "null PDU"
        SmsManager.RESULT_ERROR_RADIO_OFF -> "radio is off (flight mode?)"
        else -> "SMS failed with code $code"
    }

    companion object {
        private const val TAG = "SmsResultReceiver"
        private const val MAX_AUTO_RETRIES = 2
        private val worker = Executors.newSingleThreadExecutor()
        const val ACTION_SENT = "cc.ubermensch.ctm.SMS_SENT"
        const val ACTION_DELIVERED = "cc.ubermensch.ctm.SMS_DELIVERED"
        const val EXTRA_OUTBOX_ID = "outbox_id"
        const val EXTRA_PART = "part"
    }
}
