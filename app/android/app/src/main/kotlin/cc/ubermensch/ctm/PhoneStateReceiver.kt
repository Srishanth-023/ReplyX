package cc.ubermensch.ctm

import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.sqlite.SQLiteDatabase
import android.telephony.TelephonyManager

/**
 * Statically registered in the manifest so it keeps firing after the app is swiped away.
 *
 * Missed call = the phone reached RINGING and returned to IDLE without going OFFHOOK,
 * reconciled against Android's CallLog to distinguish missed vs rejected vs answered calls.
 */
class PhoneStateReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return

        val state = intent.getStringExtra(TelephonyManager.EXTRA_STATE) ?: return
        @Suppress("DEPRECATION")
        val number = intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER)

        AppLog.d(TAG, "phone state=$state number=${AppLog.redactNumber(number)}", context)

        when (state) {
            TelephonyManager.EXTRA_STATE_RINGING -> {
                CallState.onRinging(context, number)
                Db.get(context).logHealth("ringing")
                WatchdogService.ensureRunning(context)
            }

            TelephonyManager.EXTRA_STATE_OFFHOOK -> {
                CallState.rememberNumber(context, number)
                CallState.onOffHook(context)
            }

            TelephonyManager.EXTRA_STATE_IDLE -> {
                CallState.rememberNumber(context, number)
                val missed = CallState.onIdle(context) ?: return
                handleMissedCall(context, missed)
            }
        }
    }

    private fun handleMissedCall(context: Context, missed: CallState.Missed) {
        val db = Db.get(context)

        if (Settings.isEffectivelyPaused(context, missed.endedAt)) {
            db.logHealth("missed_ignored", "auto-reply paused or off")
            return
        }

        // Resolve number and SIM subscription from broadcast or recent CallLog.
        val callLogEntry = CallLogReader.latestMissedEntry(context, since = missed.endedAt - 60_000L)
        val resolved = missed.number ?: callLogEntry?.number
        val subId = callLogEntry?.subscriptionId
        val countryCode = Settings.countryCode(context, subId ?: -1)

        val parsed = PhoneNumbers.classify(resolved, countryCode, context)
        if (!parsed.isReplyAllowed || parsed.e164 == null) {
            db.logHealth("missed_ignored", parsed.blockReason ?: "unusable caller id")
            return
        }
        val e164 = parsed.e164

        if (PhoneNumbers.isOwnDeviceNumber(context, e164)) {
            db.logHealth("missed_ignored", "caller matches own SIM number")
            return
        }

        // Classify initial outcome from CallLog when already written.
        val outcome = when (callLogEntry?.type) {
            android.provider.CallLog.Calls.REJECTED_TYPE -> Db.OUTCOME_REJECTED
            android.provider.CallLog.Calls.MISSED_TYPE -> Db.OUTCOME_MISSED
            else -> CallLogReader.classifyOutcome(context, e164, missed.ringStartedAt, missed.endedAt)
        }

        if (outcome == "answered") {
            db.logHealth("missed_ignored", "call log indicates call was answered")
            return
        }
        if (outcome == Db.OUTCOME_REJECTED && !Settings.bool(context, Settings.REPLY_ON_REJECTED, false)) {
            db.logHealth("missed_ignored", "intentionally rejected call")
            return
        }

        val ringBucket = (if (missed.ringStartedAt > 0L) missed.ringStartedAt else missed.endedAt) / 2_000L
        val eventKey = "$e164:$ringBucket"
        val contactName = Contacts.displayName(context, e164)

        val defaultDelay = Settings.int(context, Settings.DEFAULT_DELAY_SECONDS, 0).coerceAtLeast(0)
        val expiryMinutes = Settings.int(context, Settings.REPLY_EXPIRY_MINUTES, 60)
        val expiresAt: Long? = if (expiryMinutes > 0) {
            missed.endedAt + defaultDelay * 1000L + expiryMinutes * 60_000L
        } else {
            null
        }

        val values = ContentValues().apply {
            put("number", resolved)
            put("e164", e164)
            put("contact_name", contactName)
            put("occurred_at", missed.endedAt)
            put("state", Db.STATE_SCHEDULED)
            put("event_key", eventKey)
            put("call_outcome", outcome)
            if (subId != null) put("subscription_id", subId)
            if (expiresAt != null) put("expires_at", expiresAt)
        }

        val callId = db.writableDatabase.insertWithOnConflict(
            "missed_calls",
            null,
            values,
            SQLiteDatabase.CONFLICT_IGNORE,
        )
        if (callId <= 0L) {
            AppLog.i(TAG, "duplicate missed call suppressed for eventKey=$eventKey")
            return
        }

        db.logHealth("missed_recorded", AppLog.redactNumber(e164))

        // Check if a matching rule overrides the global delay.
        val attempt = RuleEngine.attemptIndex(context, e164, missed.endedAt)
        val previewRule = RuleEngine.match(context, e164, attempt, missed.endedAt)
        val effectiveDelaySeconds = (previewRule?.delaySeconds ?: defaultDelay).coerceAtLeast(0)

        if (effectiveDelaySeconds != defaultDelay && expiresAt != null) {
            val adjustedExpiry = missed.endedAt + effectiveDelaySeconds * 1000L + expiryMinutes * 60_000L
            db.writableDatabase.update(
                "missed_calls",
                ContentValues().apply { put("expires_at", adjustedExpiry) },
                "id = ?",
                arrayOf(callId.toString()),
            )
        }

        if (effectiveDelaySeconds <= 0) {
            WatchdogService.dispatch(context, callId)
            AppLog.i(TAG, "missed call #$callId recorded, dispatching immediately")
        } else {
            AlarmScheduler.scheduleDispatch(context, callId, effectiveDelaySeconds * 1000L)
            AppLog.i(TAG, "missed call #$callId recorded, dispatch in ${effectiveDelaySeconds}s")
        }
    }

    companion object {
        private const val TAG = "PhoneStateReceiver"
    }
}
