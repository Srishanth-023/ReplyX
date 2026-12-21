package arm.sri.cbe

import android.content.Context
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.CopyOnWriteArraySet

/**
 * Single authoritative coordinator for ReplyX's automation state, operational readiness,
 * serialized mode/enable mutations, and bidirectional sync across Flutter, widgets, and tiles.
 */
object AutomationState {

    enum class OperationalStatus {
        OPERATIONAL,
        OPERATIONAL_WITH_WARNINGS,
        PAUSED_TIMED,
        DISABLED,
        PERMISSIONS_MISSING,
        WHATSAPP_SETUP_REQUIRED,
    }

    data class Snapshot(
        val masterEnabled: Boolean,
        val pauseUntilMs: Long,
        val activeModeId: Long,
        val activeMode: ModeSwitcher.ModeChoice?,
        val modes: List<ModeSwitcher.ModeChoice>,
        val corePermissionsGranted: Boolean,
        val smsReady: Boolean,
        val batteryUnrestricted: Boolean,
        val exactAlarmsAllowed: Boolean,
        val whatsappReady: Boolean,
        val defaultChannel: String,
        val today: Stats.DayCounts,
        val operationalStatus: OperationalStatus,
        val statusLabel: String,
        val warningMessage: String?,
        val actionRoute: String?,
    ) {
        val isEffectivelyPaused: Boolean
            get() = !masterEnabled || pauseUntilMs > System.currentTimeMillis()

        val canOperate: Boolean
            get() = operationalStatus == OperationalStatus.OPERATIONAL ||
                operationalStatus == OperationalStatus.OPERATIONAL_WITH_WARNINGS
    }

    data class MutationResult(
        val ok: Boolean,
        val snapshot: Snapshot,
        val activeMode: ModeSwitcher.ModeChoice?,
        val reason: String? = null,
    )

    interface Listener {
        fun onStateChanged()
    }

    private val stateLock = Any()
    private val listeners = CopyOnWriteArraySet<Listener>()

    fun addListener(listener: Listener) {
        listeners.add(listener)
    }

    fun removeListener(listener: Listener) {
        listeners.remove(listener)
    }

    fun evaluate(context: Context, now: Long = System.currentTimeMillis()): Snapshot {
        val masterEnabled = Settings.bool(context, Settings.MASTER_ENABLED, true)
        val pauseUntil = Settings.pauseUntilMs(context, now)
        val modes = ModeSwitcher.listModes(context)
        val rawModeId = Settings.long(context, Settings.ACTIVE_MODE_ID, 0L)
        val activeMode = modes.firstOrNull { it.id == rawModeId }
        val activeModeId = activeMode?.id ?: 0L

        val corePerms = DeviceSetup.hasCorePermissions(context)
        val smsReady = SmsSender.canSend(context)
        val batteryOk = DeviceSetup.ignoringBatteryOptimizations(context)
        val exactAlarmsOk = DeviceSetup.canScheduleExactAlarms(context)
        val defaultChannel = Settings.str(context, Settings.DEFAULT_CHANNEL, Db.CHANNEL_SMS)
        val waEnabled = Settings.bool(context, Settings.WHATSAPP_ENABLED, true)
        val waMode = Settings.str(context, Settings.WHATSAPP_MODE, Settings.WA_MODE_LOCAL)
        val waReady = when {
            !waEnabled -> false
            waMode == Settings.WA_MODE_BRIDGE -> BridgeClient.isLinked(context)
            waMode == Settings.WA_MODE_DEVICE ->
                WhatsAppAutomationService.isWhatsAppInstalled(context) &&
                    WhatsAppAutomationService.isEnabled(context)
            else -> LocalWhatsAppClient.status(context).optBoolean("linked", false)
        }
        val today = Stats.today(context)

        val status: OperationalStatus
        val label: String
        val warning: String?
        val actionRoute: String?

        when {
            !masterEnabled -> {
                status = OperationalStatus.DISABLED
                label = "Off"
                warning = if (!corePerms || !smsReady) {
                    "Permissions needed before enabling"
                } else {
                    null
                }
                actionRoute = if (!corePerms || !smsReady) "/permissions" else null
            }
            pauseUntil > now -> {
                status = OperationalStatus.PAUSED_TIMED
                val formatted = SimpleDateFormat("h:mm a", Locale.getDefault()).format(Date(pauseUntil))
                label = "Paused until $formatted"
                warning = null
                actionRoute = null
            }
            !corePerms || !smsReady -> {
                status = OperationalStatus.PERMISSIONS_MISSING
                label = "Permissions needed"
                warning = "Grant Phone, Call log & SMS permissions"
                actionRoute = "/permissions"
            }
            defaultChannel == Db.CHANNEL_WHATSAPP && !waReady -> {
                status = OperationalStatus.WHATSAPP_SETUP_REQUIRED
                label = "WhatsApp setup needed"
                warning = "Link WhatsApp or switch to SMS"
                actionRoute = "/whatsapp"
            }
            !batteryOk -> {
                status = OperationalStatus.OPERATIONAL_WITH_WARNINGS
                label = "Active · Battery restricted"
                warning = "Unrestricted battery recommended"
                actionRoute = "/permissions"
            }
            !exactAlarmsOk -> {
                status = OperationalStatus.OPERATIONAL_WITH_WARNINGS
                label = "Active · Alarms delayed"
                warning = "Allow exact alarms for timed replies"
                actionRoute = "/permissions"
            }
            else -> {
                status = OperationalStatus.OPERATIONAL
                label = "Active"
                warning = null
                actionRoute = null
            }
        }

        return Snapshot(
            masterEnabled = masterEnabled,
            pauseUntilMs = pauseUntil,
            activeModeId = activeModeId,
            activeMode = activeMode,
            modes = modes,
            corePermissionsGranted = corePerms,
            smsReady = smsReady,
            batteryUnrestricted = batteryOk,
            exactAlarmsAllowed = exactAlarmsOk,
            whatsappReady = waReady,
            defaultChannel = defaultChannel,
            today = today,
            operationalStatus = status,
            statusLabel = label,
            warningMessage = warning,
            actionRoute = actionRoute,
        )
    }

