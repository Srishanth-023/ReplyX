package arm.sri.cbe

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * Battery-free (event-driven, updatePeriodMillis=0) home-screen widget showing ReplyX status
 * and providing a 1-tap active/pause toggle.
 */
class ReplyXWidgetProvider : AppWidgetProvider() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_WIDGET_TOGGLE) {
            if (!WidgetAuth.isTrusted(context, intent)) {
                AppLog.w(TAG, "ignored widget toggle without our secret")
                return
            }
            try {
                val now = System.currentTimeMillis()
                val db = Db.get(context)
                if (Settings.isEffectivelyPaused(context, now)) {
                    db.setSetting(Settings.MASTER_ENABLED, "1")
                    db.setSetting(Settings.PAUSE_UNTIL, "0")
                    AlarmScheduler.rescheduleAll(context)
                } else {
                    db.setSetting(Settings.PAUSE_UNTIL, (now + 60 * 60 * 1000L).toString())
                    AlarmScheduler.cancelPendingDispatches(context)
                }
                WatchdogService.requestTileRefresh(context)
                ModeSwitcher.requestModeTileRefresh(context)
                ReplyXModeWidgetProvider.refreshAll(context)
            } catch (e: Exception) {
                AppLog.e(TAG, "widget toggle failed", e)
            }
            refreshAll(context)
            return
        }
        super.onReceive(context, intent)
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            updateOne(context, appWidgetManager, id)
        }
    }

    companion object {
        private const val TAG = "ReplyXWidget"
        private const val ACTION_WIDGET_TOGGLE = "arm.sri.cbe.WIDGET_TOGGLE"
        private const val REQUEST_WIDGET_TOGGLE = 0x5200_0001
        private const val REQUEST_WIDGET_OPEN = 0x5200_0002

        fun refreshAll(context: Context) {
            try {
                val mgr = AppWidgetManager.getInstance(context)
                val ids = mgr.getAppWidgetIds(ComponentName(context, ReplyXWidgetProvider::class.java))
                for (id in ids) {
                    updateOne(context, mgr, id)
                }
            } catch (_: Throwable) {
                // Safe no-op in tests or devices without widget host.
            }
        }

        private fun updateOne(context: Context, mgr: AppWidgetManager, widgetId: Int) {
            val paused = Settings.isEffectivelyPaused(context)
            val today = Stats.today(context)
            val activeMode = ModeSwitcher.activeMode(context)

            val views = RemoteViews(context.packageName, R.layout.replyx_widget)
            val statusText = when {
                paused -> "Paused"
                activeMode != null -> "Active · ${activeMode.name}"
                else -> "Active"
            }
            views.setTextViewText(R.id.widget_status, statusText)
            views.setTextViewText(
                R.id.widget_summary,
                "${today.missed} missed · ${today.sent} sent today",
            )
            views.setTextViewText(R.id.widget_toggle, if (paused) "Resume" else "Pause 1h")

            val toggleIntent = WidgetAuth.sign(
                context,
                Intent(context, ReplyXWidgetProvider::class.java).setAction(ACTION_WIDGET_TOGGLE),
            )
            val togglePending = PendingIntent.getBroadcast(
                context,
                REQUEST_WIDGET_TOGGLE,
                toggleIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_toggle, togglePending)

            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openPending = PendingIntent.getActivity(
                context,
                REQUEST_WIDGET_OPEN,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, openPending)

            mgr.updateAppWidget(widgetId, views)
        }
    }
}
