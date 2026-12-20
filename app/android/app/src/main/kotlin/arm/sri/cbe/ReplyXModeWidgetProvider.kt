package arm.sri.cbe

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * Event-driven (updatePeriodMillis=0, zero background polling) home-screen widget
 * for viewing and switching the active ReplyX Mode in one tap.
 */
class ReplyXModeWidgetProvider : AppWidgetProvider() {

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action == ACTION_MODE_NEXT || action == ACTION_MODE_PREV || action == ACTION_MODE_RESET) {
            if (!WidgetAuth.isTrusted(context, intent)) {
                AppLog.w("ReplyXModeWidget", "ignored mode action without our secret")
                return
            }
            try {
                when (action) {
                    ACTION_MODE_NEXT -> ModeSwitcher.cycle(context, step = 1)
                    ACTION_MODE_PREV -> ModeSwitcher.cycle(context, step = -1)
                    else -> ModeSwitcher.setActiveMode(context, 0L)
                }
            } catch (e: Exception) {
                AppLog.e("ReplyXModeWidget", "mode action failed", e)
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
        private const val ACTION_MODE_NEXT = "arm.sri.cbe.WIDGET_MODE_NEXT"
        private const val ACTION_MODE_PREV = "arm.sri.cbe.WIDGET_MODE_PREV"
        private const val ACTION_MODE_RESET = "arm.sri.cbe.WIDGET_MODE_RESET"
        private const val REQUEST_NEXT = 0x5300_0001
        private const val REQUEST_PREV = 0x5300_0002
        private const val REQUEST_RESET = 0x5300_0003
        private const val REQUEST_OPEN = 0x5300_0004

        fun refreshAll(context: Context) {
            try {
                val mgr = AppWidgetManager.getInstance(context)
                val ids = mgr.getAppWidgetIds(ComponentName(context, ReplyXModeWidgetProvider::class.java))
                for (id in ids) {
                    updateOne(context, mgr, id)
                }
            } catch (_: Throwable) {
                // Safe no-op in unit tests or devices without widget host.
            }
        }

        private fun updateOne(context: Context, mgr: AppWidgetManager, widgetId: Int) {
            val active = ModeSwitcher.activeMode(context)
            val totalModes = ModeSwitcher.listModes(context).size
            val vmGlobalOn = Settings.bool(context, Settings.VOICEMAIL_ENABLED, false)

            val modeLabel = active?.name ?: "Normal"
            val subtitle = when {
                totalModes == 0 -> "Create a mode in ReplyX"
                active != null && vmGlobalOn ->
                    if (active.voicemailEnabled) "Voicemail on · Active mode" else "Voicemail off in mode"
                active != null -> "Active mode"
                vmGlobalOn -> "Default reply & voicemail"
                else -> "Default reply & schedules"
            }

            val views = RemoteViews(context.packageName, R.layout.replyx_mode_widget)
            views.setTextViewText(R.id.mode_widget_name, modeLabel)
            views.setTextViewText(R.id.mode_widget_subtitle, subtitle)
            views.setTextViewText(
                R.id.mode_widget_reset,
                if (active != null) "Off" else "Mode",
            )

            views.setOnClickPendingIntent(
                R.id.mode_widget_prev,
                actionPending(context, ACTION_MODE_PREV, REQUEST_PREV),
            )
            views.setOnClickPendingIntent(
                R.id.mode_widget_next,
                actionPending(context, ACTION_MODE_NEXT, REQUEST_NEXT),
            )
            views.setOnClickPendingIntent(
                R.id.mode_widget_reset,
                if (active != null) actionPending(context, ACTION_MODE_RESET, REQUEST_RESET)
                else openModesPending(context),
            )
            views.setOnClickPendingIntent(R.id.mode_widget_info, openModesPending(context))

            mgr.updateAppWidget(widgetId, views)
        }

        private fun actionPending(context: Context, action: String, code: Int): PendingIntent {
            val intent = WidgetAuth.sign(
                context,
                Intent(context, ReplyXModeWidgetProvider::class.java).setAction(action),
            )
            return PendingIntent.getBroadcast(
                context,
                code,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun openModesPending(context: Context): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra(MainActivity.EXTRA_ROUTE, "/modes")
                data = android.net.Uri.parse("replyx://nav/modes")
            }
            return PendingIntent.getActivity(
                context,
                REQUEST_OPEN,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}
