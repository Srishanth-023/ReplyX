package arm.sri.cbe

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.CalendarContract

/**
 * Switches Reply Mode automatically: a chosen mode while a calendar event is on,
 * and another while the car's Bluetooth is connected. Never overrides a mode the
 * user picked by hand, and reverts only what it applied itself.
 */
object AutoModes {

    const val ACTION_TICK = "arm.sri.cbe.AUTO_MODE_TICK"
    private const val TICK_MS = 5 * 60_000L
    private const val REQUEST_TICK = 0x5200_0001

    fun calendarGranted(context: Context): Boolean =
        context.checkSelfPermission(android.Manifest.permission.READ_CALENDAR) ==
            PackageManager.PERMISSION_GRANTED

    fun bluetoothGranted(context: Context): Boolean =
        android.os.Build.VERSION.SDK_INT < 31 ||
            context.checkSelfPermission(android.Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED

    private fun calendarEnabled(c: Context) =
        Settings.bool(c, Settings.CALENDAR_MODE_ENABLED, false) &&
            Settings.long(c, Settings.CALENDAR_MODE_ID, 0L) > 0L && calendarGranted(c)

    private fun drivingEnabled(c: Context) =
        Settings.bool(c, Settings.DRIVING_MODE_ENABLED, false) &&
            Settings.long(c, Settings.DRIVING_MODE_ID, 0L) > 0L &&
            Settings.str(c, Settings.DRIVING_BT_ADDRESS, "").isNotEmpty()

    /** True while a timed, non-declined event that marks you busy is running. */
    fun calendarBusy(context: Context, now: Long = System.currentTimeMillis()): Boolean {
        if (!calendarGranted(context)) return false
        return try {
            val uri = CalendarContract.Instances.CONTENT_URI.buildUpon()
                .appendPath(now.toString()).appendPath((now + 1L).toString()).build()
            context.contentResolver.query(
                uri,
                arrayOf(
                    CalendarContract.Instances.ALL_DAY,
                    CalendarContract.Instances.AVAILABILITY,
                    CalendarContract.Instances.SELF_ATTENDEE_STATUS,
                ),
                null, null, null,
            )?.use { c ->
                while (c.moveToNext()) {
                    val allDay = c.getInt(0) == 1
                    val busy = c.getInt(1) == CalendarContract.Instances.AVAILABILITY_BUSY
                    val declined = c.getInt(2) == CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED
                    if (!allDay && busy && !declined) return true
                }
            }
            false
        } catch (_: Exception) {
            false
        }
    }

    fun setDrivingConnected(context: Context, connected: Boolean) {
        Db.get(context).setSetting(Settings.DRIVING_CONNECTED, if (connected) "1" else "0")
        sync(context)
    }

    /** Re-evaluate and apply. Safe to call often. */
    fun sync(context: Context) {
        val db = Db.get(context)
        val desired = when {
            drivingEnabled(context) && Settings.bool(context, Settings.DRIVING_CONNECTED, false) ->
                Settings.long(context, Settings.DRIVING_MODE_ID, 0L)
            calendarEnabled(context) && calendarBusy(context) ->
                Settings.long(context, Settings.CALENDAR_MODE_ID, 0L)
            else -> 0L
        }
        val current = Settings.long(context, Settings.ACTIVE_MODE_ID, 0L)
        val applied = Settings.long(context, Settings.AUTO_MODE_APPLIED, 0L)
        if (desired > 0L) {
            if (current == 0L || current == applied) {
                if (current != desired) ModeSwitcher.setActiveMode(context, desired)
                if (applied != desired) db.setSetting(Settings.AUTO_MODE_APPLIED, desired.toString())
            }
        } else if (applied > 0L) {
            if (current == applied) ModeSwitcher.setActiveMode(context, 0L)
            db.setSetting(Settings.AUTO_MODE_APPLIED, "0")
        }
        schedule(context)
    }

    /** Poll only while a feature is on; cancelled otherwise. */
    fun schedule(context: Context) {
        val am = context.getSystemService(AlarmManager::class.java) ?: return
        val pi = tickIntent(context)
        if (calendarEnabled(context)) {
            am.setInexactRepeating(
                AlarmManager.RTC, System.currentTimeMillis() + TICK_MS, TICK_MS, pi,
            )
        } else {
            am.cancel(pi)
        }
    }

    private fun tickIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context, REQUEST_TICK,
        Intent(context, AutoModeReceiver::class.java).setAction(ACTION_TICK),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
}
