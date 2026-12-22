package arm.sri.cbe

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.os.UserManager
import android.view.View
import android.widget.RemoteViews

/**
 * Event-driven (updatePeriodMillis=0), adaptive Android home-screen widget providing
 * independent auto-reply enable/disable, 1-hour pause/resume, direct mode switching,
 * and accurate operational status without launching the Flutter UI for routine controls.
 */
class ReplyXWidgetProvider : AppWidgetProvider() {

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action == ACTION_TOGGLE_AUTOMATION ||
            action == ACTION_PAUSE_1H ||
            action == ACTION_MODE_NEXT ||
            action == ACTION_MODE_PREV ||
            action == ACTION_MODE_RESET ||
            action == ACTION_SELECT_MODE
        ) {
            if (!WidgetAuth.isTrusted(context, intent)) {
                AppLog.w(TAG, "ignored untrusted widget action: $action")
                return
            }
            val appContext = context.applicationContext
            val modeId = intent.getLongExtra(EXTRA_MODE_ID, 0L)
            val pending = goAsync()
            AppExecutors.io.execute {
                try {
                    val result = when (action) {
                        ACTION_TOGGLE_AUTOMATION -> AutomationState.toggleEnableDisable(appContext)
                        ACTION_PAUSE_1H -> {
                            val current = AutomationState.evaluate(appContext)
                            if (current.isEffectivelyPaused) {
                                AutomationState.resumeNow(appContext)
                            } else {
                                AutomationState.pauseForOneHour(appContext)
                            }
                        }
                        ACTION_MODE_NEXT -> AutomationState.cycleMode(appContext, step = 1)
                        ACTION_MODE_PREV -> AutomationState.cycleMode(appContext, step = -1)
                        ACTION_MODE_RESET -> AutomationState.selectMode(appContext, 0L)
                        ACTION_SELECT_MODE -> AutomationState.selectMode(appContext, modeId)
                        else -> null
                    }
                    if (result != null && !result.ok && result.reason == "permissions_missing") {
                        openRouteDirectly(appContext, "/permissions")
                    }
                } catch (e: Exception) {
                    AppLog.e(TAG, "widget action failed: $action", e)
                } finally {
                    pending.finish()
                }
            }
            return
        }
        super.onReceive(context, intent)
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        val um = context.getSystemService(UserManager::class.java)
        if (um != null && !um.isUserUnlocked) return
        val snap = AutomationState.evaluate(context)
        for (id in appWidgetIds) {
            updateOne(context, appWidgetManager, id, snap)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        val um = context.getSystemService(UserManager::class.java)
        if (um != null && !um.isUserUnlocked) return
        updateOne(context, appWidgetManager, appWidgetId, AutomationState.evaluate(context), newOptions)
    }

    companion object {
        private const val TAG = "ReplyXWidget"
        private const val ACTION_TOGGLE_AUTOMATION = "arm.sri.cbe.WIDGET_TOGGLE_AUTOMATION"
        private const val ACTION_PAUSE_1H = "arm.sri.cbe.WIDGET_PAUSE_1H"
        private const val ACTION_MODE_NEXT = "arm.sri.cbe.WIDGET_MAIN_MODE_NEXT"
        private const val ACTION_MODE_PREV = "arm.sri.cbe.WIDGET_MAIN_MODE_PREV"
        private const val ACTION_MODE_RESET = "arm.sri.cbe.WIDGET_MAIN_MODE_RESET"
        private const val ACTION_SELECT_MODE = "arm.sri.cbe.WIDGET_MAIN_SELECT_MODE"
        private const val EXTRA_MODE_ID = "mode_id"

        private const val REQUEST_TOGGLE = 0x5200_0001
        private const val REQUEST_PAUSE_1H = 0x5200_0002
        private const val REQUEST_MODE_NEXT = 0x5200_0003
        private const val REQUEST_MODE_PREV = 0x5200_0004
        private const val REQUEST_MODE_RESET = 0x5200_0005
        private const val REQUEST_SELECT_BASE = 0x5200_0100
        private const val REQUEST_ROUTE_BASE = 0x5200_0200

        internal enum class WidgetSize { COMPACT, MEDIUM, EXPANDED }

        internal fun classifySize(minWidthDp: Int, minHeightDp: Int): WidgetSize = when {
            minHeightDp >= 120 -> WidgetSize.EXPANDED
            minWidthDp in 1..239 -> WidgetSize.COMPACT
            else -> WidgetSize.MEDIUM
        }

        fun refreshAll(context: Context) {
            try {
                val um = context.getSystemService(UserManager::class.java)
                if (um != null && !um.isUserUnlocked) return
                val mgr = AppWidgetManager.getInstance(context)
                val ids = mgr.getAppWidgetIds(ComponentName(context, ReplyXWidgetProvider::class.java))
                if (ids.isEmpty()) return
                val snap = AutomationState.evaluate(context)
                for (id in ids) {
                    updateOne(context, mgr, id, snap)
                }
            } catch (_: Throwable) {
                // Safe no-op in tests or devices without widget host.
            }
        }

        private fun updateOne(
            context: Context,
            mgr: AppWidgetManager,
            widgetId: Int,
            snap: AutomationState.Snapshot,
            explicitOptions: Bundle? = null,
        ) {
            val options = explicitOptions ?: mgr.getAppWidgetOptions(widgetId)
            val minWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250)
            val minHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 64)
            val size = classifySize(minWidth, minHeight)

            val views = when (size) {
                WidgetSize.COMPACT -> buildCompact(context, snap)
                WidgetSize.MEDIUM -> buildMedium(context, snap)
                WidgetSize.EXPANDED -> buildExpanded(context, snap)
            }
            mgr.updateAppWidget(widgetId, views)
        }

        private fun buildCompact(context: Context, snap: AutomationState.Snapshot): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.replyx_widget_compact)
            views.setTextViewText(R.id.widget_status, snap.statusLabel)
            views.setTextViewText(
                R.id.widget_mode_cycle,
                snap.activeMode?.name ?: "Normal",
            )
            views.setOnClickPendingIntent(
                R.id.widget_mode_cycle,
                broadcastPending(context, ACTION_MODE_NEXT, REQUEST_MODE_NEXT),
            )
            bindPrimaryToggle(context, views, snap, compact = true)
            return views
        }

        private fun buildMedium(context: Context, snap: AutomationState.Snapshot): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.replyx_widget)
            val summary = "${snap.statusLabel} · ${snap.today.missed} missed · ${snap.today.sent} sent"
            views.setTextViewText(R.id.widget_status, summary)
            bindPrimaryToggle(context, views, snap, compact = false)

            val activeName = snap.activeMode?.name ?: "Normal"
            views.setTextViewText(R.id.widget_mode_name, "Mode: $activeName")
            views.setViewVisibility(
                R.id.widget_mode_reset,
                if (snap.activeMode != null) View.VISIBLE else View.GONE,
            )
            views.setOnClickPendingIntent(
                R.id.widget_mode_prev,
                broadcastPending(context, ACTION_MODE_PREV, REQUEST_MODE_PREV),
            )
            views.setOnClickPendingIntent(
                R.id.widget_mode_next,
                broadcastPending(context, ACTION_MODE_NEXT, REQUEST_MODE_NEXT),
            )
            views.setOnClickPendingIntent(
                R.id.widget_mode_reset,
                broadcastPending(context, ACTION_MODE_RESET, REQUEST_MODE_RESET),
            )
            return views
        }

        private fun buildExpanded(context: Context, snap: AutomationState.Snapshot): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.replyx_widget_expanded)
            views.setTextViewText(R.id.widget_status, snap.statusLabel)
            views.setTextViewText(
                R.id.widget_summary,
                "${snap.today.missed} missed · ${snap.today.sent} sent today",
            )
            bindPrimaryToggle(context, views, snap, compact = false)

            val pauseLabel = if (snap.isEffectivelyPaused) "Resume" else "Pause 1h"
            views.setTextViewText(R.id.widget_pause_1h, pauseLabel)
            views.setOnClickPendingIntent(
                R.id.widget_pause_1h,
                broadcastPending(context, ACTION_PAUSE_1H, REQUEST_PAUSE_1H),
            )

            if (snap.warningMessage != null) {
                views.setViewVisibility(R.id.widget_warning, View.VISIBLE)
                views.setTextViewText(R.id.widget_warning, "${snap.warningMessage} · Tap to fix")
                views.setOnClickPendingIntent(
                    R.id.widget_warning,
                    routePending(context, snap.actionRoute ?: "/permissions"),
                )
            } else {
                views.setViewVisibility(R.id.widget_warning, View.GONE)
            }

            views.setOnClickPendingIntent(
                R.id.widget_mode_prev,
                broadcastPending(context, ACTION_MODE_PREV, REQUEST_MODE_PREV),
            )
            views.setOnClickPendingIntent(
                R.id.widget_mode_next,
                broadcastPending(context, ACTION_MODE_NEXT, REQUEST_MODE_NEXT),
            )

            val chipIds = intArrayOf(
                R.id.widget_mode_chip_0,
                R.id.widget_mode_chip_1,
                R.id.widget_mode_chip_2,
                R.id.widget_mode_chip_3,
            )
            val entries = mutableListOf<Pair<Long, String>>(0L to "Normal")
            snap.modes.take(3).forEach { m -> entries.add(m.id to m.name) }
            // Ensure active mode is visible among chips if > 3 modes exist
            val active = snap.activeMode
            if (active != null && entries.none { it.first == active.id }) {
                entries[entries.lastIndex] = active.id to active.name
            }

            for (i in chipIds.indices) {
                val chipId = chipIds[i]
                if (i < entries.size) {
                    val (modeId, name) = entries[i]
                    val selected = snap.activeModeId == modeId
                    views.setViewVisibility(chipId, View.VISIBLE)
                    views.setTextViewText(chipId, name)
                    views.setInt(
                        chipId,
                        "setBackgroundColor",
                        Color.parseColor(if (selected) "#FFF0F1F4" else "#FF1A1E2A"),
                    )
                    views.setTextColor(
                        chipId,
                        Color.parseColor(if (selected) "#FF02030A" else "#FFA0A5B1"),
                    )
                    views.setOnClickPendingIntent(
                        chipId,
                        selectModePending(context, modeId, REQUEST_SELECT_BASE + i),
                    )
                } else {
                    views.setViewVisibility(chipId, View.GONE)
                }
            }
            return views
        }

        private fun bindPrimaryToggle(
            context: Context,
            views: RemoteViews,
            snap: AutomationState.Snapshot,
            compact: Boolean,
        ) {
            val needsSetup = snap.operationalStatus == AutomationState.OperationalStatus.PERMISSIONS_MISSING ||
                snap.operationalStatus == AutomationState.OperationalStatus.WHATSAPP_SETUP_REQUIRED
            val label = when {
                needsSetup -> if (compact) "Setup" else "Fix setup"
                snap.isEffectivelyPaused -> if (compact) "On" else "Turn on"
                else -> if (compact) "Off" else "Turn off"
            }
            views.setTextViewText(R.id.widget_toggle, label)
            val pending = if (needsSetup) {
                routePending(context, snap.actionRoute ?: "/permissions")
            } else {
                broadcastPending(context, ACTION_TOGGLE_AUTOMATION, REQUEST_TOGGLE)
            }
            views.setOnClickPendingIntent(R.id.widget_toggle, pending)
        }

        private fun broadcastPending(context: Context, action: String, requestCode: Int): PendingIntent {
            val intent = WidgetAuth.sign(
                context,
                Intent(context, ReplyXWidgetProvider::class.java).setAction(action),
            )
            return PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun selectModePending(context: Context, modeId: Long, requestCode: Int): PendingIntent {
            val intent = WidgetAuth.sign(
                context,
                Intent(context, ReplyXWidgetProvider::class.java)
                    .setAction(ACTION_SELECT_MODE)
                    .putExtra(EXTRA_MODE_ID, modeId),
            )
            return PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun routePending(context: Context, route: String): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra(MainActivity.EXTRA_ROUTE, route)
                data = android.net.Uri.parse("replyx://nav/${route.trimStart('/')}")
            }
            return PendingIntent.getActivity(
                context,
                REQUEST_ROUTE_BASE + (route.hashCode() and 0xFF),
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun openRouteDirectly(context: Context, route: String) {
            try {
                val intent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    putExtra(MainActivity.EXTRA_ROUTE, route)
                    data = android.net.Uri.parse("replyx://nav/${route.trimStart('/')}")
                }
                context.startActivity(intent)
            } catch (_: Exception) {
            }
        }
    }
}
