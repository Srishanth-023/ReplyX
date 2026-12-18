package cc.ubermensch.ctm

import android.content.Context
import android.content.pm.PackageManager
import android.provider.CallLog
import android.telephony.SubscriptionManager

/**
 * Reconciles missed/rejected/answered calls and callback activity against Android's CallLog.
 */
object CallLogReader {

    private const val TAG = "CallLogReader"

    data class LoggedCall(
        val number: String?,
        val date: Long,
        val type: Int,
        val duration: Long,
        val subscriptionId: Int?,
        val presentationRestricted: Boolean = false,
    )

    private fun canRead(context: Context): Boolean =
        context.checkSelfPermission(android.Manifest.permission.READ_CALL_LOG) ==
            PackageManager.PERMISSION_GRANTED

    /**
     * Resolves the newest missed/rejected call logged at or after [since].
     * When [expectedNumber] is non-blank, only matches rows representing that same caller,
     * preventing a delayed CallLog write from attributing a previous caller's row.
     */
    fun latestMissedEntry(
        context: Context,
        since: Long,
        expectedNumber: String? = null,
    ): LoggedCall? {
        if (!canRead(context)) return null
        val cc = Settings.countryCode(context)
        return try {
            context.contentResolver.query(
                CallLog.Calls.CONTENT_URI,
                arrayOf(
                    CallLog.Calls.NUMBER,
                    CallLog.Calls.DATE,
                    CallLog.Calls.TYPE,
                    CallLog.Calls.DURATION,
                    CallLog.Calls.PHONE_ACCOUNT_ID,
                    CallLog.Calls.NUMBER_PRESENTATION,
                ),
                "${CallLog.Calls.DATE} >= ? AND ${CallLog.Calls.TYPE} IN (?, ?)",
                arrayOf(
                    since.toString(),
                    CallLog.Calls.MISSED_TYPE.toString(),
                    CallLog.Calls.REJECTED_TYPE.toString(),
                ),
                "${CallLog.Calls.DATE} DESC",
            )?.use { c ->
                var scanned = 0
                while (c.moveToNext() && scanned < 50) {
                    scanned++
                    val presentation = c.getInt(5)
                    val restricted = presentation == CallLog.Calls.PRESENTATION_RESTRICTED ||
                        presentation == CallLog.Calls.PRESENTATION_UNKNOWN ||
                        presentation == CallLog.Calls.PRESENTATION_PAYPHONE
                    val rawNumber = if (restricted) null else c.getString(0)

                    if (!expectedNumber.isNullOrBlank()) {
                        if (rawNumber == null ||
                            !mayShareSuffix(rawNumber, expectedNumber) ||
                            !PhoneNumbers.sameNumber(rawNumber, expectedNumber, cc)
                        ) {
                            continue
                        }
                    }

                    return@use LoggedCall(
                        number = rawNumber,
                        date = c.getLong(1),
                        type = c.getInt(2),
                        duration = c.getLong(3),
                        subscriptionId = parseSubscriptionId(context, c.getString(4)),
                        presentationRestricted = restricted,
                    )
                }
                null
            }
        } catch (e: Exception) {
            AppLog.w(TAG, "call log lookup failed", e)
            null
        }
    }

    fun latestMissedNumber(context: Context, since: Long): String? =
        latestMissedEntry(context, since)?.number

