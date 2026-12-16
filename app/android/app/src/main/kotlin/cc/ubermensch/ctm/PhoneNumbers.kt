package cc.ubermensch.ctm

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.telephony.PhoneNumberUtils
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import java.util.Locale

/**
 * Standards-compliant international phone number normalization, formatting, safety
 * classification, and canonical comparison without external binary dependencies.
 */
object PhoneNumbers {

    enum class DestinationClass {
        VALID_PERSONAL,
        EMERGENCY,
        SHORT_CODE,
        PREMIUM_OR_SERVICE,
        WITHHELD,
        INVALID,
    }

    data class ParsedNumber(
        val raw: String,
        val e164: String?,
        val countryCode: String?,
        val nationalNumber: String?,
        val classification: DestinationClass,
        val blockReason: String?,
    ) {
        val isReplyAllowed: Boolean get() = classification == DestinationClass.VALID_PERSONAL && e164 != null
    }

    data class CountryInfo(
        val iso: String,
        val callingCode: String,
        val name: String,
        val minNsn: Int = 6,
        val maxNsn: Int = 11,
        val usesZeroTrunk: Boolean = true,
    )

    private val COUNTRIES = listOf(
        CountryInfo("US", "1", "United States / Canada", 10, 10, usesZeroTrunk = false),
        CountryInfo("CA", "1", "Canada", 10, 10, usesZeroTrunk = false),
        CountryInfo("RU", "7", "Russia / Kazakhstan", 10, 10, usesZeroTrunk = false),
        CountryInfo("KZ", "7", "Kazakhstan", 10, 10, usesZeroTrunk = false),
        CountryInfo("EG", "20", "Egypt", 9, 10),
        CountryInfo("ZA", "27", "South Africa", 9, 9),
        CountryInfo("GR", "30", "Greece", 10, 10, usesZeroTrunk = false),
        CountryInfo("NL", "31", "Netherlands", 9, 9),
        CountryInfo("BE", "32", "Belgium", 8, 9),
        CountryInfo("FR", "33", "France", 9, 9),
        CountryInfo("ES", "34", "Spain", 9, 9, usesZeroTrunk = false),
        CountryInfo("HU", "36", "Hungary", 8, 9),
        CountryInfo("IT", "39", "Italy", 6, 11, usesZeroTrunk = false),
        CountryInfo("RO", "40", "Romania", 9, 9),
        CountryInfo("CH", "41", "Switzerland", 9, 9),
        CountryInfo("AT", "43", "Austria", 7, 13),
        CountryInfo("GB", "44", "United Kingdom", 9, 10),
        CountryInfo("DK", "45", "Denmark", 8, 8, usesZeroTrunk = false),
        CountryInfo("SE", "46", "Sweden", 7, 10),
        CountryInfo("NO", "47", "Norway", 8, 8, usesZeroTrunk = false),
        CountryInfo("PL", "48", "Poland", 9, 9, usesZeroTrunk = false),
        CountryInfo("DE", "49", "Germany", 6, 12),
        CountryInfo("PE", "51", "Peru", 8, 9),
        CountryInfo("MX", "52", "Mexico", 10, 10, usesZeroTrunk = false),
        CountryInfo("AR", "54", "Argentina", 10, 11),
        CountryInfo("BR", "55", "Brazil", 10, 11),
        CountryInfo("CL", "56", "Chile", 9, 9, usesZeroTrunk = false),
        CountryInfo("CO", "57", "Colombia", 10, 10, usesZeroTrunk = false),
        CountryInfo("VE", "58", "Venezuela", 10, 10),
        CountryInfo("MY", "60", "Malaysia", 8, 10),
        CountryInfo("AU", "61", "Australia", 9, 9),
        CountryInfo("ID", "62", "Indonesia", 8, 12),
        CountryInfo("PH", "63", "Philippines", 9, 10),
        CountryInfo("NZ", "64", "New Zealand", 8, 10),
        CountryInfo("SG", "65", "Singapore", 8, 8, usesZeroTrunk = false),
        CountryInfo("TH", "66", "Thailand", 8, 9),
        CountryInfo("JP", "81", "Japan", 9, 10),
        CountryInfo("KR", "82", "South Korea", 8, 11),
        CountryInfo("VN", "84", "Vietnam", 8, 10),
        CountryInfo("CN", "86", "China", 7, 11),
        CountryInfo("TR", "90", "Turkey", 10, 10),
        CountryInfo("IN", "91", "India", 10, 10),
        CountryInfo("PK", "92", "Pakistan", 9, 10),
        CountryInfo("AF", "93", "Afghanistan", 9, 9),
        CountryInfo("LK", "94", "Sri Lanka", 9, 9),
        CountryInfo("MM", "95", "Myanmar", 7, 10),
        CountryInfo("IR", "98", "Iran", 10, 10),
        CountryInfo("MA", "212", "Morocco", 9, 9),
        CountryInfo("DZ", "213", "Algeria", 9, 9),
        CountryInfo("TN", "216", "Tunisia", 8, 8, usesZeroTrunk = false),
        CountryInfo("KE", "254", "Kenya", 9, 9),
        CountryInfo("NG", "234", "Nigeria", 8, 10),
        CountryInfo("GH", "233", "Ghana", 9, 9),
        CountryInfo("PT", "351", "Portugal", 9, 9, usesZeroTrunk = false),
        CountryInfo("IE", "353", "Ireland", 7, 9),
        CountryInfo("FI", "358", "Finland", 6, 10),
        CountryInfo("BG", "359", "Bulgaria", 8, 9),
        CountryInfo("UA", "380", "Ukraine", 9, 9),
        CountryInfo("RS", "381", "Serbia", 8, 9),
        CountryInfo("HR", "385", "Croatia", 8, 9),
        CountryInfo("CZ", "420", "Czechia", 9, 9, usesZeroTrunk = false),
        CountryInfo("SK", "421", "Slovakia", 9, 9),
        CountryInfo("HK", "852", "Hong Kong", 8, 8, usesZeroTrunk = false),
        CountryInfo("MO", "853", "Macau", 8, 8, usesZeroTrunk = false),
        CountryInfo("KH", "855", "Cambodia", 8, 9),
        CountryInfo("BD", "880", "Bangladesh", 10, 10),
        CountryInfo("TW", "886", "Taiwan", 8, 9),
        CountryInfo("AE", "971", "UAE", 8, 9),
        CountryInfo("IL", "972", "Israel", 8, 9),
        CountryInfo("QA", "974", "Qatar", 8, 8, usesZeroTrunk = false),
        CountryInfo("NP", "977", "Nepal", 8, 10),
        CountryInfo("SA", "966", "Saudi Arabia", 9, 9),
        CountryInfo("KW", "965", "Kuwait", 8, 8, usesZeroTrunk = false),
        CountryInfo("BH", "973", "Bahrain", 8, 8, usesZeroTrunk = false),
        CountryInfo("OM", "968", "Oman", 8, 8, usesZeroTrunk = false),
        CountryInfo("JO", "962", "Jordan", 8, 9),
        CountryInfo("LB", "961", "Lebanon", 7, 8),
        CountryInfo("IQ", "964", "Iraq", 8, 10),
        CountryInfo("AZ", "994", "Azerbaijan", 9, 9),
        CountryInfo("GE", "995", "Georgia", 9, 9),
        CountryInfo("UZ", "998", "Uzbekistan", 9, 9),
    )

