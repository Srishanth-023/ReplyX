package arm.sri.cbe

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.UserManager

/**
 * Restores the background machinery after a reboot, user unlock, or app update.
 * Direct-boot safe: avoids touching credential-encrypted SQLite storage before unlock.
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

        AppLog.i(TAG, "boot/unlock signal: ${intent.action}")
        Db.get(context).logHealth("boot", intent.action)

        Notifications.ensureChannels(context)
        AlarmScheduler.rescheduleAll(context)
        AutoModes.sync(context)
        WatchdogService.ensureRunning(context)
        ReplyXWidgetProvider.refreshAll(context)
    }

    companion object {
        private const val TAG = "BootReceiver"
    }
}