    /**
     * Inspects CallLog entries around [ringStartedAt]..[endedAt] for [e164] to distinguish
     * genuine missed calls, intentional rejections, and answered calls.
     */
    fun classifyOutcome(
        context: Context,
        e164: String,
        ringStartedAt: Long,
        endedAt: Long,
    ): String {
        if (!canRead(context)) return Db.OUTCOME_UNKNOWN
        val windowStart = (if (ringStartedAt > 0L) ringStartedAt else endedAt) - 15_000L
        val windowEnd = endedAt + 10_000L
        return try {
            context.contentResolver.query(
                CallLog.Calls.CONTENT_URI,
                arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.DATE, CallLog.Calls.TYPE, CallLog.Calls.DURATION),
                "${CallLog.Calls.DATE} >= ? AND ${CallLog.Calls.DATE} <= ?",
                arrayOf(windowStart.toString(), windowEnd.toString()),
                "${CallLog.Calls.DATE} DESC",
            )?.use { c ->
                val cc = Settings.countryCode(context)
                while (c.moveToNext()) {
                    val raw = c.getString(0)
                    if (!mayShareSuffix(raw, e164)) continue
                    val logged = PhoneNumbers.toE164(raw, cc, context) ?: continue
                    if (!PhoneNumbers.sameNumber(logged, e164, cc)) continue
                    return@use when (c.getInt(2)) {
                        CallLog.Calls.MISSED_TYPE -> Db.OUTCOME_MISSED
                        CallLog.Calls.REJECTED_TYPE -> Db.OUTCOME_REJECTED
                        CallLog.Calls.INCOMING_TYPE -> "answered"
                        else -> Db.OUTCOME_UNKNOWN
                    }
                }
                Db.OUTCOME_UNKNOWN
            } ?: Db.OUTCOME_UNKNOWN
        } catch (e: Exception) {
            AppLog.w(TAG, "call outcome classification failed", e)
            Db.OUTCOME_UNKNOWN
        }
    }

    /**
     * Checks whether the user called back or answered a later call after [since].
     * Scans all CallLog entries after [since] without an arbitrary row cap.
     */
    fun handledSince(context: Context, e164: String, since: Long): String? {
        if (!canRead(context)) return null
        return try {
            context.contentResolver.query(
                CallLog.Calls.CONTENT_URI,
                arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.DATE, CallLog.Calls.TYPE, CallLog.Calls.DURATION),
                "${CallLog.Calls.DATE} > ?",
                arrayOf(since.toString()),
                "${CallLog.Calls.DATE} DESC",
            )?.use { c ->
                val countryCode = Settings.countryCode(context)
                while (c.moveToNext()) {
                    val raw = c.getString(0)
                    if (!mayShareSuffix(raw, e164)) continue
                    val logged = PhoneNumbers.toE164(raw, countryCode, context) ?: continue
                    if (!PhoneNumbers.sameNumber(logged, e164, countryCode)) continue
                    when (c.getInt(2)) {
                        CallLog.Calls.OUTGOING_TYPE -> return@use "you called them back"
                        CallLog.Calls.INCOMING_TYPE -> return@use "you answered a later call"
                    }
                }
                null
            }
        } catch (e: Exception) {
            AppLog.w(TAG, "call log check failed", e)
            null
        }
    }

    /**
     * Timestamp of the most recent two-way conversation with [e164], used for counter resets.
     */
    fun lastConversationAt(context: Context, e164: String): Long? {
        if (!canRead(context)) return null
        return try {
            context.contentResolver.query(
                CallLog.Calls.CONTENT_URI,
                arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.DATE, CallLog.Calls.TYPE, CallLog.Calls.DURATION),
                "${CallLog.Calls.TYPE} IN (?, ?)",
                arrayOf(
                    CallLog.Calls.INCOMING_TYPE.toString(),
                    CallLog.Calls.OUTGOING_TYPE.toString(),
                ),
                "${CallLog.Calls.DATE} DESC",
            )?.use { c ->
                val countryCode = Settings.countryCode(context)
                var scanned = 0
                while (c.moveToNext() && scanned < 1000) {
                    scanned++
                    val raw = c.getString(0)
                    if (!mayShareSuffix(raw, e164)) continue
                    val logged = PhoneNumbers.toE164(raw, countryCode, context) ?: continue
                    if (!PhoneNumbers.sameNumber(logged, e164, countryCode)) continue
                    if (c.getLong(3) <= 0L && c.getInt(2) == CallLog.Calls.OUTGOING_TYPE) continue
                    return@use c.getLong(1)
                }
                null
            }
        } catch (e: Exception) {
            AppLog.w(TAG, "conversation lookup failed", e)
            null
        }
    }

    /**
     * Zero-allocation trailing-digits pre-filter: two phone numbers cannot be canonically
     * equal unless their trailing 4 digits match. Eliminates libphonenumber parsing overhead
     * across unrelated CallLog rows.
     */
    internal fun mayShareSuffix(a: String?, b: String?): Boolean {
        if (a.isNullOrBlank() || b.isNullOrBlank()) return false
        var ia = a.length - 1
        var ib = b.length - 1
        var compared = 0
        while (compared < 4) {
            while (ia >= 0 && !a[ia].isDigit()) ia--
            while (ib >= 0 && !b[ib].isDigit()) ib--
            if (ia < 0 || ib < 0) return compared > 0
            if (a[ia] != b[ib]) return false
            ia--
            ib--
            compared++
        }
        return true
    }

    private fun parseSubscriptionId(context: Context, phoneAccountId: String?): Int? {
        if (phoneAccountId.isNullOrBlank()) return null
        phoneAccountId.toIntOrNull()?.let { if (it >= 0) return it }
        if (context.checkSelfPermission(android.Manifest.permission.READ_PHONE_STATE) !=
            PackageManager.PERMISSION_GRANTED
        ) return null
        return try {
            val sm = context.getSystemService(SubscriptionManager::class.java) ?: return null
            sm.activeSubscriptionInfoList?.firstOrNull { info ->
                (!info.iccId.isNullOrBlank() && phoneAccountId.contains(info.iccId)) ||
                    phoneAccountId == info.subscriptionId.toString()
            }?.subscriptionId
        } catch (_: Exception) {
            null
        }
    }
}
