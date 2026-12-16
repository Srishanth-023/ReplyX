package cc.ubermensch.ctm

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
 * On-device delivery using the user's own WhatsApp / WhatsApp Business app:
 * opens the recipient chat with the reply pre-filled and taps Send.
 */
class WhatsAppAutomationService : AccessibilityService() {

    private val mainHandler by lazy { Handler(mainLooper) }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        Log.i(TAG, "accessibility service connected")
    }

    override fun onUnbind(intent: Intent?): Boolean {
        if (instance === this) instance = null
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onInterrupt() = Unit

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val request = pending.get() ?: return
        val pkg = event?.packageName?.toString()
        if (pkg != null && pkg !in WHATSAPP_PACKAGES) return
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

        val roots = mutableListOf<AccessibilityNodeInfo>()
        rootInActiveWindow?.let { roots.add(it) }
        try {
            windows?.forEach { win ->
                val root = win.root ?: return@forEach
                val pkg = root.packageName?.toString()
                if (pkg == null || pkg in WHATSAPP_PACKAGES) {
                    roots.add(root)
                }
            }
        } catch (_: Exception) {
            // Some OEM builds restrict AccessibilityService.windows before attach settles.
        }

        for (root in roots) {
            val pkg = root.packageName?.toString()
            if (pkg != null && pkg !in WHATSAPP_PACKAGES) continue

            val sendButton = findSendButton(root) ?: continue
            val target = clickableSelfOrParent(sendButton) ?: continue
            if (target.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
                Log.i(TAG, "tapped WhatsApp send")
                pending.compareAndSet(request, null)
                request.success = true
                request.latch.countDown()
                // Return to the previous screen shortly after the send action registers.
                postDelayed { performGlobalAction(GLOBAL_ACTION_BACK) }
                return true
            }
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
        val desc = node.contentDescription?.toString()?.trim()?.lowercase()
        if ((desc == "send" || desc == "send message") &&
            node.isEnabled &&
            clickableSelfOrParent(node) != null
        ) {
            return node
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

        fun installedPackage(context: Context): String? = WHATSAPP_PACKAGES.firstOrNull { pkg ->
            runCatching { context.packageManager.getPackageInfo(pkg, 0) }.isSuccess
        }

        fun isWhatsAppInstalled(context: Context): Boolean = installedPackage(context) != null

        /** Blocking; throws with a readable reason so the failure notification can quote it. */
        fun send(context: Context, toE164: String, body: String) {
            val waPackage = installedPackage(context)
                ?: throw IllegalStateException("WhatsApp is not installed on this phone")
            if (!isEnabled(context)) {
                throw IllegalStateException("on-device WhatsApp delivery needs the accessibility service enabled")
            }

            val keyguard = context.getSystemService(KeyguardManager::class.java)
            if (keyguard?.isKeyguardLocked == true) {
                throw IllegalStateException("screen is locked — unlock phone to send via WhatsApp")
            }

            val digits = toE164.filter { it.isDigit() }
            if (digits.length < 7) {
                throw IllegalStateException("invalid WhatsApp phone number")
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
                throw IllegalStateException("could not open WhatsApp: ${e.message}")
            }

            val completed = request.latch.await(SEND_TIMEOUT_SECONDS, TimeUnit.SECONDS)
            pending.compareAndSet(request, null)

            if (!completed || !request.success) {
                throw IllegalStateException(
                    "WhatsApp did not accept the message — ensure WhatsApp and Accessibility access are unobstructed"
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
