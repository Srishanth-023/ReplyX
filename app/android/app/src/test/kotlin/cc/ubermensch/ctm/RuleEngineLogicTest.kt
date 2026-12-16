package cc.ubermensch.ctm

import android.content.Context
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.util.Calendar

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class RuleEngineLogicTest {

    private lateinit var context: Context

    @Before
    fun setUp() {
        Db.resetForTest()
        context = RuntimeEnvironment.getApplication()
        context.deleteDatabase("autoreply.db")
    }

    @After
    fun tearDown() {
        Db.resetForTest()
        context.deleteDatabase("autoreply.db")
    }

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
    fun `detects shadowed overlapping degenerate and inverted rules`() {
        val broad = StoredRule(
            id = 1,
            position = 0,
            enabled = true,
            name = "Workday",
            attemptMin = null,
            attemptMax = null,
            timeStart = 9 * 60,
            timeEnd = 17 * 60,
            daysOfWeek = null,
            allowInQuietHours = false,
            pausedUntil = null,
            specificNumbers = emptyList(),
            contactFilter = "any",
            channel = Db.CHANNEL_SMS,
            delaySeconds = null,
            messages = listOf("Hello"),
        )
        val innerWindow = broad.copy(id = 2, position = 1, name = "Lunch", timeStart = 12 * 60, timeEnd = 13 * 60)
        val badTime = broad.copy(id = 3, position = 2, name = "Zero Window", timeStart = 600, timeEnd = 600)
        val invertedRange = broad.copy(id = 4, position = 3, name = "Inverted", attemptMin = 4, attemptMax = 2)

        val conflicts = RuleEngine.detectConflicts(listOf(broad, innerWindow, badTime, invertedRange))
        assertTrue(conflicts.any { it.contains("Workday") && it.contains("Lunch") })
        assertTrue(conflicts.any { it.contains("Zero Window") })
        assertTrue(conflicts.any { it.contains("Inverted") })
    }

    @Test
    fun `parses days and simulates dry-run without mutating database`() {
        assertEquals(setOf(1, 3, 5), RuleEngine.parseDays("5, 1, 3, 9, 0"))
        assertNull(RuleEngine.parseDays(" "))
        assertEquals(1, RuleEngine.calendarToIsoWeekday(Calendar.MONDAY))
        assertEquals(7, RuleEngine.calendarToIsoWeekday(Calendar.SUNDAY))

        val db = Db.get(context)
        db.setSetting(Settings.DEFAULT_COUNTRY_CODE, "91")
        db.setSetting(Settings.DEFAULT_SMS_MESSAGE, "Hi {name}, busy for {attempt}th try")

        val callsBefore = db.readableDatabase.rawQuery("SELECT COUNT(*) FROM missed_calls", null)
            .use { c -> c.moveToFirst(); c.getInt(0) }
        val sim = RuleEngine.simulate(
            context = context,
            rawNumber = "09876543210",
            attemptOverride = 2,
            atMs = 1_700_000_000_000L,
            knownOverride = false,
        )
        val callsAfter = db.readableDatabase.rawQuery("SELECT COUNT(*) FROM missed_calls", null)
            .use { c -> c.moveToFirst(); c.getInt(0) }

        assertEquals(callsBefore, callsAfter)
        assertEquals("send", sim.getString("decision"))
        assertNotNull(sim.getJSONArray("renderedMessages").getJSONObject(0).getString("body"))
    }
}
