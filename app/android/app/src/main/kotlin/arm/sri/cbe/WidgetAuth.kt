package arm.sri.cbe

import android.content.Context
import android.content.Intent
import java.security.SecureRandom
import java.util.Base64

/**
 * Widget providers must stay exported for launchers, so any app could send them our toggle
 * actions. Our own PendingIntents carry a per-install secret that other apps cannot read.
 */
object WidgetAuth {
    private const val PREFS = "widget_auth"
    private const val KEY = "secret"
    const val EXTRA = "arm.sri.cbe.WIDGET_AUTH"

    private fun secret(context: Context): String {
        val p = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        p.getString(KEY, null)?.let { return it }
        val fresh = ByteArray(24).also { SecureRandom().nextBytes(it) }
            .let { Base64.getUrlEncoder().withoutPadding().encodeToString(it) }
        p.edit().putString(KEY, fresh).apply()
        return fresh
    }

    fun sign(context: Context, intent: Intent): Intent = intent.putExtra(EXTRA, secret(context))

    fun isTrusted(context: Context, intent: Intent): Boolean =
        intent.getStringExtra(EXTRA) == secret(context)
}
