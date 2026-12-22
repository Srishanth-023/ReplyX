package arm.sri.cbe

import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.UserManager
import android.provider.Settings as AndroidSettings

/**
 * Offloads scheduled missed-call dispatches and bounded SMS retries to [WatchdogService],
 * short-circuiting paused, disabled, or airplane-mode dispatches off the main thread.
 */
class MissedCallAlarmReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val um = context.getSystemService(UserManager::class.java)
        if (um != null && !um.isUserUnlocked) return

        val action = intent.action
        val outboxId = intent.getLongExtra(EXTRA_OUTBOX_ID, -1L)
        val callId = intent.getLongExtra(EXTRA_CALL_ID, -1L)
        val appContext = context.applicationContext

        val pending = goAsync()
        AppExecutors.io.execute {
            try {
                when (action) {
                    ACTION_RETRY_OUTBOX -> {
                        if (outboxId < 0) return@execute
                        val airplaneOn = AndroidSettings.Global.getInt(
                            appContext.contentResolver,
                            AndroidSettings.Global.AIRPLANE_MODE_ON,
                            0,
                        ) != 0
                        if (airplaneOn ||
                            !Settings.bool(appContext, Settings.AUTO_RETRY_SMS, true) ||
                            Settings.isEffectivelyPaused(appContext)
                        ) {
                            AppLog.i(TAG, "skipping retry alarm for outbox $outboxId (paused/airplane)")
                            return@execute
                        }
                        AppLog.i(TAG, "retry alarm fired for outbox $outboxId")
                        WatchdogService.autoRetry(appContext, outboxId)
                    }

                    else -> {
                        if (callId < 0) return@execute
                        if (Settings.isEffectivelyPaused(appContext)) {
                            Db.get(appContext).writableDatabase.update(
                                "missed_calls",
                                ContentValues().apply {
                                    put("state", Db.STATE_CANCELLED)
                                    put("cancel_reason", "auto-reply is paused or switched off")
                                    put("explanation", "Cancelled: auto-reply is paused or switched off")
                                },
                                "id = ? AND state = ?",
                                arrayOf(callId.toString(), Db.STATE_SCHEDULED),
                            )
                            return@execute
                        }
                        AppLog.i(TAG, "alarm fired for missed call $callId")
                        Db.get(appContext).logHealth("alarm_fired", callId.toString())
                        WatchdogService.dispatch(appContext, callId)
                    }
                }
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        private const val TAG = "MissedCallAlarm"
        const val ACTION_DISPATCH = "arm.sri.cbe.DISPATCH"
        const val ACTION_RETRY_OUTBOX = "arm.sri.cbe.RETRY_OUTBOX"
        const val EXTRA_CALL_ID = "call_id"
        const val EXTRA_OUTBOX_ID = "outbox_id"
    }
}
