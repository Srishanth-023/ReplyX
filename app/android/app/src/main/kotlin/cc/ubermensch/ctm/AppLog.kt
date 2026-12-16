package cc.ubermensch.ctm

import android.content.Context
import android.content.pm.ApplicationInfo
import android.util.Log

/**
 * Privacy-safe logging helper: redacts phone numbers and avoids leaking message bodies
 * or personal data in release logs.
 */
object AppLog {

    @Volatile
    private var debuggable: Boolean? = null

    fun isDebug(context: Context? = null): Boolean {
        debuggable?.let { return it }
        if (context == null) return false
        val isDbg = (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        debuggable = isDbg
        return isDbg
    }

    fun redactNumber(number: String?): String {
        if (number.isNullOrBlank()) return "none"
        val digits = number.filter { it.isDigit() }
        if (digits.length <= 4) return "***"
        return "***${digits.takeLast(4)}"
    }

    fun d(tag: String, msg: String, context: Context? = null) {
        if (isDebug(context)) Log.d(tag, msg)
    }

    fun i(tag: String, msg: String) {
        Log.i(tag, msg)
    }

    fun w(tag: String, msg: String, err: Throwable? = null) {
        if (err != null) Log.w(tag, msg, err) else Log.w(tag, msg)
    }

    fun e(tag: String, msg: String, err: Throwable? = null) {
        if (err != null) Log.e(tag, msg, err) else Log.e(tag, msg)
    }
}
