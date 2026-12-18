package arm.sri.cbe

import android.content.Context
import org.json.JSONObject

/**
 * Computes independent readiness and capability metadata for ReplyX's communication transports
 * so SMS, Server Bridge, Linked Devices, and optional On-Screen Accessibility never block each other.
 */
object TransportStatus {

    fun toJson(
        context: Context,
        smsPermission: Boolean = SmsSender.canSend(context),
        waInstalled: Boolean = WhatsAppAutomationService.isWhatsAppInstalled(context),
        a11yEnabled: Boolean = WhatsAppAutomationService.isEnabled(context),
        bridgeLinked: Boolean = BridgeClient.isLinked(context),
        localStatus: JSONObject = LocalWhatsAppClient.status(context),
    ): JSONObject {
        val simCount = SmsSender.subscriptions(context).size
        val defaultSmsEnabled = Settings.bool(context, Settings.DEFAULT_SMS_ENABLED, true)
        val smsState = when {
            !smsPermission -> "permission_missing"
            !defaultSmsEnabled -> "disabled"
            else -> "ready"
        }

        val smsJson = JSONObject()
            .put("enabled", defaultSmsEnabled)
            .put("permissionGranted", smsPermission)
            .put("simCount", simCount)
            .put("requiresAccessibility", false)
            .put("state", smsState)

        val waEnabled = Settings.bool(context, Settings.WHATSAPP_ENABLED, true)
        val waMode = Settings.str(context, Settings.WHATSAPP_MODE, Settings.WA_MODE_LOCAL)

        val bridgeRegistered = Settings.str(context, Settings.BRIDGE_TOKEN, "").isNotBlank()
        val bridgeState = when {
            bridgeLinked -> "linked"
            bridgeRegistered -> "unlinked"
            else -> "unregistered"
        }
        val bridgeJson = JSONObject()
            .put("registered", bridgeRegistered)
            .put("linked", bridgeLinked)
            .put("requiresAccessibility", false)
            .put("state", bridgeState)

        val localLinked = localStatus.optBoolean("linked", false)
        val localConnected = localStatus.optBoolean("connected", false)
        val localState = when {
            localConnected -> "connected"
            localLinked -> "linked"
            else -> "unlinked"
        }
        val localJson = JSONObject()
            .put("linked", localLinked)
            .put("connected", localConnected)
            .put("requiresAccessibility", false)
            .put("state", localState)

        val deviceState = when {
            !waInstalled -> "not_installed"
            !a11yEnabled -> "accessibility_disabled"
            else -> "ready"
        }
        val deviceJson = JSONObject()
            .put("installed", waInstalled)
            .put("accessibilityEnabled", a11yEnabled)
            .put("requiresAccessibility", true)
            .put("state", deviceState)

        val selectedReady = when (waMode) {
            Settings.WA_MODE_BRIDGE -> bridgeLinked
            Settings.WA_MODE_DEVICE -> waInstalled && a11yEnabled
            else -> localLinked
        }
        val waState = when {
            !waEnabled -> "disabled"
            selectedReady -> "ready"
            else -> "setup_required"
        }

        val waJson = JSONObject()
            .put("enabled", waEnabled)
            .put("activeMode", waMode)
            .put("fallbackToSms", Settings.bool(context, Settings.WHATSAPP_FALLBACK_TO_SMS, false))
            .put("ready", waEnabled && selectedReady)
            .put("state", waState)
            .put("bridge", bridgeJson)
            .put("local", localJson)
            .put("device", deviceJson)

        return JSONObject()
            .put("sms", smsJson)
            .put("whatsapp", waJson)
    }
}
