package cc.ubermensch.ctm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Offloads scheduled missed-call dispatches and bounded SMS retries to [WatchdogService].
 */
class MissedCallAlarmReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_RETRY_OUTBOX -> {
                val outboxId = intent.getLongExtra(EXTRA_OUTBOX_ID, -1L)
                if (outboxId < 0) return
                AppLog.i(TAG, "retry alarm fired for outbox $outboxId")
                WatchdogService.autoRetry(context, outboxId)
            }

            else -> {
                val callId = intent.getLongExtra(EXTRA_CALL_ID, -1L)
                if (callId < 0) return
                AppLog.i(TAG, "alarm fired for missed call $callId")
                Db.get(context).logHealth("alarm_fired", callId.toString())
                WatchdogService.dispatch(context, callId)
            }
        }
    }

    companion object {
        private const val TAG = "MissedCallAlarm"
        const val ACTION_DISPATCH = "cc.ubermensch.ctm.DISPATCH"
        const val ACTION_RETRY_OUTBOX = "cc.ubermensch.ctm.RETRY_OUTBOX"
        const val EXTRA_CALL_ID = "call_id"
        const val EXTRA_OUTBOX_ID = "outbox_id"
    }
}
