package arm.sri.cbe

import android.content.Context
import android.util.Log
import go.Seq
import org.json.JSONObject
import wanative.Wanative
import java.io.File

/**
 * On-device WhatsApp Linked Devices client powered by embedded whatsmeow (wanative.aar).
 *
 * Connects directly from this phone to WhatsApp servers over encrypted WebSockets with no
 * external bridge server, so replies send silently in the background even while the phone
 * screen is off or WhatsApp has a fingerprint/biometric lock enabled.
 */
object LocalWhatsAppClient {

    private const val TAG = "LocalWhatsAppClient"
    private const val DB_FILENAME = "whatsapp_device.db"

    @Volatile
    private var seqContextSet = false

    class LocalWhatsAppError(message: String, val code: String) : Exception(message)

    private fun dbPath(context: Context): String =
        File(context.applicationContext.filesDir, DB_FILENAME).absolutePath

    private fun ensureSeq(context: Context) {
        if (!seqContextSet) {
            synchronized(this) {
                if (!seqContextSet) {
                    Seq.setContext(context.applicationContext)
                    seqContextSet = true
                }
            }
        }
    }

    fun isLinked(context: Context): Boolean = try {
        status(context).optBoolean("linked", false)
    } catch (_: Throwable) {
        false
    }

    fun status(context: Context): JSONObject {
        return try {
            ensureSeq(context)
            val raw = Wanative.statusJson(dbPath(context))
            if (raw.isNullOrBlank()) emptyStatus() else JSONObject(raw)
        } catch (t: Throwable) {
            if (t is UnsatisfiedLinkError || t is NoClassDefFoundError) {
                // Native JNI library is absent when running Robolectric unit tests on desktop JVM.
                emptyStatus()
            } else {
                Log.w(TAG, "status check failed", t)
                emptyStatus(lastError = t.message.orEmpty())
            }
        }
    }

    fun startPairing(context: Context, rawPhone: String): String {
        ensureSeq(context)
        val parsed = PhoneNumbers.classify(rawPhone, Settings.countryCode(context), null)
        val digits = parsed.e164
            ?: rawPhone.filter { it.isDigit() }.takeIf { it.length >= 7 }
            ?: throw LocalWhatsAppError(
                parsed.blockReason ?: "Enter a valid phone number with country code",
                "invalid_phone",
            )
        return try {
            Wanative.startPairing(dbPath(context), digits)
        } catch (e: Exception) {
            throw translateError(e, "pairing_failed")
        }
    }

    fun reconnect(context: Context): JSONObject {
        ensureSeq(context)
        try {
            Wanative.ensureConnected(dbPath(context))
        } catch (e: Exception) {
            throw translateError(e, "connect_failed")
        }
        return status(context)
    }

    fun sendWhatsApp(context: Context, toE164: String, text: String): String? {
        ensureSeq(context)
        return try {
            Wanative.send(dbPath(context), toE164, text).takeIf { it.isNotBlank() }
        } catch (e: Exception) {
            throw translateError(e, "send_failed")
        }
    }

    fun logout(context: Context) {
        try {
            ensureSeq(context)
            Wanative.logout(dbPath(context))
        } catch (t: Throwable) {
            if (t is UnsatisfiedLinkError || t is NoClassDefFoundError) return
            throw translateError(t as? Exception ?: Exception(t), "logout_failed")
        }
    }

    private fun emptyStatus(lastError: String = ""): JSONObject = JSONObject()
        .put("linked", false)
        .put("connected", false)
        .put("status", "none")
        .put("jid", "")
        .put("lastError", lastError)

    private fun translateError(e: Exception, fallbackCode: String): LocalWhatsAppError {
        val raw = e.message.orEmpty()
        return when {
            raw.startsWith("not_linked:") -> LocalWhatsAppError(
                "WhatsApp is not linked yet — open ReplyX › WhatsApp delivery to pair",
                "not_linked",
            )
            raw.startsWith("not_on_whatsapp:") -> LocalWhatsAppError(
                "That number is not on WhatsApp",
                "not_on_whatsapp",
            )
            raw.contains("timed out", ignoreCase = true) -> LocalWhatsAppError(
                "Could not reach WhatsApp — check mobile data or Wi-Fi",
                "timeout",
            )
            else -> LocalWhatsAppError(
                raw.ifBlank { "On-device WhatsApp error" },
                fallbackCode,
            )
        }
    }
}
