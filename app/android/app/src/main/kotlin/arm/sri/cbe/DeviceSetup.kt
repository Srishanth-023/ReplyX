package arm.sri.cbe

import android.app.AlarmManager
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings as AndroidSettings
import org.json.JSONArray
import org.json.JSONObject

/**
 * Runtime permissions plus OEM-specific background execution guidance across Xiaomi,
 * Samsung, Vivo/iQOO, OPPO/Realme/OnePlus, and stock/Pixel/Motorola/Nothing devices.
 */
object DeviceSetup {

    val RUNTIME_PERMISSIONS = listOf(
        android.Manifest.permission.READ_PHONE_STATE,
        android.Manifest.permission.READ_CALL_LOG,
        android.Manifest.permission.READ_CONTACTS,
        android.Manifest.permission.ANSWER_PHONE_CALLS,
        android.Manifest.permission.SEND_SMS,
        android.Manifest.permission.POST_NOTIFICATIONS,
    )

    private val LABELS = mapOf(
        android.Manifest.permission.READ_PHONE_STATE to "Phone state",
        android.Manifest.permission.READ_CALL_LOG to "Call log",
        android.Manifest.permission.READ_CONTACTS to "Contacts",
        android.Manifest.permission.ANSWER_PHONE_CALLS to "Answer / end calls",
        android.Manifest.permission.SEND_SMS to "Send SMS",
        android.Manifest.permission.POST_NOTIFICATIONS to "Notifications",
    )

    private val WHY = mapOf(
        android.Manifest.permission.READ_PHONE_STATE to
            "Detects when a call starts ringing and when it ends.",
        android.Manifest.permission.READ_CALL_LOG to
            "Confirms a call was missed, reads the caller's number, and cancels the reply if you call back.",
        android.Manifest.permission.READ_CONTACTS to
            "Shows names instead of numbers, and powers the known/unknown caller rules.",
        android.Manifest.permission.ANSWER_PHONE_CALLS to
            "Automatically ends an incoming call after 6 seconds when a schedule is active.",
        android.Manifest.permission.SEND_SMS to
            "Sends the text reply silently, without opening the messaging app.",
        android.Manifest.permission.POST_NOTIFICATIONS to
            "Shows the daily summary and warns you when a reply could not be sent.",
    )

    val CORE_REQUIRED_PERMISSIONS = listOf(
        android.Manifest.permission.READ_PHONE_STATE,
        android.Manifest.permission.READ_CALL_LOG,
        android.Manifest.permission.SEND_SMS,
    )

    fun hasCorePermissions(context: Context): Boolean =
        CORE_REQUIRED_PERMISSIONS.all { isGranted(context, it) }

    fun isGranted(context: Context, permission: String): Boolean {
        if (permission == android.Manifest.permission.POST_NOTIFICATIONS &&
            Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU
        ) {
            return context.getSystemService(NotificationManager::class.java)
                ?.areNotificationsEnabled() ?: true
        }
        return context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
    }

    private fun vendorKey(): String =
        "${Build.MANUFACTURER} ${Build.BRAND}".lowercase()

    fun isXiaomi(): Boolean =
        listOf("xiaomi", "redmi", "poco").any { vendorKey().contains(it) }

    fun isSamsung(): Boolean = vendorKey().contains("samsung")

    fun isVivo(): Boolean =
        listOf("vivo", "iqoo").any { vendorKey().contains(it) }

    fun isOppoFamily(): Boolean =
        listOf("oppo", "realme", "oneplus").any { vendorKey().contains(it) }

    fun ignoringBatteryOptimizations(context: Context): Boolean =
        context.getSystemService(PowerManager::class.java)
            ?.isIgnoringBatteryOptimizations(context.packageName) ?: false

