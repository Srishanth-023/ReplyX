package cc.ubermensch.ctm

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.telephony.PhoneNumberUtils
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import com.google.i18n.phonenumbers.NumberParseException
import com.google.i18n.phonenumbers.PhoneNumberUtil
import com.google.i18n.phonenumbers.Phonenumber
import com.google.i18n.phonenumbers.ShortNumberInfo
import java.util.Locale

/**
 * Standards-compliant international phone number normalization, formatting, safety
 * classification, and canonical comparison backed by Google's libphonenumber.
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
    )

    private val phoneUtil: PhoneNumberUtil by lazy { PhoneNumberUtil.getInstance() }
    private val shortInfo: ShortNumberInfo by lazy { ShortNumberInfo.getInstance() }

    private val COUNTRIES: List<CountryInfo> by lazy {
        val priorityIsos = mapOf(
            "US" to "United States / Canada",
            "GB" to "United Kingdom",
            "IN" to "India",
            "TR" to "Turkey",
            "DE" to "Germany",
            "FR" to "France",
            "IT" to "Italy",
            "ES" to "Spain",
            "CA" to "Canada",
            "AU" to "Australia",
            "SG" to "Singapore",
            "AE" to "UAE",
            "SA" to "Saudi Arabia",
            "BR" to "Brazil",
            "MX" to "Mexico",
            "JP" to "Japan",
            "KR" to "South Korea",
            "CN" to "China",
            "ID" to "Indonesia",
            "PH" to "Philippines",
            "MY" to "Malaysia",
            "PK" to "Pakistan",
            "BD" to "Bangladesh",
            "RU" to "Russia",
        )
        phoneUtil.supportedRegions
            .asSequence()
            .filter { it.length == 2 }
            .mapNotNull { iso ->
                val cc = phoneUtil.getCountryCodeForRegion(iso)
                if (cc <= 0) null
                else {
                    val displayName = priorityIsos[iso]
                        ?: Locale.Builder().setRegion(iso).build().getDisplayCountry(Locale.ENGLISH).ifEmpty { iso }
                    CountryInfo(iso = iso, callingCode = cc.toString(), name = displayName)
                }
            }
            .sortedBy { it.name }
            .toList()
    }

    private val PRIMARY_ISO_BY_CALLING_CODE = mapOf(
        "1" to "US",
        "7" to "RU",
        "20" to "EG",
        "27" to "ZA",
        "30" to "GR",
        "31" to "NL",
        "32" to "BE",
        "33" to "FR",
        "34" to "ES",
        "36" to "HU",
        "39" to "IT",
        "40" to "RO",
        "41" to "CH",
        "43" to "AT",
        "44" to "GB",
        "45" to "DK",
        "46" to "SE",
        "47" to "NO",
        "48" to "PL",
        "49" to "DE",
        "52" to "MX",
        "54" to "AR",
        "55" to "BR",
        "60" to "MY",
        "61" to "AU",
        "62" to "ID",
        "63" to "PH",
        "64" to "NZ",
        "65" to "SG",
        "66" to "TH",
        "81" to "JP",
        "82" to "KR",
        "84" to "VN",
        "86" to "CN",
        "90" to "TR",
        "91" to "IN",
        "92" to "PK",
        "94" to "LK",
        "98" to "IR",
        "234" to "NG",
        "254" to "KE",
        "351" to "PT",
        "353" to "IE",
        "358" to "FI",
        "380" to "UA",
        "852" to "HK",
        "880" to "BD",
        "886" to "TW",
        "966" to "SA",
        "971" to "AE",
        "972" to "IL",
        "977" to "NP",
    )

    private val WITHHELD_SENTINELS = setOf(
        "unknown", "private", "restricted", "anonymous", "unavailable", "payphone",
        "blocked", "withheld", "secret", "hidden", "-1", "-2", "-3",
    )

    private val STATIC_EMERGENCY_NUMBERS = setOf(
        "000", "100", "101", "102", "103", "104", "108", "110", "111", "112",
        "114", "115", "117", "118", "119", "120", "122", "15", "155", "17",
        "18", "190", "192", "193", "911", "995", "997", "998", "999",
    )

    private val DIRECTIONAL_FORMATTING_CHARS = Regex("[\\u200E\\u200F\\u202A-\\u202E\\u2066-\\u2069]")

    fun supportedCountries(): List<CountryInfo> =
        COUNTRIES.distinctBy { "${it.callingCode}:${it.name}" }

    fun countryCodeForIso(iso: String?): String? {
        val norm = iso?.trim()?.uppercase(Locale.US) ?: return null
        if (norm.length != 2) return null
        val cc = phoneUtil.getCountryCodeForRegion(norm)
        return if (cc > 0) cc.toString() else null
    }

    /** Resolves an ISO 3166-1 alpha-2 region from a setting value (calling code or ISO). */
    fun regionIsoFor(countryCodeOrIso: String?): String {
        val raw = countryCodeOrIso?.trim().orEmpty()
        if (raw.length == 2 && raw.all { it.isLetter() }) {
            val upper = raw.uppercase(Locale.US)
            if (phoneUtil.getCountryCodeForRegion(upper) > 0) return upper
        }
        val digits = raw.filter { it.isDigit() }
        if (digits.isNotEmpty()) {
            PRIMARY_ISO_BY_CALLING_CODE[digits]?.let { return it }
            val ccInt = digits.toIntOrNull()
            if (ccInt != null && ccInt > 0) {
                val region = phoneUtil.getRegionCodeForCountryCode(ccInt)
                if (!region.isNullOrBlank() && region != "ZZ" && region != "001") return region
            }
        }
        val localeCountry = Locale.getDefault().country.uppercase(Locale.US)
        if (localeCountry.length == 2 && phoneUtil.getCountryCodeForRegion(localeCountry) > 0) {
            return localeCountry
        }
        return "US"
    }

    /**
     * Resolves the best default calling code for the device when no explicit code is forced:
     * SIM country ISO -> Network country ISO -> Device Locale country -> "1".
     */
    fun detectDeviceCountryCode(context: Context, subscriptionId: Int = -1): String {
        return countryCodeForIso(detectDeviceRegionIso(context, subscriptionId)) ?: "1"
    }

    fun detectDeviceRegionIso(context: Context, subscriptionId: Int = -1): String {
        try {
            if (subscriptionId >= 0 &&
                context.checkSelfPermission(android.Manifest.permission.READ_PHONE_STATE) ==
                PackageManager.PERMISSION_GRANTED
            ) {
                val sm = context.getSystemService(SubscriptionManager::class.java)
                val info = sm?.getActiveSubscriptionInfo(subscriptionId)
                countryCodeForIso(info?.countryIso)?.let { return info!!.countryIso.uppercase(Locale.US) }
            }
            val tm = context.getSystemService(TelephonyManager::class.java)
            countryCodeForIso(tm?.simCountryIso)?.let { return tm!!.simCountryIso.uppercase(Locale.US) }
            countryCodeForIso(tm?.networkCountryIso)?.let { return tm!!.networkCountryIso.uppercase(Locale.US) }
        } catch (_: Throwable) {
            // Fall through to Locale in pure unit tests or restricted contexts.
        }
        val localeIso = Locale.getDefault().country.uppercase(Locale.US)
        return if (countryCodeForIso(localeIso) != null) localeIso else "US"
    }

    fun classify(
        raw: String?,
        defaultCountryCode: String,
        context: Context? = null,
    ): ParsedNumber {
        if (raw.isNullOrBlank()) {
            return withheld(raw ?: "")
        }

        val cleanedInput = raw
            .replace(DIRECTIONAL_FORMATTING_CHARS, "")
            .trim()
            .removePrefix("tel:")
            .removePrefix("TEL:")
            .trim()

        val lower = cleanedInput.lowercase(Locale.US)
        if (lower.isEmpty() || lower in WITHHELD_SENTINELS) {
            return withheld(raw)
        }

        // Reject alphanumeric sender IDs (e.g., "VM-HDFCBK", "INFO", "1-800-FLOWERS").
        if (cleanedInput.any { it.isLetter() }) {
            return invalid(raw, "alphanumeric sender id is not dialable")
        }

        val digits = cleanedInput.filter { it.isDigit() }
        if (digits.isEmpty() || digits.all { it == '0' }) {
            return invalid(raw, "invalid phone number")
        }

        val defaultIso = regionIsoFor(defaultCountryCode)

        if (isEmergencyNumber(cleanedInput, digits, context, defaultIso)) {
            return ParsedNumber(
                raw = raw,
                e164 = null,
                countryCode = null,
                nationalNumber = digits,
                classification = DestinationClass.EMERGENCY,
                blockReason = "emergency numbers never receive automated replies",
            )
        }

        val hasExplicitInternational = cleanedInput.startsWith("+") ||
            cleanedInput.startsWith("00") ||
            cleanedInput.startsWith("011")

        // Short codes (OTP, bank, USSD, carrier services): <= 6 digits without international prefix.
        if (!hasExplicitInternational && digits.length <= 6) {
            return ParsedNumber(
                raw = raw,
                e164 = digits,
                countryCode = null,
                nationalNumber = digits,
                classification = DestinationClass.SHORT_CODE,
                blockReason = "short code or service number",
            )
        }

        val parsedProto = parseProto(cleanedInput, defaultIso)
            ?: return invalid(raw, "invalid or unparseable phone number")

        val cc = parsedProto.countryCode.toString()
        val nsn = phoneUtil.getNationalSignificantNumber(parsedProto)
        val e164WithPlus = phoneUtil.format(parsedProto, PhoneNumberUtil.PhoneNumberFormat.E164)
        val e164Digits = e164WithPlus.removePrefix("+")

        if (e164Digits.length !in 7..15) {
            return invalid(raw, "phone number length out of E.164 range")
        }

        if (!phoneUtil.isValidNumber(parsedProto)) {
            return ParsedNumber(
                raw = raw,
                e164 = null,
                countryCode = cc,
                nationalNumber = nsn,
                classification = DestinationClass.INVALID,
                blockReason = "invalid subscriber number for +$cc",
            )
        }

        if (isEmergencyNumber(e164WithPlus, nsn, context, defaultIso)) {
            return ParsedNumber(
                raw = raw,
                e164 = null,
                countryCode = cc,
                nationalNumber = nsn,
                classification = DestinationClass.EMERGENCY,
                blockReason = "emergency numbers never receive automated replies",
            )
        }

        val type = phoneUtil.getNumberType(parsedProto)
        when (type) {
            PhoneNumberUtil.PhoneNumberType.PREMIUM_RATE,
            PhoneNumberUtil.PhoneNumberType.TOLL_FREE,
            PhoneNumberUtil.PhoneNumberType.SHARED_COST,
            PhoneNumberUtil.PhoneNumberType.UAN,
            PhoneNumberUtil.PhoneNumberType.VOICEMAIL,
            PhoneNumberUtil.PhoneNumberType.PAGER -> {
                return ParsedNumber(
                    raw = raw,
                    e164 = e164Digits,
                    countryCode = cc,
                    nationalNumber = nsn,
                    classification = DestinationClass.PREMIUM_OR_SERVICE,
                    blockReason = "non-personal (${type.name.lowercase(Locale.US).replace('_', ' ')}) number",
                )
            }

            PhoneNumberUtil.PhoneNumberType.FIXED_LINE,
            PhoneNumberUtil.PhoneNumberType.MOBILE,
            PhoneNumberUtil.PhoneNumberType.FIXED_LINE_OR_MOBILE,
            PhoneNumberUtil.PhoneNumberType.PERSONAL_NUMBER,
            PhoneNumberUtil.PhoneNumberType.VOIP -> Unit

            else -> {
                return ParsedNumber(
                    raw = raw,
                    e164 = null,
                    countryCode = cc,
                    nationalNumber = nsn,
                    classification = DestinationClass.INVALID,
                    blockReason = "unsupported number type",
                )
            }
        }

        // International non-geographic service prefixes (800/808 UIFN, 870 Inmarsat, 881-883 satellite)
        if (cc in setOf("800", "808", "870", "881", "882", "883")) {
            return ParsedNumber(
                raw = raw,
                e164 = e164Digits,
                countryCode = cc,
                nationalNumber = nsn,
                classification = DestinationClass.PREMIUM_OR_SERVICE,
                blockReason = "international toll-free or satellite service number",
            )
        }

        return ParsedNumber(
            raw = raw,
            e164 = e164Digits,
            countryCode = cc,
            nationalNumber = nsn,
            classification = DestinationClass.VALID_PERSONAL,
            blockReason = null,
        )
    }

    private fun parseProto(input: String, defaultIso: String): Phonenumber.PhoneNumber? {
        val regional = try {
            phoneUtil.parse(input, defaultIso)
        } catch (_: NumberParseException) {
            null
        }
        if (regional != null && phoneUtil.isValidNumber(regional)) {
            return regional
        }

        // Tolerate human-entered trunk '0' after explicit country code (e.g. "+44 07700 900123"),
        // EXCEPT Italy (+39) where leading '0' is part of fixed-line subscriber numbers.
        val trimmed = input.trimStart()
        if (regional != null && trimmed.startsWith("+") && regional.countryCode != 39) {
            val digits = trimmed.filter { it.isDigit() }
            val ccStr = regional.countryCode.toString()
            if (digits.startsWith(ccStr) && digits.length > ccStr.length + 1 && digits[ccStr.length] == '0') {
                val stripped = "+" + ccStr + digits.substring(ccStr.length).trimStart('0')
                val retry = try {
                    phoneUtil.parse(stripped, defaultIso)
                } catch (_: NumberParseException) {
                    null
                }
                if (retry != null && phoneUtil.isValidNumber(retry)) return retry
            }
        }

        // International "00" exit prefix (when defaultIso uses e.g. "011") or bare E.164 digits
        // without '+': fall back cleanly only after regional validation failed.
        val digits = trimmed.filter { it.isDigit() }
        if (!trimmed.startsWith("+")) {
            val intlCandidate = when {
                digits.startsWith("00") && digits.length >= 10 -> "+${digits.removePrefix("00")}"
                !digits.startsWith("0") && digits.length >= 9 -> "+$digits"
                else -> null
            }
            if (intlCandidate != null) {
                try {
                    val intl = phoneUtil.parse(intlCandidate, "ZZ")
                    if (phoneUtil.isValidNumber(intl)) return intl
                } catch (_: NumberParseException) {
                    // Ignore.
                }
            }
        }
        return regional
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

    fun isEmergencyNumber(
        raw: String,
        digits: String,
        context: Context? = null,
        defaultIso: String = "US",
    ): Boolean {
        if (digits in STATIC_EMERGENCY_NUMBERS) return true
        try {
            if (shortInfo.isEmergencyNumber(raw, defaultIso) || shortInfo.isEmergencyNumber(digits, defaultIso)) {
                return true
            }
        } catch (_: Throwable) {
            // Ignore malformed inputs in ShortNumberInfo.
        }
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
        } catch (_: Throwable) {
            // Non-Android / unmocked JVM tests fall back cleanly to static + ShortNumberInfo checks.
        }
        return false
    }

    /**
     * Canonical comparison: requires exact E.164 equality whenever both numbers resolve to
     * country calling codes, preventing cross-country suffix collisions (e.g., +1 vs +44).
     */
    fun sameNumber(a: String?, b: String?, defaultCountryCode: String? = null): Boolean {
        if (a.isNullOrBlank() || b.isNullOrBlank()) return false
        val rawA = a.replace(DIRECTIONAL_FORMATTING_CHARS, "").trim()
        val rawB = b.replace(DIRECTIONAL_FORMATTING_CHARS, "").trim()
        if (rawA.any { it.isLetter() } || rawB.any { it.isLetter() }) return false

        val cleanA = rawA.filter { it.isDigit() }
        val cleanB = rawB.filter { it.isDigit() }
        if (cleanA.isEmpty() || cleanB.isEmpty()) return false
        if (cleanA == cleanB) return true

        val defaultIso = regionIsoFor(defaultCountryCode)
        val e164A = parseForCompare(rawA, cleanA, defaultIso)
        val e164B = parseForCompare(rawB, cleanB, defaultIso)

        if (e164A != null && e164B != null) {
            // Different country codes NEVER match, even with matching national digits.
            return e164A.countryCode == e164B.countryCode &&
                phoneUtil.getNationalSignificantNumber(e164A) == phoneUtil.getNationalSignificantNumber(e164B) &&
                e164A.isItalianLeadingZero == e164B.isItalianLeadingZero &&
                e164A.numberOfLeadingZeros == e164B.numberOfLeadingZeros
        }
        return false
    }

    private fun parseForCompare(raw: String, cleanDigits: String, defaultIso: String): Phonenumber.PhoneNumber? {
        val reg = try {
            phoneUtil.parse(raw, defaultIso)
        } catch (_: NumberParseException) {
            null
        }
        if (reg != null && phoneUtil.isValidNumber(reg)) return reg

        if (!raw.startsWith("+") && cleanDigits.length >= 9 && !cleanDigits.startsWith("0")) {
            try {
                val intl = phoneUtil.parse("+$cleanDigits", "ZZ")
                if (phoneUtil.isValidNumber(intl)) return intl
            } catch (_: NumberParseException) {
                // Fall through.
            }
        }
        return if (reg != null && phoneUtil.isPossibleNumber(reg)) reg else null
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
                if (sameNumber(ownE164, e164, defaultCc)) return true
            }
        } catch (_: Throwable) {
            // SecurityException on restricted SIMs is safe to ignore.
        }
        return false
    }

    /** Human-readable international formatting. */
    fun pretty(e164: String?): String {
        if (e164.isNullOrBlank()) return "Unknown"
        val clean = e164.filter { it.isDigit() }
        if (clean.length <= 6) return clean
        return try {
            val parsed = phoneUtil.parse("+$clean", "ZZ")
            phoneUtil.format(parsed, PhoneNumberUtil.PhoneNumberFormat.INTERNATIONAL)
        } catch (_: Throwable) {
            "+$clean"
        }
    }

    private fun withheld(raw: String) = ParsedNumber(
        raw = raw,
        e164 = null,
        countryCode = null,
        nationalNumber = null,
        classification = DestinationClass.WITHHELD,
        blockReason = "caller id was withheld",
    )

    private fun invalid(raw: String, reason: String) = ParsedNumber(
        raw = raw,
        e164 = null,
        countryCode = null,
        nationalNumber = null,
        classification = DestinationClass.INVALID,
        blockReason = reason,
    )
}