    private val ISO_TO_COUNTRY: Map<String, CountryInfo> = COUNTRIES.associateBy { it.iso }

    // Known calling codes (1–3 digits) sorted longest-first for unambiguous prefix splitting.
    private val KNOWN_CALLING_CODES: List<String> = (
        COUNTRIES.map { it.callingCode } + listOf(
            "20", "27", "30", "31", "32", "33", "34", "36", "39", "40", "41", "43", "44",
            "45", "46", "47", "48", "49", "51", "52", "53", "54", "55", "56", "57", "58",
            "60", "61", "62", "63", "64", "65", "66", "81", "82", "84", "86", "90", "91",
            "92", "93", "94", "95", "98",
            "211", "212", "213", "216", "218", "220", "221", "222", "223", "224", "225",
            "226", "227", "228", "229", "230", "231", "232", "233", "234", "235", "236",
            "237", "238", "239", "240", "241", "242", "243", "244", "245", "246", "248",
            "249", "250", "251", "252", "253", "254", "255", "256", "257", "258", "260",
            "261", "262", "263", "264", "265", "266", "267", "268", "269", "290", "291",
            "297", "298", "299", "350", "351", "352", "353", "354", "355", "356", "357",
            "358", "359", "370", "371", "372", "373", "374", "375", "376", "377", "378",
            "380", "381", "382", "383", "385", "386", "387", "389", "420", "421", "423",
            "500", "501", "502", "503", "504", "505", "506", "507", "508", "509", "590",
            "591", "592", "593", "594", "595", "596", "597", "598", "599", "670", "672",
            "673", "674", "675", "676", "677", "678", "679", "680", "681", "682", "683",
            "685", "686", "687", "688", "689", "690", "691", "692", "800", "808", "850",
            "852", "853", "855", "856", "870", "880", "881", "882", "883", "886", "960", "961", "962", "963", "964", "965", "966",
            "967", "968", "970", "971", "972", "973", "974", "975", "976", "977", "992",
            "993", "994", "995", "996", "998",
        )
    ).distinct().sortedByDescending { it.length }

