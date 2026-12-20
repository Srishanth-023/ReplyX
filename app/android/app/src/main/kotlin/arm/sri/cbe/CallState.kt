package arm.sri.cbe

import android.content.Context
import android.telephony.TelephonyManager
import java.util.UUID

/**
 * Persistent call state across PHONE_STATE broadcasts and process kills.
 *
 * Uses synchronous commit() inside receivers so state transitions survive immediate
 * process reclamation between RINGING, OFFHOOK, and IDLE broadcasts.
 */
object CallState {
    private const val PREFS = "call_state"
    private const val KEY_LAST_STATE = "last_state"
    private const val KEY_NUMBER = "number"
    private const val KEY_RING_STARTED = "ring_started"
    private const val KEY_ANSWERED = "answered"
    private const val KEY_SESSION_ID = "session_id"
    private const val KEY_WAITING_NUMBER = "waiting_number"
    private const val KEY_WAITING_RING_STARTED = "waiting_ring_started"
    private const val KEY_LAST_HANDLED_AT = "last_handled_at"
    private const val KEY_LAST_HANDLED_NUMBER = "last_handled_number"
    private const val KEY_LAST_HANDLED_RING = "last_handled_ring"
    private const val KEY_AUTO_CUT_SESSION = "auto_cut_session"
    private const val KEY_AUTO_CUT_RING = "auto_cut_ring"
    private const val KEY_VOICEMAIL_SESSION = "voicemail_session"
    private const val KEY_VOICEMAIL_RING = "voicemail_ring"

    const val IDLE = "IDLE"
    const val RINGING = "RINGING"
    const val OFFHOOK = "OFFHOOK"

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun lastState(context: Context): String = prefs(context).getString(KEY_LAST_STATE, IDLE) ?: IDLE

    fun onRinging(context: Context, number: String?, now: Long = System.currentTimeMillis()) {
        val p = prefs(context)
        val previous = p.getString(KEY_LAST_STATE, IDLE) ?: IDLE
        if (previous == OFFHOOK || p.getBoolean(KEY_ANSWERED, false)) {
            // A second call arrived while already on a call (call waiting): preserve active OFFHOOK
            // and track the waiting caller separately so we don't misclassify the active call.
            p.edit()
                .putString(KEY_WAITING_NUMBER, number?.takeIf { it.isNotBlank() })
                .putLong(KEY_WAITING_RING_STARTED, now)
                .commit()
            return
        }

        val existingSession = p.getString(KEY_SESSION_ID, null)
        val existingRingStarted = p.getLong(KEY_RING_STARTED, 0L)
        val isContinuation = previous == RINGING && existingRingStarted > 0L && (now - existingRingStarted) < 120_000L

        val editor = p.edit()
            .putString(KEY_LAST_STATE, RINGING)
            .putBoolean(KEY_ANSWERED, false)

        if (!isContinuation) {
            editor.putString(KEY_SESSION_ID, UUID.randomUUID().toString())
            editor.putLong(KEY_RING_STARTED, now)
            editor.putString(KEY_NUMBER, number?.takeIf { it.isNotBlank() })
            editor.remove(KEY_AUTO_CUT_SESSION)
            editor.remove(KEY_AUTO_CUT_RING)
            editor.remove(KEY_VOICEMAIL_SESSION)
            editor.remove(KEY_VOICEMAIL_RING)
        } else if (!number.isNullOrBlank() && p.getString(KEY_NUMBER, null).isNullOrBlank()) {
            editor.putString(KEY_NUMBER, number)
        }
        editor.commit()
    }

    fun currentRingSession(context: Context): ActiveRing? {
        val p = prefs(context)
        val last = p.getString(KEY_LAST_STATE, IDLE) ?: IDLE
        val answered = p.getBoolean(KEY_ANSWERED, false)
        val sessionId = p.getString(KEY_SESSION_ID, null)
        if (last != RINGING || answered || sessionId.isNullOrBlank()) return null
        return ActiveRing(
            sessionId = sessionId,
            number = p.getString(KEY_NUMBER, null),
            ringStartedAt = p.getLong(KEY_RING_STARTED, 0L),
        )
    }

