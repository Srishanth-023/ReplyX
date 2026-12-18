package cc.ubermensch.ctm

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
        syncTile()
        ReplyXWidgetProvider.refreshAll(this)
    }

    private fun syncTile() {
        val tile = qsTile ?: return
        val active = !Settings.isEffectivelyPaused(this)
        tile.state = if (active) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = "ReplyX"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = if (active) "Active" else "Paused"
        }
        tile.updateTile()
    }
}
