package arm.sri.cbe

import android.content.ComponentName
import android.content.Context
import android.service.quicksettings.TileService

/**
 * Shared helper for switching or cycling the active Reply Mode from the app UI,
 * home-screen widgets, or Quick Settings tiles while keeping every surface in sync.
 */
object ModeSwitcher {

    data class ModeChoice(
        val id: Long,
        val name: String,
        val voicemailEnabled: Boolean,
    )

    fun listModes(context: Context): List<ModeChoice> {
        val out = mutableListOf<ModeChoice>()
        Db.get(context).readableDatabase.rawQuery(
            "SELECT id, name, voicemail_enabled FROM modes ORDER BY name COLLATE NOCASE ASC, id ASC",
            null,
        ).use { c ->
            while (c.moveToNext()) {
                out.add(
                    ModeChoice(
                        id = c.getLong(0),
                        name = c.getString(1),
                        voicemailEnabled = c.getInt(2) != 0,
                    )
                )
            }
        }
        return out
    }

    fun activeMode(context: Context): ModeChoice? {
        val activeId = Settings.long(context, Settings.ACTIVE_MODE_ID, 0L)
        if (activeId <= 0L) return null
        return Db.get(context).readableDatabase.rawQuery(
            "SELECT id, name, voicemail_enabled FROM modes WHERE id = ? LIMIT 1",
            arrayOf(activeId.toString()),
        ).use { c ->
            if (!c.moveToFirst()) null
            else ModeChoice(c.getLong(0), c.getString(1), c.getInt(2) != 0)
        }
    }

    fun setActiveMode(context: Context, modeId: Long) {
        Db.get(context).setSetting(Settings.ACTIVE_MODE_ID, modeId.coerceAtLeast(0L).toString())
        notifyAllSurfaces(context)
    }

    /** Cycles through: Normal (0) -> Mode 1 -> Mode 2 -> ... -> Normal (0). */
    fun cycle(context: Context, step: Int = 1): ModeChoice? {
        val options = listOf<ModeChoice?>(null) + listModes(context)
        if (options.size <= 1) {
            setActiveMode(context, 0L)
            return null
        }
        val currentId = Settings.long(context, Settings.ACTIVE_MODE_ID, 0L)
        val currentIndex = options.indexOfFirst { (it?.id ?: 0L) == currentId }.let {
            if (it < 0) 0 else it
        }
        val nextIndex = ((currentIndex + step) % options.size + options.size) % options.size
        val next = options[nextIndex]
        setActiveMode(context, next?.id ?: 0L)
        return next
    }

    fun notifyAllSurfaces(context: Context) {
        WatchdogService.ensureRunning(context)
        WatchdogService.requestTileRefresh(context)
        requestModeTileRefresh(context)
        ReplyXWidgetProvider.refreshAll(context)
        ReplyXModeWidgetProvider.refreshAll(context)
    }

    fun requestModeTileRefresh(context: Context) {
        try {
            TileService.requestListeningState(
                context,
                ComponentName(context, ReplyXModeTileService::class.java),
            )
        } catch (_: Exception) {
            // Safe no-op when Quick Settings tile is unsupported or unpinned.
        }
    }
}