    private val CODE_TO_COUNTRIES: Map<String, List<CountryInfo>> = COUNTRIES.groupBy { it.callingCode }

    private val WITHHELD_SENTINELS = setOf(
        "unknown", "private", "restricted", "anonymous", "unavailable", "payphone",
        "blocked", "withheld", "secret", "hidden", "-1", "-2", "-3",
    )

    private val STATIC_EMERGENCY_NUMBERS = setOf(
        "000", "100", "101", "102", "103", "104", "108", "110", "111", "112",
        "114", "115", "117", "118", "119", "120", "122", "15", "155", "17",
        "18", "190", "192", "193", "911", "995", "997", "998", "999",
    )

    // International toll-free / premium / satellite prefixes that should never receive auto-replies.
    private val PREMIUM_OR_SERVICE_PREFIXES = listOf(
        "1900", "1976", "1800", "1888", "1877", "1866", "1855", "1844", "1833",
        "449", "4480", "4484", "4487", "4470",
        "49900", "49137", "49180", "49800",
        "3389", "3380",
        "911800", "911860", "91900",
        "61190", "611800", "611300",
        "90900", "90800",
        "800", "808", "870", "881", "882", "883",
    )

    fun supportedCountries(): List<CountryInfo> =
        COUNTRIES.distinctBy { "${it.callingCode}:${it.name}" }.sortedBy { it.name }

    fun countryCodeForIso(iso: String?): String? =
        iso?.trim()?.uppercase(Locale.US)?.let { ISO_TO_COUNTRY[it]?.callingCode }

    /**
     * Resolves the best default calling code for the device when no explicit code is forced:
     * SIM country ISO -> Network country ISO -> Device Locale country -> "1".
     */
    fun detectDeviceCountryCode(context: Context, subscriptionId: Int = -1): String {
        try {
            if (subscriptionId >= 0 &&
                context.checkSelfPermission(android.Manifest.permission.READ_PHONE_STATE) ==
                PackageManager.PERMISSION_GRANTED
            ) {
                val sm = context.getSystemService(SubscriptionManager::class.java)
                val info = sm?.getActiveSubscriptionInfo(subscriptionId)
                countryCodeForIso(info?.countryIso)?.let { return it }
            }
            val tm = context.getSystemService(TelephonyManager::class.java)
            countryCodeForIso(tm?.simCountryIso)?.let { return it }
            countryCodeForIso(tm?.networkCountryIso)?.let { return it }
        } catch (_: Exception) {
            // Fall through to Locale in unit tests or restricted contexts.
        }
        return countryCodeForIso(Locale.getDefault().country) ?: "1"
    }

