package arm.sri.cbe

import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.sqlite.SQLiteDatabase
import android.os.Build
import android.telephony.TelephonyManager

/**
 * Statically registered in the manifest so it keeps firing after the app is swiped away.
 *
 * Missed call = the phone reached RINGING and returned to IDLE without going OFFHOOK,
 * reconciled against Android's CallLog on a background worker via [goAsync].
 */
class PhoneStateReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return

        val state = intent.getStringExtra(TelephonyManager.EXTRA_STATE) ?: return

        // This receiver must stay exported (the system sends PHONE_STATE from another uid), so
        // any app can forge a RINGING broadcast to make us text an arbitrary number. A real
        // ring means the telephony stack agrees; drop the forgery otherwise.
        if (state == TelephonyManager.EXTRA_STATE_RINGING && !telephonyAgreesRinging(context)) {
            AppLog.w(TAG, "ignored RINGING broadcast: telephony is not ringing")
            return
        }
        @Suppress("DEPRECATION")
        val number = intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER)

        AppLog.d(TAG, "phone state=$state number=${AppLog.redactNumber(number)}", context)

        when (state) {
            TelephonyManager.EXTRA_STATE_RINGING -> {
                CallState.onRinging(context, number)
                val ring = CallState.currentRingSession(context)
                val pending = goAsync()
                worker.execute {
                    try {
                        val appContext = context.applicationContext
                        Db.get(appContext).logHealth("ringing")
                        val canEndCall = Build.VERSION.SDK_INT < Build.VERSION_CODES.P ||
                            DeviceSetup.isGranted(appContext, android.Manifest.permission.ANSWER_PHONE_CALLS)
                        if (ring != null &&
                            canEndCall &&
                            Settings.bool(appContext, Settings.AUTO_CUT_ON_SCHEDULE, true) &&
                            !Settings.isEffectivelyPaused(appContext) &&
                            RuleEngine.shouldAutoCutForCall(appContext, ring.number, ring.ringStartedAt)
                        ) {
                            WatchdogService.scheduleAutoCut(appContext, ring.sessionId, ring.ringStartedAt)
                        }
                    } finally {
                        pending.finish()
                    }
                }
            }

            TelephonyManager.EXTRA_STATE_OFFHOOK -> {
                CallState.rememberNumber(context, number)
                CallState.onOffHook(context)
            }

            TelephonyManager.EXTRA_STATE_IDLE -> {
                CallState.rememberNumber(context, number)
                val missed = CallState.onIdle(context) ?: return
                val pending = goAsync()
                worker.execute {
                    try {
                        processMissedCall(context.applicationContext, missed)
                    } finally {
                        pending.finish()
                    }
                }
            }
        }
    }

    internal fun processMissedCall(context: Context, missed: CallState.Missed) {
        val db = Db.get(context)

        if (Settings.isEffectivelyPaused(context, missed.endedAt)) {
            db.logHealth("missed_ignored", "auto-reply paused or off")
            return
        }

        // Anchor CallLog window strictly to this ring session so withheld calls cannot hijack an
        // earlier missed call from a different caller.
        val windowSince = (if (missed.ringStartedAt > 0L) missed.ringStartedAt else missed.endedAt) - 2_000L
        var callLogEntry = CallLogReader.latestMissedEntry(
            context,
            since = windowSince,
            expectedNumber = missed.number,
        )
        if (missed.number == null &&
            callLogEntry == null &&
            context.checkSelfPermission(android.Manifest.permission.READ_CALL_LOG) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            try {
                Thread.sleep(300L)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
            callLogEntry = CallLogReader.latestMissedEntry(context, since = windowSince)
        }

        if (callLogEntry?.presentationRestricted == true) {
            db.logHealth("missed_ignored", "caller presentation restricted")
            return
        }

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
        val rawOutcome = when (callLogEntry?.type) {
            android.provider.CallLog.Calls.REJECTED_TYPE -> Db.OUTCOME_REJECTED
            android.provider.CallLog.Calls.MISSED_TYPE -> Db.OUTCOME_MISSED
            else -> CallLogReader.classifyOutcome(context, e164, missed.ringStartedAt, missed.endedAt)
        }

        if (rawOutcome == "answered") {
            db.logHealth("missed_ignored", "call log indicates call was answered")
            return
        }
        if (rawOutcome == Db.OUTCOME_REJECTED &&
            !missed.autoCut &&
            !Settings.bool(context, Settings.REPLY_ON_REJECTED, false)
        ) {
            db.logHealth("missed_ignored", "intentionally rejected call")
            return
        }
        val outcome = if (missed.autoCut) "auto_cut" else rawOutcome

        val ringBucket = (if (missed.ringStartedAt > 0L) missed.ringStartedAt else missed.endedAt) / 2_000L
        val eventKey = "$e164:$ringBucket"
        val contactName = Contacts.displayName(context, e164)

        val defaultDelay = Settings.int(context, Settings.DEFAULT_DELAY_SECONDS, 0).coerceAtLeast(0)
        val expiryMinutes = Settings.int(context, Settings.REPLY_EXPIRY_MINUTES, 60)

        val values = ContentValues().apply {
            put("number", resolved)
            put("e164", e164)
            put("contact_name", contactName)
            put("occurred_at", missed.endedAt)
            put("state", Db.STATE_SCHEDULED)
            put("event_key", eventKey)
            put("call_outcome", outcome)
            if (subId != null) put("subscription_id", subId)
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

        val attempt = RuleEngine.attemptIndex(context, e164, missed.endedAt)
        val previewRule = RuleEngine.match(
            context = context,
            e164 = e164,
            attemptIndex = attempt,
            at = missed.endedAt,
            knownOverride = if (contactName != null) true else null,
        )
        val effectiveDelaySeconds = if (missed.autoCut) {
            (previewRule?.delaySeconds ?: 0).coerceAtLeast(0)
        } else {
            (previewRule?.delaySeconds ?: defaultDelay).coerceAtLeast(0)
        }
        val dispatchDueAt = missed.endedAt + effectiveDelaySeconds * 1000L
        val expiresAt: Long? = if (expiryMinutes > 0) {
            dispatchDueAt + expiryMinutes * 60_000L
        } else {
            null
        }

        db.writableDatabase.update(
            "missed_calls",
            ContentValues().apply {
                put("dispatch_due_at", dispatchDueAt)
                if (expiresAt != null) put("expires_at", expiresAt) else putNull("expires_at")
            },
            "id = ?",
            arrayOf(callId.toString()),
        )

        if (effectiveDelaySeconds <= 0) {
            WatchdogService.dispatch(context, callId)
            AppLog.i(TAG, "missed call #$callId recorded, dispatching immediately")
        } else {
            AlarmScheduler.scheduleDispatch(context, callId, effectiveDelaySeconds * 1000L)
            AppLog.i(TAG, "missed call #$callId recorded, dispatch in ${effectiveDelaySeconds}s")
        }
    }

    /** True when the framework reports an incoming call, or when it cannot be asked. */
    private fun telephonyAgreesRinging(context: Context): Boolean = try {
        val tm = context.getSystemService(TelephonyManager::class.java)
        tm == null || tm.callState != TelephonyManager.CALL_STATE_IDLE
    } catch (_: SecurityException) {
        true
    }

    companion object {
        private const val TAG = "PhoneStateReceiver"
        private val worker = AppExecutors.newSerialExecutor()
    }
}
