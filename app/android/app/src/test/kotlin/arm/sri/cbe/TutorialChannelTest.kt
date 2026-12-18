package arm.sri.cbe

import android.content.Context
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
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
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class TutorialChannelTest {

    private lateinit var context: Context
    private lateinit var channel: TutorialChannel

    @Before
    fun setUp() {
        Db.resetForTest()
        context = RuntimeEnvironment.getApplication()
        TutorialChannel.resetRaw(context)
        channel = TutorialChannel(context)
    }

    @After
    fun tearDown() {
        channel.unregister()
        TutorialChannel.resetRaw(context)
        Db.resetForTest()
    }

    private fun invoke(method: String, args: Map<String, Any?>? = null): Any? {
        val latch = CountDownLatch(1)
        var value: Any? = null
        var err: String? = null
        channel.onMethodCall(
            MethodCall(method, args),
            object : MethodChannel.Result {
                override fun success(result: Any?) {
                    value = result
                    latch.countDown()
                }
                override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
                    err = "$errorCode: $errorMessage"
                    latch.countDown()
                }
                override fun notImplemented() {
                    err = "notImplemented"
                    latch.countDown()
                }
            },
        )
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
        while (latch.count > 0 && System.nanoTime() < deadline) {
            Shadows.shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(2)
        }
        assertTrue("Timeout on $method ($err)", latch.count == 0L && err == null)
        return value
    }

    @Test
    fun `load save and reset tutorial progress never alter production database settings`() {
        val db = Db.get(context)
        db.setSetting(Settings.DEFAULT_SMS_MESSAGE, "Production user message")
        db.setSetting(Settings.MASTER_ENABLED, "1")

        val initialRaw = invoke("loadProgress") as String
        val initialJson = JSONObject(initialRaw)
        assertFalse(initialJson.getBoolean("initialized"))

        val payload = JSONObject()
            .put("version", 1)
            .put("catalogVersion", 1)
            .put("completed", false)
            .put("skipped", false)
            .put("activeTutorialId", "essential_walkthrough")
            .put("activeStepId", "master_switch")
            .toString()

        assertEquals(true, invoke("saveProgress", mapOf("json" to payload)))

        val loaded = JSONObject(invoke("loadProgress") as String)
        assertTrue(loaded.getBoolean("initialized"))
        assertEquals("essential_walkthrough", loaded.getString("activeTutorialId"))
        assertEquals("master_switch", loaded.getString("activeStepId"))

        assertEquals(true, invoke("resetProgress"))
        val afterReset = JSONObject(invoke("loadProgress") as String)
        assertFalse(afterReset.getBoolean("initialized"))

        // Production SQLite state stays completely untouched across tutorial reset.
        assertEquals("Production user message", db.getSetting(Settings.DEFAULT_SMS_MESSAGE, ""))
        assertEquals("1", db.getSetting(Settings.MASTER_ENABLED, ""))
    }
}