    /**
     * Full parsing and destination safety classification.
     * Note: [context] is optional so pure JVM unit tests can exercise all parsing rules directly.
     */
    fun classify(
        raw: String?,
        defaultCountryCode: String,
        context: Context? = null,
    ): ParsedNumber {
        if (raw.isNullOrBlank()) {
            return ParsedNumber(
                raw = raw ?: "",
                e164 = null,
                countryCode = null,
                nationalNumber = null,
                classification = DestinationClass.WITHHELD,
                blockReason = "caller id was withheld",
            )
        }

        val cleanedInput = raw.trim().removePrefix("tel:").removePrefix("TEL:").trim()
        val lower = cleanedInput.lowercase(Locale.US)
        if (lower.isEmpty() || lower in WITHHELD_SENTINELS) {
            return ParsedNumber(
                raw = raw,
                e164 = null,
                countryCode = null,
                nationalNumber = null,
                classification = DestinationClass.WITHHELD,
                blockReason = "caller id was withheld",
            )
        }

        // Reject alphanumeric sender IDs (e.g., "VM-BANK", "INFO") instead of stripping letters into fake digits.
        if (cleanedInput.any { it.isLetter() }) {
            return ParsedNumber(
                raw = raw,
                e164 = null,
                countryCode = null,
                nationalNumber = null,
                classification = DestinationClass.INVALID,
                blockReason = "alphanumeric sender id is not dialable",
            )
        }

        val hasPlus = cleanedInput.startsWith("+")
        var digits = cleanedInput.filter { it.isDigit() }
        if (digits.isEmpty() || digits.all { it == '0' }) {
            return ParsedNumber(
                raw = raw,
                e164 = null,
                countryCode = null,
                nationalNumber = null,
                classification = DestinationClass.INVALID,
                blockReason = "invalid phone number",
            )
        }

        // Emergency number check before expansion.
        if (isEmergencyNumber(cleanedInput, digits, context)) {
            return ParsedNumber(
                raw = raw,
                e164 = null,
                countryCode = null,
                nationalNumber = digits,
                classification = DestinationClass.EMERGENCY,
                blockReason = "emergency numbers never receive automated replies",
            )
        }

        // Short codes (banks, OTP, USSD, carrier services): <= 6 digits without international prefix.
        if (!hasPlus && digits.length <= 6) {
            return ParsedNumber(
                raw = raw,
                e164 = digits,
                countryCode = null,
                nationalNumber = digits,
                classification = DestinationClass.SHORT_CODE,
                blockReason = "short code or service number",
            )
        }

        val cleanCc = defaultCountryCode.filter { it.isDigit() }.ifEmpty { "1" }

        if (!hasPlus) {
            digits = when {
                digits.startsWith("0011") && cleanCc == "61" -> digits.removePrefix("0011")
                digits.startsWith("011") && cleanCc == "1" -> digits.removePrefix("011")
                digits.startsWith("810") && cleanCc == "7" -> digits.removePrefix("810")
                digits.startsWith("00") -> digits.removePrefix("00")
                digits.startsWith("8") && cleanCc == "7" && digits.length == 11 -> "7" + digits.substring(1)
                digits.startsWith("0") -> cleanCc + digits.trimStart('0')
                else -> {
                    val country = CODE_TO_COUNTRIES[cleanCc]?.firstOrNull()
                    if (country != null && digits.length in country.minNsn..country.maxNsn) {
                        // Prefer local interpretation unless digits already start with cleanCc at full E.164 length.
                        if (digits.startsWith(cleanCc) &&
                            digits.length - cleanCc.length in country.minNsn..country.maxNsn
                        ) {
                            digits
                        } else {
                            cleanCc + digits
                        }
                    } else if (digits.length <= 10) {
                        cleanCc + digits
                    } else {
                        digits
                    }
                }
            }
        } else {
            // Strip erroneously entered trunk '0' immediately after country code (e.g., +44 07700...).
            val split = splitCallingCode(digits)
            if (split != null) {
                val (cc, nsn) = split
                val usesZeroTrunk = CODE_TO_COUNTRIES[cc]?.any { it.usesZeroTrunk } ?: true
                if (usesZeroTrunk && nsn.startsWith("0") && nsn.length > 7) {
                    digits = cc + nsn.trimStart('0')
                }
            }
        }

        if (digits.length !in 7..15) {
            return ParsedNumber(
                raw = raw,
                e164 = null,
                countryCode = null,
                nationalNumber = null,
                classification = DestinationClass.INVALID,
                blockReason = "phone number length out of E.164 range",
            )
        }

        val split = splitCallingCode(digits)
        if (split == null) {
            return ParsedNumber(
                raw = raw,
                e164 = null,
                countryCode = null,
                nationalNumber = null,
                classification = DestinationClass.INVALID,
                blockReason = "unknown country calling code",
            )
        }

        val (cc, nsn) = split
        val countryMeta = CODE_TO_COUNTRIES[cc]?.firstOrNull()
        if (countryMeta != null && nsn.length !in countryMeta.minNsn..countryMeta.maxNsn) {
            return ParsedNumber(
                raw = raw,
                e164 = null,
                countryCode = cc,
                nationalNumber = nsn,
                classification = DestinationClass.INVALID,
                blockReason = "invalid subscriber number length for +$cc",
            )
        }

        if (isEmergencyNumber("+$digits", nsn, context)) {
            return ParsedNumber(
                raw = raw,
                e164 = null,
                countryCode = cc,
                nationalNumber = nsn,
                classification = DestinationClass.EMERGENCY,
                blockReason = "emergency numbers never receive automated replies",
            )
        }

        if (isPremiumOrService(digits)) {
            return ParsedNumber(
                raw = raw,
                e164 = digits,
                countryCode = cc,
                nationalNumber = nsn,
                classification = DestinationClass.PREMIUM_OR_SERVICE,
                blockReason = "premium-rate, toll-free, or service number",
            )
        }

        return ParsedNumber(
            raw = raw,
            e164 = digits,
            countryCode = cc,
            nationalNumber = nsn,
            classification = DestinationClass.VALID_PERSONAL,
            blockReason = null,
        )
    }

