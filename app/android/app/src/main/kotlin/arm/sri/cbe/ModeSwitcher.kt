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
        val templateBody: String? = null,
    )

    fun listModes(context: Context): List<ModeChoice> {
        val out = mutableListOf<ModeChoice>()
        Db.get(context).readableDatabase.rawQuery(
            """
            SELECT m.id, m.name, t.body
            FROM modes m
            LEFT JOIN message_templates t ON t.mode_id = m.id
            ORDER BY m.name COLLATE NOCASE ASC, m.id ASC
            """.trimIndent(),
            null,
        ).use { c ->
            while (c.moveToNext()) {
                out.add(
                    ModeChoice(
                        id = c.getLong(0),
                        name = c.getString(1),
                        templateBody = if (c.isNull(2)) null else c.getString(2),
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
            """
            SELECT m.id, m.name, t.body
            FROM modes m
            LEFT JOIN message_templates t ON t.mode_id = m.id
            WHERE m.id = ?
            LIMIT 1
            """.trimIndent(),
            arrayOf(activeId.toString()),
        ).use { c ->
            if (!c.moveToFirst()) null
            else ModeChoice(c.getLong(0), c.getString(1), if (c.isNull(2)) null else c.getString(2))
        }
    }

    fun setActiveMode(context: Context, modeId: Long) {
        AutomationState.selectMode(context, modeId)
    }

    /** Cycles through: Normal (0) -> Mode 1 -> Mode 2 -> ... -> Normal (0). */
    fun cycle(context: Context, step: Int = 1): ModeChoice? =
        AutomationState.cycleMode(context, step).activeMode

    fun notifyAllSurfaces(context: Context) {
        AutomationState.notifyAllSurfaces(context)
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
