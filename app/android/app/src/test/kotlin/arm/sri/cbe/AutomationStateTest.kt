package arm.sri.cbe

import android.app.Application
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class AutomationStateTest {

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

    private fun grantCorePermissions() {
        Shadows.shadowOf(context as Application).grantPermissions(
            android.Manifest.permission.READ_PHONE_STATE,
            android.Manifest.permission.READ_CALL_LOG,
            android.Manifest.permission.SEND_SMS,
        )
    }

    private fun insertMode(name: String): Long =
        Db.get(context).writableDatabase.insert("modes", null, ContentValues().apply {
            put("name", name)
            put("created_at", System.currentTimeMillis())
        })

    @Test
    fun `missing permissions blocks activation and reports accurate status`() {
        val meetingId = insertMode("Meeting")
        Db.get(context).setSetting(Settings.MASTER_ENABLED, "1")

        val snap = AutomationState.evaluate(context)
        assertEquals(AutomationState.OperationalStatus.PERMISSIONS_MISSING, snap.operationalStatus)
        assertFalse(snap.canOperate)
        assertEquals("/permissions", snap.actionRoute)

        val modeAttempt = AutomationState.selectMode(context, meetingId)
        assertFalse(modeAttempt.ok)
        assertEquals("permissions_missing", modeAttempt.reason)
        assertEquals(0L, Settings.long(context, Settings.ACTIVE_MODE_ID, 0L))

        val enableAttempt = AutomationState.setMasterEnabled(context, true)
        assertFalse(enableAttempt.ok)
        assertEquals("permissions_missing", enableAttempt.reason)
    }

    @Test
    fun `mode selection validates existence and notifies state listeners`() {
        grantCorePermissions()
        val drivingId = insertMode("Driving")
        val meetingId = insertMode("Meeting")
        var notifications = 0
        val listener = object : AutomationState.Listener {
            override fun onStateChanged() {
                notifications++
            }
        }
        AutomationState.addListener(listener)
        try {
            val selectMeeting = AutomationState.selectMode(context, meetingId)
            assertTrue(selectMeeting.ok)
            assertEquals(meetingId, selectMeeting.snapshot.activeModeId)
            assertEquals("Meeting", selectMeeting.activeMode?.name)
            assertTrue(notifications >= 1)

            val missingMode = AutomationState.selectMode(context, 99999L)
            assertFalse(missingMode.ok)
            assertEquals("mode_not_found", missingMode.reason)
            assertEquals(meetingId, Settings.long(context, Settings.ACTIVE_MODE_ID, 0L))

            val pauseRes = AutomationState.pauseForOneHour(context)
            assertTrue(pauseRes.ok)
            assertEquals(AutomationState.OperationalStatus.PAUSED_TIMED, pauseRes.snapshot.operationalStatus)

            val resumeRes = AutomationState.resumeNow(context)
            assertTrue(resumeRes.ok)
            assertTrue(resumeRes.snapshot.canOperate)

            val disableRes = AutomationState.setMasterEnabled(context, false)
            assertTrue(disableRes.ok)
            assertEquals(AutomationState.OperationalStatus.DISABLED, disableRes.snapshot.operationalStatus)

            // Re-enable and verify Driving mode is preserved in list
            val reEnable = AutomationState.setMasterEnabled(context, true)
            assertTrue(reEnable.ok)
            assertEquals(listOf(drivingId, meetingId), reEnable.snapshot.modes.map { it.id })
        } finally {
            AutomationState.removeListener(listener)
        }
    }

    @Test
    fun `widget size classification and broadcast auth`() {
        assertEquals(
            ReplyXWidgetProvider.Companion.WidgetSize.COMPACT,
            ReplyXWidgetProvider.classifySize(180, 60),
        )
        assertEquals(
            ReplyXWidgetProvider.Companion.WidgetSize.MEDIUM,
            ReplyXWidgetProvider.classifySize(280, 72),
        )
        assertEquals(
            ReplyXWidgetProvider.Companion.WidgetSize.EXPANDED,
            ReplyXWidgetProvider.classifySize(280, 140),
        )

        val forged = Intent("arm.sri.cbe.WIDGET_TOGGLE_AUTOMATION")
        assertFalse(WidgetAuth.isTrusted(context, forged))
        val signed = WidgetAuth.sign(context, Intent("arm.sri.cbe.WIDGET_TOGGLE_AUTOMATION"))
        assertTrue(WidgetAuth.isTrusted(context, signed))
    }
}
