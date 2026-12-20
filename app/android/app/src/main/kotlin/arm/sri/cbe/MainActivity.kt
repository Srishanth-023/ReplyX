package arm.sri.cbe

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private var channel: MethodChannel? = null
    private var api: NativeApi? = null
    private var pendingRoute: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Call history and contacts are on screen: block screenshots, screen recording and
        // the recents thumbnail. Remove this line if you want screenshots back.
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
        CallState.syncFromTelephony(this)
        Notifications.ensureChannels(this)
        AlarmScheduler.rescheduleAll(this)
        if (Settings.bool(this, Settings.MASTER_ENABLED, true)) {
            WatchdogService.ensureRunning(this)
        }
        pendingRoute = sanitizeRoute(intent?.getStringExtra(EXTRA_ROUTE))
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val route = sanitizeRoute(intent.getStringExtra(EXTRA_ROUTE)) ?: return
        channel?.invokeMethod("navigate", route) ?: run { pendingRoute = route }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val nativeApi = NativeApi(applicationContext) { this }
        api = nativeApi
        val methodChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NativeApi.CHANNEL,
        )
        channel = methodChannel

        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeInitialRoute" -> {
                    result.success(pendingRoute)
                    pendingRoute = null
                }
                else -> nativeApi.handle(call, result)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != PERMISSION_REQUEST_CODE) return
        channel?.invokeMethod("permissionsChanged", null)
    }

    override fun onResume() {
        super.onResume()
        channel?.invokeMethod("permissionsChanged", null)
    }

    override fun onDestroy() {
        VoicemailAudio.shutdownPreviewTts()
        channel?.setMethodCallHandler(null)
        channel = null
        api?.shutdown()
        api = null
        super.onDestroy()
    }

    override fun onPause() {
        VoicemailAudio.shutdownPreviewTts()
        super.onPause()
    }

    companion object {
        const val EXTRA_ROUTE = "route"
        const val PERMISSION_REQUEST_CODE = 4201

        internal fun sanitizeRoute(raw: String?): String? {
            if (raw.isNullOrBlank()) return null
            val trimmed = raw.trim()
            if (trimmed == "/log" ||
                trimmed == "/log?callbacks=1" ||
                trimmed == "/voicemail" ||
                trimmed == "/modes" ||
                trimmed == "/guide"
            ) return trimmed
            if (Regex("^/log\\?day=\\d{1,16}$").matches(trimmed)) return trimmed
            if (Regex("^/log/outbox/\\d{1,12}$").matches(trimmed)) return trimmed
            return null
        }
    }
}
