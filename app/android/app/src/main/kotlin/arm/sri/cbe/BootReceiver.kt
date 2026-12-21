package arm.sri.cbe

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.UserManager

/**
 * Restores scheduled alarms after reboot, user unlock, or app update without starting
 * an idle foreground service. Direct-boot safe: avoids credential-encrypted storage pre-unlock.
 */
class BootReceiver : BroadcastReceiver() {

    private val allowedActions = setOf(
        Intent.ACTION_BOOT_COMPLETED,
        Intent.ACTION_LOCKED_BOOT_COMPLETED,
        Intent.ACTION_USER_UNLOCKED,
        Intent.ACTION_MY_PACKAGE_REPLACED,
        "android.intent.action.QUICKBOOT_POWERON",
        "com.htc.intent.action.QUICKBOOT_POWERON",
    )

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action !in allowedActions) return

        val um = context.getSystemService(UserManager::class.java)
        if (um != null && !um.isUserUnlocked) {
            AppLog.i(TAG, "device locked during ${intent.action}; deferring until unlock")
            return
        }

        val appContext = context.applicationContext
        val actionName = intent.action
        val pending = goAsync()
        AppExecutors.io.execute {
            try {
                AppLog.i(TAG, "boot/unlock signal: $actionName")
                Db.get(appContext).logHealth("boot", actionName)
                Notifications.ensureChannels(appContext)
                AlarmScheduler.rescheduleAll(appContext)
                AutoModes.sync(appContext)
                ReplyXWidgetProvider.refreshAll(appContext)
                ReplyXModeWidgetProvider.refreshAll(appContext)
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        private const val TAG = "BootReceiver"
    }
}