    fun markAutoCut(context: Context, sessionId: String, ringStartedAt: Long) {
        prefs(context).edit()
            .putString(KEY_AUTO_CUT_SESSION, sessionId)
            .putLong(KEY_AUTO_CUT_RING, ringStartedAt)
            .commit()
    }

    fun markVoicemailActive(context: Context, sessionId: String, ringStartedAt: Long) {
        prefs(context).edit()
            .putString(KEY_VOICEMAIL_SESSION, sessionId)
            .putLong(KEY_VOICEMAIL_RING, ringStartedAt)
            .commit()
    }

    fun clearVoicemailActive(context: Context) {
        prefs(context).edit()
            .remove(KEY_VOICEMAIL_SESSION)
            .remove(KEY_VOICEMAIL_RING)
            .commit()
    }

    fun isVoicemailActiveForCurrentSession(context: Context): Boolean {
        val p = prefs(context)
        val sessionId = p.getString(KEY_SESSION_ID, null) ?: return false
        val vmSession = p.getString(KEY_VOICEMAIL_SESSION, null) ?: return false
        return sessionId == vmSession
    }

    fun onOffHook(context: Context) {
        prefs(context).edit()
            .putString(KEY_LAST_STATE, OFFHOOK)
            .putBoolean(KEY_ANSWERED, true)
            .commit()
    }

    /**
     * Reconciles startup state if the app launches mid-call or after missed broadcasts.
     */
    fun syncFromTelephony(context: Context) {
        try {
            val tm = context.getSystemService(TelephonyManager::class.java) ?: return
            @Suppress("DEPRECATION")
            when (tm.callState) {
                TelephonyManager.CALL_STATE_OFFHOOK -> {
                    if (lastState(context) != OFFHOOK) onOffHook(context)
                }
                TelephonyManager.CALL_STATE_RINGING -> {
                    if (lastState(context) == IDLE) onRinging(context, null)
                }
                TelephonyManager.CALL_STATE_IDLE -> {
                    if (lastState(context) == OFFHOOK) {
                        prefs(context).edit()
                            .putString(KEY_LAST_STATE, IDLE)
                            .putString(KEY_NUMBER, null)
                            .putBoolean(KEY_ANSWERED, false)
                            .putString(KEY_WAITING_NUMBER, null)
                            .putLong(KEY_WAITING_RING_STARTED, 0L)
                            .commit()
                    }
                }
            }
        } catch (_: SecurityException) {
            // READ_PHONE_STATE may not be granted yet during onboarding.
        }
    }

