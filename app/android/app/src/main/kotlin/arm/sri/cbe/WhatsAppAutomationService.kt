package arm.sri.cbe

import android.accessibilityservice.AccessibilityService
import android.app.ActivityOptions
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings as AndroidSettings
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/**
 * Optional on-device UI automation for WhatsApp / WhatsApp Business:
 * opens the recipient chat with the reply pre-filled and taps Send.
 *
 * Scoped strictly to [WHATSAPP_PACKAGES] and only active when user selects [Settings.WA_MODE_DEVICE].
 * Users can turn this service off anytime via [disableAccessibility] (`disableSelf()`).
 */
class WhatsAppAutomationService : AccessibilityService() {

    class UnavailableException(
        message: String,
        val definitivePreSend: Boolean = true,
    ) : IllegalStateException(message)

    private val mainHandler by lazy { Handler(mainLooper) }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        Log.i(TAG, "accessibility service connected")
        ReplyXTileService.requestRefresh(this)
    }

    override fun onUnbind(intent: Intent?): Boolean {
        releaseResources()
        ReplyXTileService.requestRefresh(this)
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        releaseResources()
        super.onDestroy()
    }

    override fun onInterrupt() {
        pending.set(null)
    }

    private fun releaseResources() {
        if (instance === this) instance = null
        mainHandler.removeCallbacksAndMessages(null)
        pending.getAndSet(null)?.latch?.countDown()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val request = pending.get() ?: return
        if (Settings.str(this, Settings.WHATSAPP_MODE, Settings.WA_MODE_LOCAL) != Settings.WA_MODE_DEVICE) {
            return
        }
        val pkg = event?.packageName?.toString()
        if (pkg == null || pkg !in WHATSAPP_PACKAGES) return
        tryClickSend(request)
    }

    internal fun scheduleScan(request: Request, attempt: Int = 0) {
        if (pending.get() !== request || request.success) return
        mainHandler.postDelayed({
            if (pending.get() !== request || request.success) return@postDelayed
            if (!tryClickSend(request) && attempt < SCAN_MAX_ATTEMPTS) {
                scheduleScan(request, attempt + 1)
            }
        }, SCAN_INTERVAL_MS)
    }

    @Synchronized
    private fun tryClickSend(request: Request): Boolean {
        if (pending.get() !== request || request.success) return false

        val root = rootInActiveWindow ?: return false
        val pkg = root.packageName?.toString()
        if (pkg == null || pkg !in WHATSAPP_PACKAGES) return false

        val sendButton = findSendButton(root) ?: return false
        val target = clickableSelfOrParent(sendButton) ?: return false
        if (target.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
            Log.i(TAG, "tapped WhatsApp send")
            pending.compareAndSet(request, null)
            request.success = true
            request.latch.countDown()
            // Return to the previous screen shortly after the send action registers.
            postDelayed { performGlobalAction(GLOBAL_ACTION_BACK) }
            return true
        }
        return false
    }

    /** WhatsApp's send button keeps a stable view id across locales, with a description fallback. */
    private fun findSendButton(root: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        for (id in SEND_VIEW_IDS) {
            val nodes = root.findAccessibilityNodeInfosByViewId(id)
            val match = nodes?.firstOrNull { node ->
                node.isEnabled && clickableSelfOrParent(node) != null
            }
            if (match != null) return match
        }
        return findByDescription(root)
    }

    private fun clickableSelfOrParent(node: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        var current: AccessibilityNodeInfo? = node
        var depth = 0
        while (current != null && depth < 3) {
            if (current.isClickable && current.isEnabled) return current
            current = current.parent
            depth++
        }
        return null
    }

    private fun findByDescription(node: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        val rawDesc = node.contentDescription
        if (rawDesc != null && node.isEnabled) {
            val desc = rawDesc.toString().trim()
            if ((desc.equals("send", ignoreCase = true) ||
                    desc.equals("send message", ignoreCase = true)) &&
                clickableSelfOrParent(node) != null
            ) {
                return node
            }
        }
        for (i in 0 until node.childCount) {
            val child = node.getChild(i) ?: continue
            val match = findByDescription(child)
            if (match != null) return match
        }
        return null
    }

    private fun postDelayed(block: () -> Unit) {
        mainHandler.postDelayed(block, 700)
    }

    companion object {
        private const val TAG = "WhatsAppAutomation"
        private const val SEND_TIMEOUT_SECONDS = 20L
        private const val SCAN_INTERVAL_MS = 350L
        private const val SCAN_MAX_ATTEMPTS = 45

        private val WHATSAPP_PACKAGES = setOf("com.whatsapp", "com.whatsapp.w4b")
        private val SEND_VIEW_IDS = listOf(
            "com.whatsapp:id/send",
            "com.whatsapp.w4b:id/send",
        )

        @Volatile
        private var instance: WhatsAppAutomationService? = null

        private val pending = AtomicReference<Request?>(null)

        internal class Request {
            val latch = CountDownLatch(1)
            @Volatile var success = false
        }

        fun isEnabled(context: Context): Boolean {
            val expected = "${context.packageName}/${WhatsAppAutomationService::class.java.name}"
            val enabled = AndroidSettings.Secure.getString(
                context.contentResolver,
                AndroidSettings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
            ).orEmpty()
            return enabled.split(':').any { it.equals(expected, ignoreCase = true) }
        }

        /**
         * Explicitly disables this AccessibilityService via Android's [disableSelf] API so users
         * can immediately restore Google Pay / banking compatibility without hunting in system menus.
         * Returns true if the active service instance disabled itself cleanly.
         */
        fun disableAccessibility(context: Context): Boolean {
            pending.getAndSet(null)?.latch?.countDown()
            val service = instance
            if (service != null) {
                return try {
                    service.disableSelf()
                    instance = null
                    ReplyXTileService.requestRefresh(context)
                    Log.i(TAG, "accessibility service disabled cleanly via disableSelf()")
                    true
                } catch (e: Exception) {
                    Log.w(TAG, "disableSelf failed", e)
                    false
                }
            }
            ReplyXTileService.requestRefresh(context)
            return !isEnabled(context)
        }

        fun installedPackage(context: Context): String? = WHATSAPP_PACKAGES.firstOrNull { pkg ->
            runCatching { context.packageManager.getPackageInfo(pkg, 0) }.isSuccess
        }

        fun isWhatsAppInstalled(context: Context): Boolean = installedPackage(context) != null

        /** Blocking; throws [UnavailableException] distinguishing definitive vs ambiguous failures. */
        fun send(context: Context, toE164: String, body: String) {
            val waPackage = installedPackage(context)
                ?: throw UnavailableException("WhatsApp is not installed on this phone", definitivePreSend = true)
            if (!isEnabled(context)) {
                throw UnavailableException("on-device WhatsApp delivery needs the accessibility service enabled", definitivePreSend = true)
            }

            val keyguard = context.getSystemService(KeyguardManager::class.java)
            if (keyguard?.isKeyguardLocked == true) {
                throw UnavailableException("screen is locked — unlock phone to send via WhatsApp", definitivePreSend = true)
            }

            val digits = toE164.filter { it.isDigit() }
            if (digits.length < 7) {
                throw UnavailableException("invalid WhatsApp phone number", definitivePreSend = true)
            }

            val encodedText = Uri.encode(body)
            val nativeIntent = Intent(
                Intent.ACTION_VIEW,
                Uri.parse("whatsapp://send?phone=$digits&text=$encodedText"),
            ).apply {
                setPackage(waPackage)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val intent = if (context.packageManager.resolveActivity(nativeIntent, 0) != null) {
                nativeIntent
            } else {
                Intent(
                    Intent.ACTION_VIEW,
                    Uri.parse("https://api.whatsapp.com/send?phone=$digits&text=$encodedText"),
                ).apply {
                    setPackage(waPackage)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                }
            }

            // Brief pause so InCallUI finishes closing if a call just disconnected/auto-cut.
            try {
                Thread.sleep(350)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }

            val request = Request()
            pending.set(request)

            val service = instance
            val launcherContext: Context = service ?: context.applicationContext
            service?.scheduleScan(request)

            try {
                launchActivity(launcherContext, intent)
            } catch (e: Exception) {
                pending.compareAndSet(request, null)
                throw UnavailableException("could not open WhatsApp: ${e.message}", definitivePreSend = true)
            }

            val completed = request.latch.await(SEND_TIMEOUT_SECONDS, TimeUnit.SECONDS)
            pending.compareAndSet(request, null)

            if (!completed || !request.success) {
                throw UnavailableException(
                    "WhatsApp did not accept the message — ensure WhatsApp and Accessibility access are unobstructed",
                    definitivePreSend = false,
                )
            }
        }

        private fun launchActivity(launcherContext: Context, intent: Intent) {
            if (Looper.myLooper() == Looper.getMainLooper()) {
                startWithBalOptions(launcherContext, intent)
                return
            }
            val mainLatch = CountDownLatch(1)
            val launchError = AtomicReference<Exception?>(null)
            Handler(Looper.getMainLooper()).post {
                try {
                    startWithBalOptions(launcherContext, intent)
                } catch (e: Exception) {
                    launchError.set(e)
                } finally {
                    mainLatch.countDown()
                }
            }
            mainLatch.await(3, TimeUnit.SECONDS)
            launchError.get()?.let { throw it }
        }

        private fun startWithBalOptions(launcherContext: Context, intent: Intent) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val options = ActivityOptions.makeBasic()
                    .setPendingIntentBackgroundActivityStartMode(
                        ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
                    )
                    .toBundle()
                runCatching { launcherContext.startActivity(intent, options) }
                    .getOrElse { launcherContext.startActivity(intent) }
            } else {
                launcherContext.startActivity(intent)
            }
        }

        /** Deep link to the system page where the service is switched on. */
        fun settingsIntent(): Intent =
            Intent(AndroidSettings.ACTION_ACCESSIBILITY_SETTINGS)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
}
