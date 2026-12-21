package arm.sri.cbe

import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Android Quick Settings tile for one-tap pause / resume of ReplyX auto-replies.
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
            val now = System.currentTimeMillis()
            val paused = Settings.isEffectivelyPaused(this, now)
            val db = Db.get(this)

            if (paused) {
                db.setSetting(Settings.MASTER_ENABLED, "1")
                db.setSetting(Settings.PAUSE_UNTIL, "0")
                AlarmScheduler.rescheduleAll(this)
            } else {
                db.setSetting(Settings.MASTER_ENABLED, "0")
                db.setSetting(Settings.PAUSE_UNTIL, "0")
                AlarmScheduler.cancelPendingWork(this)
                WatchdogService.stop(this)
            }
            ModeSwitcher.requestModeTileRefresh(this)
            ReplyXWidgetProvider.refreshAll(this)
            ReplyXModeWidgetProvider.refreshAll(this)
        } catch (e: Exception) {
            AppLog.e("ReplyXTile", "toggle failed", e)
        }
        syncTile()
    }

    private fun syncTile() {
        val tile = qsTile ?: return
        val active = try { !Settings.isEffectivelyPaused(this) } catch (_: Exception) { return }
        val mode = try { ModeSwitcher.activeMode(this) } catch (_: Exception) { null }
        tile.state = if (active) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = "ReplyX"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = when {
                !active -> "Paused"
                mode != null -> mode.name
                else -> "Active"
            }
        }
        tile.updateTile()
    }
}
