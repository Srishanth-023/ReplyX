package arm.sri.cbe

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.UserManager
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class ReceiverHardeningTest {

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
    fun `receivers safely ignore broadcasts when credential-encrypted storage is locked`() {
        val um = context.getSystemService(UserManager::class.java)
        Shadows.shadowOf(um).setUserUnlocked(false)

        // Should return immediately without throwing on locked storage
        AutoModeReceiver().onReceive(context, Intent(AutoModes.ACTION_TICK))
        DailySummaryReceiver().onReceive(context, Intent("arm.sri.cbe.DAILY_SUMMARY"))
        MissedCallAlarmReceiver().onReceive(
            context,
            Intent(MissedCallAlarmReceiver.ACTION_DISPATCH)
                .putExtra(MissedCallAlarmReceiver.EXTRA_CALL_ID, 1L),
        )
    }

    @Test
    fun `missed call alarm receiver cancels scheduled row off main thread when paused`() {
        val db = Db.get(context)
        db.setSetting(Settings.MASTER_ENABLED, "0")
        val callId = db.writableDatabase.insert("missed_calls", null, ContentValues().apply {
            put("number", "+12125550101")
            put("e164", "12125550101")
            put("occurred_at", System.currentTimeMillis())
            put("state", Db.STATE_SCHEDULED)
        })

        MissedCallAlarmReceiver().onReceive(
            context,
            Intent(MissedCallAlarmReceiver.ACTION_DISPATCH)
                .putExtra(MissedCallAlarmReceiver.EXTRA_CALL_ID, callId),
        )

        // Wait for AppExecutors.io worker to finish goAsync task
        val deadline = System.currentTimeMillis() + 5_000L
        var state = Db.STATE_SCHEDULED
        while (System.currentTimeMillis() < deadline) {
            db.readableDatabase.rawQuery(
                "SELECT state FROM missed_calls WHERE id = ?",
                arrayOf(callId.toString()),
            ).use { c ->
                if (c.moveToFirst()) state = c.getString(0)
            }
            if (state == Db.STATE_CANCELLED) break
            Thread.sleep(25)
        }
        assertEquals(Db.STATE_CANCELLED, state)
    }
}
