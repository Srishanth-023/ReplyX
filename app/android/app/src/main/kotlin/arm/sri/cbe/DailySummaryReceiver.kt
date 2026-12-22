package arm.sri.cbe

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.UserManager

/**
 * The one notification a day the user asked for. Posts the day's tally and re-arms itself
 * for tomorrow; tapping it opens the Log filtered to that day.
 */
class DailySummaryReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val um = context.getSystemService(UserManager::class.java)
        if (um != null && !um.isUserUnlocked) return

        val appContext = context.applicationContext
        val pending = goAsync()
        AppExecutors.io.execute {
            try {
                // Re-arm first, so a crash in the summary text does not silently end the series.
                AlarmScheduler.scheduleDailySummary(appContext)

                if (!Settings.bool(appContext, Settings.DAILY_SUMMARY_ENABLED, true)) return@execute

                val dayStart = Stats.startOfToday()
                val counts = Stats.today(appContext)

                // Nothing happened: staying quiet is better than a daily "0 of everything".
                if (counts.missed == 0 && counts.sent == 0 && counts.failed == 0) return@execute

                val title = "Today: ${plural(counts.missed, "missed call")}"
                val body = buildString {
                    append(plural(counts.sent, "auto-reply", "auto-replies"))
                    append(" sent")
                    if (counts.failed > 0) append(" · ${counts.failed} failed")
                    if (counts.cancelled > 0) append(" · ${counts.cancelled} cancelled")
                    if (counts.skipped > 0) append(" · ${counts.skipped} skipped")
                }

                Notifications.dailySummary(appContext, title, body, dayStart)
            } catch (e: Exception) {
                AppLog.w("DailySummaryReceiver", "daily summary failed: ${e.javaClass.simpleName}")
            } finally {
                pending.finish()
            }
        }
    }

    private fun plural(n: Int, singular: String, plural: String = "${singular}s"): String =
        if (n == 1) "1 $singular" else "$n $plural"
}