    /**
     * Settles the call on IDLE. Returns missed-call details when a call rang and was not
     * answered (or a call-waiting caller dropped while the primary call ended), or null for
     * answered calls, outgoing calls, and duplicate IDLE broadcasts.
     */
    fun onIdle(context: Context, now: Long = System.currentTimeMillis()): Missed? {
        val p = prefs(context)
        val previous = p.getString(KEY_LAST_STATE, IDLE) ?: IDLE
        val number = p.getString(KEY_NUMBER, null)
        val ringStarted = p.getLong(KEY_RING_STARTED, 0L)
        val answered = p.getBoolean(KEY_ANSWERED, false)
        val sessionId = p.getString(KEY_SESSION_ID, null)
        val waitingNumber = p.getString(KEY_WAITING_NUMBER, null)
        val waitingRingStarted = p.getLong(KEY_WAITING_RING_STARTED, 0L)
        val lastHandledAt = p.getLong(KEY_LAST_HANDLED_AT, 0L)
        val lastHandledNumber = p.getString(KEY_LAST_HANDLED_NUMBER, null)
        val lastHandledRing = p.getLong(KEY_LAST_HANDLED_RING, 0L)
        val autoCutSession = p.getString(KEY_AUTO_CUT_SESSION, null)
        val autoCutRing = p.getLong(KEY_AUTO_CUT_RING, -1L)
        val vmSession = p.getString(KEY_VOICEMAIL_SESSION, null)
        val vmRing = p.getLong(KEY_VOICEMAIL_RING, -1L)

        p.edit()
            .putString(KEY_LAST_STATE, IDLE)
            .putString(KEY_NUMBER, null)
            .putLong(KEY_RING_STARTED, 0L)
            .putBoolean(KEY_ANSWERED, false)
            .putString(KEY_SESSION_ID, null)
            .putString(KEY_WAITING_NUMBER, null)
            .putLong(KEY_WAITING_RING_STARTED, 0L)
            .remove(KEY_AUTO_CUT_SESSION)
            .remove(KEY_AUTO_CUT_RING)
            .remove(KEY_VOICEMAIL_SESSION)
            .remove(KEY_VOICEMAIL_RING)
            .commit()

        // If voicemail answered and handled this session, suppress duplicate missed-call SMS flow.
        val wasVoicemail = (sessionId != null && sessionId == vmSession) ||
            (ringStarted > 0L && ringStarted == vmRing)
        if (wasVoicemail) {
            return null
        }

        val candidateNumber: String?
        val candidateRingStarted: Long
        val fromCallWaiting: Boolean

        if (previous == RINGING && !answered) {
            candidateNumber = number
            candidateRingStarted = ringStarted
            fromCallWaiting = false
        } else if (waitingRingStarted > 0L) {
            // A second incoming call arrived while OFFHOOK and was never picked up separately.
            candidateNumber = waitingNumber
            candidateRingStarted = waitingRingStarted
            fromCallWaiting = true
        } else {
            return null
        }

        // Deduplicate replay IDLE broadcasts for the exact same ring session / caller without
        // suppressing a genuinely different caller ringing right after.
        val sameRing = candidateRingStarted > 0L && candidateRingStarted == lastHandledRing
        val sameCallerBurst = !candidateNumber.isNullOrBlank() &&
            !lastHandledNumber.isNullOrBlank() &&
            PhoneNumbers.sameNumber(candidateNumber, lastHandledNumber) &&
            (now - lastHandledAt) in 0..2_000L
        val blindReplay = candidateNumber.isNullOrBlank() &&
            candidateRingStarted == 0L &&
            (now - lastHandledAt) in 0..1_500L

        if (sameRing || sameCallerBurst || blindReplay) return null

        p.edit()
            .putLong(KEY_LAST_HANDLED_AT, now)
            .putString(KEY_LAST_HANDLED_NUMBER, candidateNumber)
            .putLong(KEY_LAST_HANDLED_RING, candidateRingStarted)
            .commit()

        val wasAutoCut = !fromCallWaiting && (
            (sessionId != null && sessionId == autoCutSession) ||
                (candidateRingStarted > 0L && candidateRingStarted == autoCutRing)
            )

        return Missed(
            number = candidateNumber,
            ringStartedAt = candidateRingStarted,
            endedAt = now,
            sessionId = sessionId,
            fromCallWaiting = fromCallWaiting,
            autoCut = wasAutoCut,
        )
    }

    fun rememberNumber(context: Context, number: String?) {
        if (number.isNullOrBlank()) return
        val p = prefs(context)
        if (p.getString(KEY_NUMBER, null).isNullOrBlank()) {
            p.edit().putString(KEY_NUMBER, number).commit()
        }
    }

    data class ActiveRing(
        val sessionId: String,
        val number: String?,
        val ringStartedAt: Long,
    )

    data class Missed(
        val number: String?,
        val ringStartedAt: Long,
        val endedAt: Long,
        val sessionId: String? = null,
        val fromCallWaiting: Boolean = false,
        val autoCut: Boolean = false,
    ) {
        val ringDurationMs: Long get() = if (ringStartedAt > 0) endedAt - ringStartedAt else 0
    }
}