    /**
     * Normalizes a phone number to bare E.164 digits (or short code for display/logging),
     * returning null for withheld or unusable destinations.
     */
    fun toE164(raw: String?, defaultCountryCode: String, context: Context? = null): String? =
        classify(raw, defaultCountryCode, context).e164

    /**
     * Strict normalization for automated reply destinations: returns bare E.164 digits ONLY
     * when the destination is safe and valid for automated messaging.
     */
    fun toReplyE164(raw: String?, defaultCountryCode: String, context: Context? = null): String? {
        val parsed = classify(raw, defaultCountryCode, context)
        return if (parsed.isReplyAllowed) parsed.e164 else null
    }

    fun splitCallingCode(e164Digits: String): Pair<String, String>? {
        for (cc in KNOWN_CALLING_CODES) {
            if (e164Digits.startsWith(cc) && e164Digits.length > cc.length) {
                return cc to e164Digits.substring(cc.length)
            }
        }
        return null
    }

    fun isEmergencyNumber(raw: String, digits: String, context: Context? = null): Boolean {
        if (digits in STATIC_EMERGENCY_NUMBERS) return true
        try {
            if (context != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val tm = context.getSystemService(TelephonyManager::class.java)
                if (tm != null && (tm.isEmergencyNumber(raw) || tm.isEmergencyNumber(digits))) {
                    return true
                }
            }
            @Suppress("DEPRECATION")
            if (PhoneNumberUtils.isEmergencyNumber(raw) || PhoneNumberUtils.isEmergencyNumber(digits)) {
                return true
            }
        } catch (_: Exception) {
            // Pure JVM tests hit unmocked Android framework methods; static table still protects.
        }
        return false
    }

