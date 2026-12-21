package arm.sri.cbe

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Native notifications for ongoing dispatch status, delivery failures, and daily summaries.
 * Caches channel initialization and deduplicates unchanged ongoing status updates to avoid
 * redundant NotificationManager binder IPCs.
 */
object Notifications {

    private const val CHANNEL_ONGOING = "ongoing"
    private const val CHANNEL_ALERTS = "alerts"
    private const val CHANNEL_SUMMARY = "summary"
    private const val CHANNEL_VOICEMAIL = "voicemail"

    const val ID_WATCHDOG = 1
    const val ID_SUMMARY = 2
    private const val ID_FAILURE_BASE = 1000
    private const val REQUEST_TOGGLE_PAUSE = 0x5000_0001
    private const val NS_NAV_REQUEST = 0x5100_0000

    private val channelsInitialized = AtomicBoolean(false)

    @Volatile
    private var lastWatchdogSignature: String? = null

    fun ensureChannels(context: Context) {
        if (!channelsInitialized.compareAndSet(false, true)) return
        val nm = context.getSystemService(NotificationManager::class.java) ?: return

        nm.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ONGOING,
                "Watch status",
                NotificationManager.IMPORTANCE_MIN,
            ).apply {
                description = "Shown briefly when ReplyX is sending an auto-reply."
                setShowBadge(false)
            }
        )

        nm.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ALERTS,
                "Delivery problems",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Tells you when a reply could not be delivered."
            }
        )

        nm.createNotificationChannel(
            NotificationChannel(
                CHANNEL_SUMMARY,
                "Daily summary",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "One notification at the end of the day with the day's activity."
            }
        )

        // Voicemail was removed; clear its channel from existing installs.
        nm.deleteNotificationChannel(CHANNEL_VOICEMAIL)
    }

    internal fun clearWatchdogCache() {
        lastWatchdogSignature = null
    }

    internal fun resetForTest() {
        channelsInitialized.set(false)
        lastWatchdogSignature = null
    }

    private fun canPost(context: Context): Boolean =
        context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED

    private fun hideDetails(context: Context): Boolean =
        Settings.str(context, Settings.NOTIFICATION_PRIVACY, Settings.PRIVACY_FULL) ==
            Settings.PRIVACY_HIDE_DETAILS

    private fun openApp(context: Context, route: String?): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (route != null) {
                putExtra(MainActivity.EXTRA_ROUTE, route)
                data = android.net.Uri.parse("replyx://nav/${route.trimStart('/')}")
            }
        }
        val code = if (route == null) {
            NS_NAV_REQUEST
        } else {
            NS_NAV_REQUEST or (route.hashCode() and 0x00FF_FFFF)
        }
        return PendingIntent.getActivity(
            context,
            code,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun togglePauseIntent(context: Context): PendingIntent {
        val intent = Intent(context, WatchdogService::class.java)
            .setAction(WatchdogService.ACTION_TOGGLE_PAUSE)
        return PendingIntent.getService(
            context,
            REQUEST_TOGGLE_PAUSE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun watchdog(context: Context, summary: String): Notification {
        val paused = Settings.isEffectivelyPaused(context)
        val actionLabel = if (paused) "Resume" else "Pause 1h"
        val action = Notification.Action.Builder(
            null,
            actionLabel,
            togglePauseIntent(context),
        ).build()

        return Notification.Builder(context, CHANNEL_ONGOING)
            .setSmallIcon(R.drawable.ic_stat_autoreply)
            .setContentTitle(if (paused) "ReplyX is paused" else "ReplyX")
            .setContentText(summary)
            .setOngoing(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(action)
            .setContentIntent(openApp(context, null))
            .build()
    }

    fun updateWatchdog(context: Context, summary: String) {
        if (!canPost(context)) return
        val paused = Settings.isEffectivelyPaused(context)
        val signature = "$paused|$summary"
        if (signature == lastWatchdogSignature) return
        lastWatchdogSignature = signature
        context.getSystemService(NotificationManager::class.java)
            ?.notify(ID_WATCHDOG, watchdog(context, summary))
    }

    fun replyFailed(context: Context, outboxId: Long, message: String) {
        if (!canPost(context)) return
        ensureChannels(context)
        val private = hideDetails(context)
        val publicStub = Notification.Builder(context, CHANNEL_ALERTS)
            .setSmallIcon(R.drawable.ic_stat_autoreply)
            .setContentTitle("ReplyX could not send")
            .setContentText("Open ReplyX to review the failed reply.")
            .build()

        val builder = Notification.Builder(context, CHANNEL_ALERTS)
            .setSmallIcon(R.drawable.ic_stat_autoreply)
            .setContentTitle("ReplyX could not send")
            .setContentText(if (private) "Tap to review failed reply" else message)
            .setStyle(Notification.BigTextStyle().bigText(if (private) "Tap to review failed reply" else message))
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setVisibility(if (private) Notification.VISIBILITY_PRIVATE else Notification.VISIBILITY_PUBLIC)
            .setPublicVersion(publicStub)
            .setContentIntent(openApp(context, "/log/outbox/$outboxId"))

        context.getSystemService(NotificationManager::class.java)
            ?.notify(ID_FAILURE_BASE + outboxId.toInt(), builder.build())
    }

    fun dailySummary(context: Context, title: String, body: String, dayStart: Long) {
        if (!canPost(context)) return
        ensureChannels(context)
        val private = hideDetails(context)
        val publicStub = Notification.Builder(context, CHANNEL_SUMMARY)
            .setSmallIcon(R.drawable.ic_stat_autoreply)
            .setContentTitle("ReplyX daily summary")
            .setContentText("Tap to view today's call activity.")
            .build()

        val notification = Notification.Builder(context, CHANNEL_SUMMARY)
            .setSmallIcon(R.drawable.ic_stat_autoreply)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setVisibility(if (private) Notification.VISIBILITY_PRIVATE else Notification.VISIBILITY_PUBLIC)
            .setPublicVersion(publicStub)
            .setContentIntent(openApp(context, "/log?day=$dayStart"))
            .build()
        context.getSystemService(NotificationManager::class.java)?.notify(ID_SUMMARY, notification)
    }
}
