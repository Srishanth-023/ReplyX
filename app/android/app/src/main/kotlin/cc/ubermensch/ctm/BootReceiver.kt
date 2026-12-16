package cc.ubermensch.ctm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.UserManager

/**
 * Restores the background machinery after a reboot, user unlock, or app update.
 * Direct-boot safe: avoids touching credential-encrypted SQLite storage before unlock.
 */
class BootReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val um = context.getSystemService(UserManager::class.java)
        if (um != null && !um.isUserUnlocked) {
            AppLog.i(TAG, "device locked during ${intent.action}; deferring until unlock")
            return
        }

        AppLog.i(TAG, "boot/unlock signal: ${intent.action}")
        Db.get(context).logHealth("boot", intent.action)

        Notifications.ensureChannels(context)
        AlarmScheduler.rescheduleAll(context)
        WatchdogService.ensureRunning(context)
    }

    companion object {
        private const val TAG = "BootReceiver"
    }
}
