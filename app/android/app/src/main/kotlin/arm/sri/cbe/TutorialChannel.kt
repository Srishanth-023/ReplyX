package arm.sri.cbe

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * Narrowly scoped SharedPreferences store for ReplyX tutorial progress.
 *
 * Strictly isolated from production settings (`autoreply.db`), missed-call history,
 * rules, alarms, SMS dispatch, and WhatsApp sessions.
 */
class TutorialChannel(context: Context) : MethodChannel.MethodCallHandler {

    private val appContext = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private var channel: MethodChannel? = null

    fun register(messenger: BinaryMessenger) {
        val ch = MethodChannel(messenger, CHANNEL_NAME)
        ch.setMethodCallHandler(this)
        channel = ch
    }

    fun unregister() {
        channel?.setMethodCallHandler(null)
        channel = null
        main.removeCallbacksAndMessages(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "loadProgress" -> {
                AppExecutors.ui.execute {
                    val payload = loadRaw(appContext)
                    main.post { result.success(payload) }
                }
            }
            "saveProgress" -> {
                val raw = call.argument<String>("json")
                if (raw.isNullOrBlank()) {
                    result.error("invalid_input", "Missing tutorial progress JSON", null)
                    return
                }
                AppExecutors.ui.execute {
                    val saved = saveRaw(appContext, raw)
                    main.post { result.success(saved) }
                }
            }
            "resetProgress" -> {
                AppExecutors.ui.execute {
                    val reset = resetRaw(appContext)
                    main.post { result.success(reset) }
                }
            }
            else -> result.notImplemented()
        }
    }

    companion object {
        const val CHANNEL_NAME = "replyx/tutorial"
        private const val PREFS_NAME = "replyx_tutorial_prefs"
        private const val KEY_PROGRESS_JSON = "progress_json"

        fun loadRaw(context: Context): String {
            val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val stored = prefs.getString(KEY_PROGRESS_JSON, null)
            return if (stored.isNullOrBlank()) {
                JSONObject().put("initialized", false).toString()
            } else {
                stored
            }
        }

        fun saveRaw(context: Context, rawJson: String): Boolean {
            return try {
                val obj = JSONObject(rawJson)
                obj.put("initialized", true)
                context.applicationContext
                    .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putString(KEY_PROGRESS_JSON, obj.toString())
                    .apply()
                true
            } catch (_: Exception) {
                false
            }
        }

        fun resetRaw(context: Context): Boolean {
            context.applicationContext
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .remove(KEY_PROGRESS_JSON)
                .apply()
            return true
        }
    }
}
