package cc.ubermensch.ctm

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar

class RuleEngineLogicTest {

    @Test
    fun `quiet and time windows handle daytime and overnight wraps`() {
        assertTrue(Settings.inMinuteWindow(10 * 60, 9 * 60, 17 * 60))
        assertFalse(Settings.inMinuteWindow(17 * 60, 9 * 60, 17 * 60))
        assertTrue(Settings.inMinuteWindow(23 * 60 + 30, 22 * 60, 6 * 60))
        assertTrue(Settings.inMinuteWindow(5 * 60 + 59, 22 * 60, 6 * 60))
        assertFalse(Settings.inMinuteWindow(12 * 60, 22 * 60, 6 * 60))
        assertFalse(Settings.inMinuteWindow(12 * 60, 9 * 60, 9 * 60))
    }

    @Test
    fun `detects shadowed and degenerate rules`() {
        val broad = StoredRule(
            id = 1,
            position = 0,
            enabled = true,
            name = "Broad Rule",
            attemptMin = null,
            attemptMax = null,
            timeStart = null,
            timeEnd = null,
            daysOfWeek = null,
            allowInQuietHours = false,
            pausedUntil = null,
            specificNumbers = emptyList(),
            contactFilter = "any",
            channel = Db.CHANNEL_SMS,
            delaySeconds = null,
            messages = listOf("Hello"),
        )
        val shadowed = broad.copy(id = 2, position = 1, name = "Narrow Rule", attemptMin = 2, attemptMax = 2)
        val badTime = broad.copy(id = 3, position = 2, name = "Zero Window", timeStart = 600, timeEnd = 600, enabled = true)

        val conflicts = RuleEngine.detectConflicts(listOf(broad, shadowed, badTime))
        assertTrue(conflicts.any { it.contains("Broad Rule") && it.contains("Narrow Rule") })
        assertTrue(conflicts.any { it.contains("Zero Window") })
    }

    @Test
    fun `parses days and weekdays accurately`() {
        assertEquals(setOf(1, 3, 5), RuleEngine.parseDays("5, 1, 3, 9, 0"))
        assertNull(RuleEngine.parseDays(" "))
        assertEquals(1, RuleEngine.calendarToIsoWeekday(Calendar.MONDAY))
        assertEquals(7, RuleEngine.calendarToIsoWeekday(Calendar.SUNDAY))
    }
}
