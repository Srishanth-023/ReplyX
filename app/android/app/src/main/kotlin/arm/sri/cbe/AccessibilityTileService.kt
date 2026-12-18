package arm.sri.cbe

import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Optional Quick Settings tile letting the user disable ReplyX's AccessibilityService
 * in one tap (via [WhatsAppAutomationService.disableAccessibility]) for payment/banking apps,
 * or open Android Accessibility settings to manually re-enable it.
 */
class AccessibilityTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        syncTile()
    }

    override fun onClick() {
        super.onClick()
        if (WhatsAppAutomationService.isEnabled(this)) {
            val disabled = WhatsAppAutomationService.disableAccessibility(this)
            if (!disabled) {
                startActivityAndCollapse(WhatsAppAutomationService.settingsIntent())
            }
            syncTile()
        } else {
            startActivityAndCollapse(WhatsAppAutomationService.settingsIntent())
        }
    }

    private fun syncTile() {
        val tile = qsTile ?: return
        val enabled = WhatsAppAutomationService.isEnabled(this)
        tile.state = if (enabled) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = getString(R.string.qs_accessibility_tile)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = if (enabled) "On (tap to turn off)" else "Off (Pay safe)"
        }
        tile.updateTile()
    }

    companion object {
        fun requestRefresh(context: Context) {
            try {
                requestListeningState(
                    context,
                    ComponentName(context, AccessibilityTileService::class.java),
                )
            } catch (_: Exception) {
                // Safe no-op on OEMs/tests without Quick Settings support.
            }
        }
    }
}
