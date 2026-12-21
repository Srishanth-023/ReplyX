package arm.sri.cbe

import android.app.Application
import android.content.ContentValues
import android.content.Context
import org.junit.After
import org.junit.Assert.assertEquals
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
class AutoModesTest {

    private lateinit var context: Context

    @Before
    fun setUp() {
        Db.resetForTest()
        context = RuntimeEnvironment.getApplication()
        context.deleteDatabase("autoreply.db")
        Shadows.shadowOf(context as Application).grantPermissions(
            android.Manifest.permission.READ_PHONE_STATE,
            android.Manifest.permission.READ_CALL_LOG,
            android.Manifest.permission.SEND_SMS,
        )
    }

    @After
    fun tearDown() {
        Db.resetForTest()
        context.deleteDatabase("autoreply.db")
    }

    private fun mode(name: String): Long =
        Db.get(context).writableDatabase.insert("modes", null, ContentValues().apply {
            put("name", name)
            put("created_at", 1L)
        })

    @Test
    fun `car connection applies driving mode and reverts only what it applied`() {
        val db = Db.get(context)
        val driving = mode("Driving")
        db.setSetting(Settings.DRIVING_MODE_ENABLED, "1")
        db.setSetting(Settings.DRIVING_MODE_ID, driving.toString())
        db.setSetting(Settings.DRIVING_BT_ADDRESS, "AA:BB:CC:DD:EE:FF")

        AutoModes.setDrivingConnected(context, true)
        assertEquals(driving, Settings.long(context, Settings.ACTIVE_MODE_ID, 0L))

        AutoModes.setDrivingConnected(context, false)
        assertEquals(0L, Settings.long(context, Settings.ACTIVE_MODE_ID, 0L))
    }

    @Test
    fun `manual mode is not overridden or reverted`() {
        val db = Db.get(context)
        val driving = mode("Driving")
        val sleeping = mode("Sleeping")
        db.setSetting(Settings.DRIVING_MODE_ENABLED, "1")
        db.setSetting(Settings.DRIVING_MODE_ID, driving.toString())
        db.setSetting(Settings.DRIVING_BT_ADDRESS, "AA:BB:CC:DD:EE:FF")

        ModeSwitcher.setActiveMode(context, sleeping)
        AutoModes.setDrivingConnected(context, true)
        assertEquals(sleeping, Settings.long(context, Settings.ACTIVE_MODE_ID, 0L))
        AutoModes.setDrivingConnected(context, false)
        assertEquals(sleeping, Settings.long(context, Settings.ACTIVE_MODE_ID, 0L))
    }

    @Test
    fun `return_time and day placeholders render`() {
        val data = TemplateEngine.ContextData(
            contactName = "Sam Lee", nowMs = 0L, attemptIndex = 1,
            callbackEtaMinutes = 30, availabilityReason = "busy",
        )
        val out = TemplateEngine.render("Hi {name}, back by {return_time} this {day}", data)
        assertTrue(out.startsWith("Hi Sam, back by "))
        assertTrue(!out.contains("{"))
    }
}