    fun isPremiumOrService(e164Digits: String): Boolean =
        PREMIUM_OR_SERVICE_PREFIXES.any { e164Digits.startsWith(it) }

    /**
     * Canonical comparison: requires exact E.164 equality whenever both numbers carry a
     * valid country calling code, preventing cross-country suffix collisions. Only allows
     * national-number matching when one side lacks a calling code (legacy stored rows).
     */
    fun sameNumber(a: String?, b: String?): Boolean {
        if (a.isNullOrBlank() || b.isNullOrBlank()) return false
        val cleanA = a.filter { it.isDigit() }
        val cleanB = b.filter { it.isDigit() }
        if (cleanA.isEmpty() || cleanB.isEmpty()) return false
        if (cleanA == cleanB) return true

        val splitA = splitCallingCode(cleanA)
        val splitB = splitCallingCode(cleanB)
        if (splitA != null && splitB != null) {
            // Different country codes NEVER represent the same subscriber.
            if (splitA.first != splitB.first) return false
            return splitA.second.trimStart('0') == splitB.second.trimStart('0')
        }
        return false
    }

    /** Checks whether [e164] matches any active SIM's own phone number on the device. */
    fun isOwnDeviceNumber(context: Context, e164: String?): Boolean {
        if (e164.isNullOrBlank()) return false
        if (context.checkSelfPermission(android.Manifest.permission.READ_PHONE_STATE) !=
            PackageManager.PERMISSION_GRANTED
        ) return false

        val defaultCc = Settings.countryCode(context)
        try {
            val sm = context.getSystemService(SubscriptionManager::class.java)
            @Suppress("DEPRECATION")
            sm?.activeSubscriptionInfoList?.forEach { info ->
                val rawOwn = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    sm.getPhoneNumber(info.subscriptionId)
                } else {
                    info.number
                }
                val ownE164 = toE164(rawOwn, defaultCc, context)
                if (sameNumber(ownE164, e164)) return true
            }
        } catch (_: Exception) {
            // SecurityException on restricted SIMs is safe to ignore.
        }
        return false
    }

    /** Human-readable international formatting. */
    fun pretty(e164: String?): String {
        if (e164.isNullOrBlank()) return "Unknown"
        val clean = e164.filter { it.isDigit() }
        if (clean.length <= 6) return clean

        val split = splitCallingCode(clean)
        if (split != null) {
            val (cc, nsn) = split
            if (cc == "1" && nsn.length == 10) {
                return "+1 (${nsn.substring(0, 3)}) ${nsn.substring(3, 6)}-${nsn.substring(6)}"
            }
            if (cc == "90" && nsn.length == 10) {
                return "+90 ${nsn.substring(0, 3)} ${nsn.substring(3, 6)} ${nsn.substring(6, 8)} ${nsn.substring(8)}"
            }
            try {
                val iso = CODE_TO_COUNTRIES[cc]?.firstOrNull()?.iso ?: Locale.getDefault().country
                val formatted = PhoneNumberUtils.formatNumber("+$clean", iso)
                if (!formatted.isNullOrBlank()) return formatted
            } catch (_: Exception) {
                // Fallback for pure JVM tests.
            }
            return "+$cc ${nsn.chunked(3).joinToString(" ")}"
        }
        return "+$clean"
    }
}
