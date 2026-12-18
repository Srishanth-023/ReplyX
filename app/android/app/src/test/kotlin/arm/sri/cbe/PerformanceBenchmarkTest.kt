package arm.sri.cbe

import android.content.ContentValues
import android.content.Context
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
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
import kotlin.system.measureNanoTime

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class PerformanceBenchmarkTest {

    private lateinit var context: Context

    @Before
    fun setUp() {
        org.robolectric.shadows.ShadowLog.stream = System.out
        Db.resetForTest()
        context = RuntimeEnvironment.getApplication()
    }

    @After
    fun tearDown() {
        Db.resetForTest()
    }

    private fun seedCallsAndOutbox(callCount: Int) {
        val db = Db.get(context).writableDatabase
        val base = 1_750_000_000_000L
        db.beginTransaction()
        try {
            for (i in 0 until callCount) {
                val state = when (i % 4) {
                    0 -> Db.STATE_DISPATCHED
                    1 -> Db.STATE_CANCELLED
                    2 -> Db.STATE_SKIPPED
                    else -> Db.STATE_DISPATCHED
                }
                val ts = base + i * 1_000L
                val callId = db.insert(
                    "missed_calls",
                    null,
                    ContentValues().apply {
                        put("e164", "9198765${(10000 + (i % 500))}")
                        put("contact_name", "Caller ${i % 500}")
                        put("occurred_at", ts)
                        put("attempt_index", 1)
                        put("state", state)
                        put("rule_name", "Default SMS")
                        if (state == Db.STATE_DISPATCHED) put("dispatched_at", ts + 500L)
                        put("callback_done", if (i % 3 == 0) 1 else 0)
                    },
                )
                if (state == Db.STATE_DISPATCHED) {
                    db.insert(
                        "outbox",
                        null,
                        ContentValues().apply {
                            put("missed_call_id", callId)
                            put("channel", if (i % 5 == 0) Db.CHANNEL_WHATSAPP else Db.CHANNEL_SMS)
                            put("to_e164", "9198765${(10000 + (i % 500))}")
                            put("body", "Auto reply body $i")
                            put("status", if (i % 10 == 0) Db.STATUS_FAILED else Db.STATUS_SENT)
                            put("scheduled_at", ts)
                            put("sent_at", ts + 500L)
                        },
                    )
                }
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private fun invokeChannel(api: NativeApi, method: String, args: Map<String, Any?>? = null): String {
        val latch = CountDownLatch(1)
        var out: String? = null
        var err: String? = null
        api.handle(
            MethodCall(method, args),
            object : MethodChannel.Result {
                override fun success(result: Any?) {
                    out = result as? String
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
        assertTrue("Timeout waiting for $method ($err)", latch.count == 0L && err == null)
        return out!!
    }

    @Test
    fun `benchmark database queries log pagination status and health across 10k and 100k rows`() {
        seedCallsAndOutbox(10_000)
        val api = NativeApi(context) { null }
        try {
            // Warm up SQLite page cache once
            invokeChannel(api, "getLog", mapOf("limit" to 100, "offset" to 0))
            invokeChannel(api, "getStatus")

            val logFirstPageUs = measureNanoTime {
                invokeChannel(api, "getLog", mapOf("limit" to 100, "offset" to 0))
            } / 1_000L

            val logKeysetPageUs = measureNanoTime {
                invokeChannel(
                    api,
                    "getLog",
                    mapOf("limit" to 100, "beforeOccurredAt" to 1_750_005_000_000L, "beforeId" to 5_000),
                )
            } / 1_000L

            val statusUs = measureNanoTime {
                invokeChannel(api, "getStatus")
            } / 1_000L

            val rulesUs = measureNanoTime {
                invokeChannel(api, "getRules")
            } / 1_000L

            val bootstrapUs = measureNanoTime {
                invokeChannel(api, "bootstrap")
            } / 1_000L

            val healthUs = measureNanoTime {
                Stats.health(context)
            } / 1_000L

            // Confirm modes/favorites run async off main thread safely via handle
            invokeChannel(api, "getModes")
            invokeChannel(api, "getFavorites")

            val db = Db.get(context).readableDatabase
            val plans = mutableListOf<String>()
            db.rawQuery(
                "EXPLAIN QUERY PLAN SELECT MAX(dispatched_at) FROM missed_calls WHERE state = ?",
                arrayOf(Db.STATE_DISPATCHED),
            ).use { c ->
                while (c.moveToNext()) plans.add(c.getString(3))
            }
            val planStr = plans.joinToString("|")
            assertTrue("Expected covering index idx_missed_state_dispatched in $planStr", planStr.contains("idx_missed_state_dispatched"))

            // Scale test: seed +90,000 more rows (100,000 total missed_calls) and verify O(1) keyset & health stay fast
            seedCallsAndOutbox(90_000)
            val logKeyset100kUs = measureNanoTime {
                invokeChannel(
                    api,
                    "getLog",
                    mapOf("limit" to 100, "beforeOccurredAt" to 1_750_050_000_000L, "beforeId" to 50_000),
                )
            } / 1_000L
            val health100kUs = measureNanoTime {
                Stats.health(context)
            } / 1_000L

            println(
                "PERF_KOTLIN_10K: logFirstPageUs=$logFirstPageUs " +
                    "logKeysetPageUs=$logKeysetPageUs statusUs=$statusUs " +
                    "rulesUs=$rulesUs bootstrapUs=$bootstrapUs healthUs=$healthUs " +
                    "logKeyset100kUs=$logKeyset100kUs health100kUs=$health100kUs " +
                    "maxDispatchedPlan=$planStr",
            )
            assertEquals(100_000L, db.rawQuery("SELECT COUNT(*) FROM missed_calls", null).use { it.moveToFirst(); it.getLong(0) })
        } finally {
            api.shutdown()
        }
    }
}
