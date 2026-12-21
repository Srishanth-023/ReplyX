package arm.sri.cbe

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.UserManager

/**
 * Re-evaluates scheduled dispatches and daily summaries when system time or timezone shifts,
 * offloaded cleanly from the main thread without keeping an idle service active.
 */
class TimeChangeReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action != Intent.ACTION_TIME_CHANGED && action != Intent.ACTION_TIMEZONE_CHANGED) return

        val um = context.getSystemService(UserManager::class.java)
        if (um != null && !um.isUserUnlocked) return

        val appContext = context.applicationContext
        val pending = goAsync()
        AppExecutors.io.execute {
            try {
                AppLog.i(TAG, "clock/timezone changed ($action); rescheduling alarms")
                AlarmScheduler.rescheduleAll(appContext)
                AutomationState.notifyAllSurfaces(appContext)
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        private const val TAG = "TimeChangeReceiver"
    }
}
