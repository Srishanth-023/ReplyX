package arm.sri.cbe

import android.app.Application
import android.content.ContentValues
import android.content.Context
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class ModeSwitcherTest {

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

    @Test
    fun `cycle walks modes alphabetically then returns to normal`() {
        val db = Db.get(context).writableDatabase
        listOf("Sleeping" to 1000L, "Focus" to 2000L, "Driving" to 3000L).forEach { (name, at) ->
            db.insert("modes", null, ContentValues().apply {
                put("name", name)
                put("created_at", at)
            })
        }
        ModeSwitcher.setActiveMode(context, 0L)
        assertEquals("Driving", ModeSwitcher.cycle(context, 1)?.name)
        assertEquals("Focus", ModeSwitcher.cycle(context, 1)?.name)
        assertEquals("Sleeping", ModeSwitcher.cycle(context, 1)?.name)
        assertNull(ModeSwitcher.cycle(context, 1))
    }
}
