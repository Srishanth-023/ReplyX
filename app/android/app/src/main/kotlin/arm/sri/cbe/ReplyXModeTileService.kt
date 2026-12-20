package arm.sri.cbe

import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Android Quick Settings tile to cycle through ReplyX Modes right from the notification shade
 * (Normal -> Mode 1 -> Mode 2 -> ... -> Normal).
 */
class ReplyXModeTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        syncTile()
    }

    override fun onClick() {
        super.onClick()
        if (isLocked) unlockAndRun { cycle() } else cycle()
    }

    private fun cycle() {
        try {
            ModeSwitcher.cycle(this, step = 1)
        } catch (e: Exception) {
            AppLog.e("ReplyXModeTile", "cycle failed", e)
        }
        syncTile()
    }

    private fun syncTile() {
        val tile = qsTile ?: return
        val (active, hasModes) = try {
            ModeSwitcher.activeMode(this) to ModeSwitcher.listModes(this).isNotEmpty()
        } catch (_: Exception) {
            return
        }

        tile.state = when {
            active != null -> Tile.STATE_ACTIVE
            hasModes -> Tile.STATE_INACTIVE
            else -> Tile.STATE_INACTIVE
        }
        tile.label = active?.name ?: "ReplyX Mode"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = when {
                active != null -> "Active"
                hasModes -> "Normal (tap)"
                else -> "No modes yet"
            }
        }
        tile.updateTile()
    }
}