    fun setMasterEnabled(context: Context, enabled: Boolean): MutationResult = synchronized(stateLock) {
        val db = Db.get(context)
        if (enabled && (!DeviceSetup.hasCorePermissions(context) || !SmsSender.canSend(context))) {
            val snap = evaluate(context)
            notifyAllSurfaces(context)
            return@synchronized MutationResult(
                ok = false,
                snapshot = snap,
                activeMode = snap.activeMode,
                reason = "permissions_missing",
            )
        }
        db.setSetting(Settings.MASTER_ENABLED, if (enabled) "1" else "0")
        db.setSetting(Settings.PAUSE_UNTIL, "0")
        if (enabled) {
            AlarmScheduler.rescheduleAll(context)
        } else {
            AlarmScheduler.cancelPendingWork(context)
            WatchdogService.stop(context)
        }
        notifyAllSurfaces(context)
        val snap = evaluate(context)
        MutationResult(ok = true, snapshot = snap, activeMode = snap.activeMode)
    }

    fun toggleEnableDisable(context: Context): MutationResult = synchronized(stateLock) {
        val current = evaluate(context)
        val shouldEnable = current.isEffectivelyPaused
        setMasterEnabled(context, shouldEnable)
    }

    fun pauseForOneHour(context: Context): MutationResult = synchronized(stateLock) {
        val db = Db.get(context)
        val until = System.currentTimeMillis() + 60 * 60 * 1000L
        db.setSetting(Settings.PAUSE_UNTIL, until.toString())
        AlarmScheduler.cancelPendingDispatches(context)
        notifyAllSurfaces(context)
        val snap = evaluate(context)
        MutationResult(ok = true, snapshot = snap, activeMode = snap.activeMode)
    }

    fun resumeNow(context: Context): MutationResult = setMasterEnabled(context, true)

    fun selectMode(context: Context, modeId: Long): MutationResult = synchronized(stateLock) {
        val normalized = modeId.coerceAtLeast(0L)
        val modes = ModeSwitcher.listModes(context)
        val target = if (normalized == 0L) null else modes.firstOrNull { it.id == normalized }
        if (normalized > 0L && target == null) {
            val snap = evaluate(context)
            notifyAllSurfaces(context)
            return@synchronized MutationResult(
                ok = false,
                snapshot = snap,
                activeMode = snap.activeMode,
                reason = "mode_not_found",
            )
        }

        val currentSnap = evaluate(context)
        if (normalized > 0L && (!currentSnap.corePermissionsGranted || !currentSnap.smsReady)) {
            notifyAllSurfaces(context)
            return@synchronized MutationResult(
                ok = false,
                snapshot = currentSnap,
                activeMode = currentSnap.activeMode,
                reason = "permissions_missing",
            )
        }

        Db.get(context).setSetting(Settings.ACTIVE_MODE_ID, normalized.toString())
        notifyAllSurfaces(context)
        val updated = evaluate(context)
        MutationResult(ok = true, snapshot = updated, activeMode = updated.activeMode)
    }

    fun cycleMode(context: Context, step: Int = 1): MutationResult = synchronized(stateLock) {
        val modes = ModeSwitcher.listModes(context)
        val options = listOf<ModeSwitcher.ModeChoice?>(null) + modes
        if (options.size <= 1) {
            return@synchronized selectMode(context, 0L)
        }
        val currentId = Settings.long(context, Settings.ACTIVE_MODE_ID, 0L)
        val currentIndex = options.indexOfFirst { (it?.id ?: 0L) == currentId }.let {
            if (it < 0) 0 else it
        }
        val nextIndex = ((currentIndex + step) % options.size + options.size) % options.size
        val nextId = options[nextIndex]?.id ?: 0L
        selectMode(context, nextId)
    }

    fun notifyAllSurfaces(context: Context) {
        WatchdogService.ensureRunning(context)
        WatchdogService.requestTileRefresh(context)
        ModeSwitcher.requestModeTileRefresh(context)
        AccessibilityTileService.requestRefresh(context)
        ReplyXWidgetProvider.refreshAll(context)
        ReplyXModeWidgetProvider.refreshAll(context)
        listeners.forEach { listener ->
            try {
                listener.onStateChanged()
            } catch (_: Exception) {
            }
        }
    }
}
