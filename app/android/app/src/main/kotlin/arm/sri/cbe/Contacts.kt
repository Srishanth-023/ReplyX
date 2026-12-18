package arm.sri.cbe

import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.ContactsContract

/** Resolves a number to a contact name, and lists phone contacts for Favorites selection. */
object Contacts {

    private const val TAG = "Contacts"

    data class PhoneContact(
        val name: String,
        val e164: String,
        val pretty: String,
    )

    fun hasReadPermission(context: Context): Boolean =
        context.checkSelfPermission(android.Manifest.permission.READ_CONTACTS) ==
            PackageManager.PERMISSION_GRANTED

    fun displayName(context: Context, e164: String?): String? {
        if (e164.isNullOrBlank() || !hasReadPermission(context)) return null
        return try {
            val uri = Uri.withAppendedPath(
                ContactsContract.PhoneLookup.CONTENT_FILTER_URI,
                Uri.encode("+$e164"),
            )
            context.contentResolver.query(
                uri,
                arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME),
                null, null, null,
            )?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
        } catch (e: Exception) {
            AppLog.w(TAG, "contact lookup failed", e)
            null
        }
    }

    fun isKnown(context: Context, e164: String?): Boolean = displayName(context, e164) != null

    /** Lists personal phone numbers from Android Contacts, normalized to E.164 and deduplicated. */
    fun listPhoneContacts(context: Context, query: String? = null, limit: Int = 1500): List<PhoneContact> {
        if (!hasReadPermission(context)) return emptyList()
        val cc = Settings.countryCode(context)
        val filter = query?.trim()?.lowercase().orEmpty()
        val out = mutableListOf<PhoneContact>()
        val seenE164 = HashSet<String>()

        try {
            val projection = arrayOf(
                ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                ContactsContract.CommonDataKinds.Phone.NUMBER,
            )
            context.contentResolver.query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                projection,
                null,
                null,
                "${ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME} COLLATE NOCASE ASC",
            )?.use { c ->
                val nameIdx = c.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
                val numIdx = c.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                while (c.moveToNext() && out.size < limit) {
                    val rawName = if (nameIdx >= 0) c.getString(nameIdx)?.trim().orEmpty() else ""
                    val rawNum = if (numIdx >= 0) c.getString(numIdx)?.trim().orEmpty() else ""
                    if (rawNum.isEmpty()) continue

                    // Skip per-row TelephonyManager Binder IPC; libphonenumber + static emergency table handles batch checks cleanly.
                    val parsed = PhoneNumbers.classify(rawNum, cc, null)
                    val e164 = if (parsed.isReplyAllowed) parsed.e164 else null
                    if (e164 == null || !seenE164.add(e164)) continue

                    val name = rawName.ifEmpty { PhoneNumbers.pretty(e164) }
                    val pretty = PhoneNumbers.pretty(e164)
                    if (filter.isNotEmpty()) {
                        val matches = name.lowercase().contains(filter) ||
                            e164.contains(filter) ||
                            pretty.lowercase().contains(filter)
                        if (!matches) continue
                    }
                    out.add(PhoneContact(name = name, e164 = e164, pretty = pretty))
                }
            }
        } catch (e: Exception) {
            AppLog.w(TAG, "listing contacts failed", e)
        }
        return out
    }
}
