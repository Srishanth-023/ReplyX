package arm.sri.cbe

import android.content.Intent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Android Quick Settings tile for one-tap enable/disable of ReplyX auto-replies,
 * validating required permissions before activating.
 */
class ReplyXTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        syncTile()
    }

    override fun onClick() {
        super.onClick()
        // App data is credential-encrypted: on a locked phone the DB is unreadable, so ask for
        // an unlock first instead of failing silently.
        if (isLocked) unlockAndRun { toggle() } else toggle()
    }

    private fun toggle() {
        try {
            val result = AutomationState.toggleEnableDisable(this)
            if (!result.ok && result.reason == "permissions_missing") {
                val intent = Intent(this, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    putExtra(MainActivity.EXTRA_ROUTE, "/permissions")
                }
                @Suppress("DEPRECATION")
                startActivityAndCollapse(intent)
                return
            }
            syncTile(result.snapshot)
        } catch (e: Exception) {
            AppLog.e("ReplyXTile", "toggle failed", e)
        }
    }

    private fun syncTile(precomputed: AutomationState.Snapshot? = null) {
        val tile = qsTile ?: return
        val snap = precomputed ?: try {
            AutomationState.evaluate(this)
        } catch (_: Exception) {
            return
        }
        tile.state = if (snap.canOperate) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = "ReplyX"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = when {
                snap.activeMode != null && snap.canOperate -> "${snap.statusLabel} · ${snap.activeMode.name}"
                else -> snap.statusLabel
            }
        }
        tile.updateTile()
    }
}
