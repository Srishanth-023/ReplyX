package cc.ubermensch.ctm

import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.provider.Settings as AndroidSettings

/**
 * Offloads scheduled missed-call dispatches and bounded SMS retries to [WatchdogService],
 * short-circuiting paused, disabled, or airplane-mode dispatches before starting a foreground service.
 */
class MissedCallAlarmReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_RETRY_OUTBOX -> {
                val outboxId = intent.getLongExtra(EXTRA_OUTBOX_ID, -1L)
                if (outboxId < 0) return
                val airplaneOn = AndroidSettings.Global.getInt(
                    context.contentResolver,
                    AndroidSettings.Global.AIRPLANE_MODE_ON,
                    0,
                ) != 0
                if (airplaneOn ||
                    !Settings.bool(context, Settings.AUTO_RETRY_SMS, true) ||
                    Settings.isEffectivelyPaused(context)
                ) {
                    AppLog.i(TAG, "skipping retry alarm for outbox $outboxId (paused/airplane)")
                    return
                }
                AppLog.i(TAG, "retry alarm fired for outbox $outboxId")
                WatchdogService.autoRetry(context, outboxId)
            }

            else -> {
                val callId = intent.getLongExtra(EXTRA_CALL_ID, -1L)
                if (callId < 0) return
                if (Settings.isEffectivelyPaused(context)) {
                    val pending = goAsync()
                    AppExecutors.io.execute {
                        try {
                            Db.get(context).writableDatabase.update(
                                "missed_calls",
                                ContentValues().apply {
                                    put("state", Db.STATE_CANCELLED)
                                    put("cancel_reason", "auto-reply is paused or switched off")
                                    put("explanation", "Cancelled: auto-reply is paused or switched off")
                                },
                                "id = ? AND state = ?",
                                arrayOf(callId.toString(), Db.STATE_SCHEDULED),
                            )
                        } finally {
                            pending.finish()
                        }
                    }
                    return
                }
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