    fun canScheduleExactAlarms(context: Context): Boolean {
        val am = context.getSystemService(AlarmManager::class.java) ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) am.canScheduleExactAlarms() else true
    }

    fun status(context: Context): JSONObject {
        val permissions = JSONArray()
        RUNTIME_PERMISSIONS.forEach { permission ->
            val group = "core"
            permissions.put(
                JSONObject()
                    .put("permission", permission)
                    .put("label", LABELS[permission] ?: permission)
                    .put("why", WHY[permission] ?: "")
                    .put("granted", isGranted(context, permission))
                    .put("group", group)
                    .put("optional", false)
            )
        }

        return JSONObject()
            .put("permissions", permissions)
            .put("batteryUnrestricted", ignoringBatteryOptimizations(context))
            .put("exactAlarms", canScheduleExactAlarms(context))
            .put("isXiaomi", isXiaomi())
            .put("manufacturer", Build.MANUFACTURER)
            .put("model", Build.MODEL)
            .put("androidVersion", Build.VERSION.RELEASE)
            .put("sdkInt", Build.VERSION.SDK_INT)
            .put("whatsappInstalled", WhatsAppAutomationService.isWhatsAppInstalled(context))
            .put("accessibilityEnabled", WhatsAppAutomationService.isEnabled(context))
            .put("setupComplete", Settings.bool(context, Settings.SETUP_COMPLETE))
    }

    fun batteryOptimizationIntent(context: Context): Intent =
        Intent(AndroidSettings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
            .setData(Uri.parse("package:${context.packageName}"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    fun exactAlarmIntent(context: Context): Intent? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            Intent(AndroidSettings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM)
                .setData(Uri.parse("package:${context.packageName}"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        } else null

    fun appSettingsIntent(context: Context): Intent =
        Intent(AndroidSettings.ACTION_APPLICATION_DETAILS_SETTINGS)
            .setData(Uri.parse("package:${context.packageName}"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    fun autostartIntent(context: Context): Intent {
        val candidates = listOf(
            ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"),
            ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartDetailManagementActivity"),
            ComponentName("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"),
            ComponentName("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager"),
            ComponentName("com.coloros.safecenter", "com.coloros.safecenter.startupapp.StartupAppListActivity"),
            ComponentName("com.oplus.safecenter", "com.oplus.safecenter.startupapp.StartupAppListActivity"),
        )
        for (component in candidates) {
            val intent = Intent().setComponent(component).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            if (intent.resolveActivity(context.packageManager) != null) return intent
        }
        return appSettingsIntent(context)
    }

    fun batterySaverIntent(context: Context): Intent {
        val miui = Intent().setComponent(
            ComponentName("com.miui.powerkeeper", "com.miui.powerkeeper.ui.HiddenAppsConfigActivity")
        ).putExtra("package_name", context.packageName)
            .putExtra("package_label", "ReplyX")
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

        if (miui.resolveActivity(context.packageManager) != null) return miui

        val vivo = Intent().setComponent(
            ComponentName("com.vivo.abe", "com.vivo.applicationbehaviorengine.ui.ExcessivePowerManagerActivity")
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (vivo.resolveActivity(context.packageManager) != null) return vivo

        return appSettingsIntent(context)
    }

    fun vendorSteps(context: Context): JSONArray {
        val steps = JSONArray()
        when {
            isXiaomi() -> {
                steps.put(step("autostart", "Turn on Autostart",
                    "MIUI blocks apps from starting after reboot. Enable Autostart for ReplyX."))
                steps.put(step("battery_saver", "Set battery saver to No restrictions",
                    "Choose \"No restrictions\" in MIUI's per-app battery policy so the watcher stays alive."))
                steps.put(step("lock_recents", "Lock ReplyX in Recents",
                    "Swipe down on ReplyX in Recents and tap the padlock so \"Clear all\" preserves it.", manualOnly = true))
            }
            isVivo() -> {
                steps.put(step("battery_saver", "Allow high background power usage",
                    "Funtouch/OriginOS restricts background receivers. Set Battery usage to Unrestricted / High background power usage."))
                steps.put(step("autostart", "Enable Autostart",
                    "Allow ReplyX to auto-start in iManager / App permissions so reboot recovery works."))
                steps.put(step("lock_recents", "Lock ReplyX in Recents",
                    "Swipe down on ReplyX in the app switcher and lock it to prevent background kills.", manualOnly = true))
            }
            isSamsung() -> {
                steps.put(step("app_settings", "Keep out of Sleeping apps",
                    "In App info -> Battery, pick Unrestricted and ensure ReplyX is not added to Sleeping or Deep sleeping apps."))
            }
            isOppoFamily() -> {
                steps.put(step("autostart", "Enable Auto-launch",
                    "Allow ReplyX to auto-launch in App management so missed calls wake it reliably."))
                steps.put(step("app_settings", "Allow background activity",
                    "In App info -> Battery usage, enable Allow background activity."))
            }
        }
        return steps
    }

    private fun step(
        key: String,
        title: String,
        detail: String,
        manualOnly: Boolean = false,
    ): JSONObject = JSONObject()
        .put("key", key)
        .put("title", title)
        .put("detail", detail)
        .apply { if (manualOnly) put("manualOnly", true) }
}
