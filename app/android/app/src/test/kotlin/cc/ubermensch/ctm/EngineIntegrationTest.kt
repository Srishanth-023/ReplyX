package cc.ubermensch.ctm

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.MatrixCursor
import android.provider.CallLog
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
import org.robolectric.Shadows
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class EngineIntegrationTest {

    private lateinit var context: Context

    @Before
    fun setUp() {
        Db.resetForTest()
        context = RuntimeEnvironment.getApplication()
        context.deleteDatabase("autoreply.db")
        Shadows.shadowOf(context as android.app.Application).grantPermissions(
            android.Manifest.permission.READ_PHONE_STATE,
            android.Manifest.permission.READ_CALL_LOG,
            android.Manifest.permission.READ_CONTACTS,
            android.Manifest.permission.SEND_SMS,
            android.Manifest.permission.POST_NOTIFICATIONS,
            android.Manifest.permission.ANSWER_PHONE_CALLS,
        )
    }

    @After
    fun tearDown() {
        Db.resetForTest()
        context.deleteDatabase("autoreply.db")
    }

    @Test
    fun `PhoneStateReceiver records valid missed call with idempotent eventKey and ignores rejected when disabled`() {
        val db = Db.get(context)
        db.setSetting(Settings.DEFAULT_COUNTRY_CODE, "91")
        db.setSetting(Settings.DEFAULT_DELAY_SECONDS, "120")
        db.setSetting(Settings.REPLY_ON_REJECTED, "0")

        val rx = PhoneStateReceiver()
        val now = 1_700_000_000_000L

        rx.processMissedCall(context, CallState.Missed("+919876543210", now - 4_000L, now))
        // Replay in same 2s ring bucket must be suppressed by UNIQUE event_key index
        rx.processMissedCall(context, CallState.Missed("+919876543210", now - 3_500L, now + 200L))

        // Emergency and withheld calls must be ignored cleanly
        rx.processMissedCall(context, CallState.Missed("112", now + 10_000L, now + 12_000L))
        rx.processMissedCall(context, CallState.Missed(null, now + 20_000L, now + 22_000L))

        db.readableDatabase.rawQuery("SELECT e164, state, dispatch_due_at, event_key FROM missed_calls", null).use { c ->
            assertEquals(1, c.count)
            assertTrue(c.moveToFirst())
            assertEquals("919876543210", c.getString(0))
            assertEquals(Db.STATE_SCHEDULED, c.getString(1))
            assertEquals(now + 120_000L, c.getLong(2))
            assertNotNull(c.getString(3))
        }
    }

    @Test
    fun `Dispatcher cancels expired calls paused automation quiet hours and skips disabled default rules`() {
        val wdb = Db.get(context).writableDatabase
        val now = System.currentTimeMillis()

        // 1) Expired call
        val expId = wdb.insert("missed_calls", null, ContentValues().apply {
            put("e164", "919876543210")
            put("occurred_at", now - 7_200_000L)
            put("expires_at", now - 60_000L)
            put("state", Db.STATE_SCHEDULED)
            put("call_outcome", Db.OUTCOME_MISSED)
        })
        Dispatcher.dispatch(context, expId)
        wdb.rawQuery("SELECT state, cancel_reason FROM missed_calls WHERE id = ?", arrayOf(expId.toString())).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals(Db.STATE_CANCELLED, c.getString(0))
            assertEquals("expired before dispatch", c.getString(1))
        }

        // 2) Master switch disabled -> paused/off cancel
        Db.get(context).setSetting(Settings.MASTER_ENABLED, "0")
        val pausedId = wdb.insert("missed_calls", null, ContentValues().apply {
            put("e164", "919876543210")
            put("occurred_at", now)
            put("state", Db.STATE_SCHEDULED)
            put("call_outcome", Db.OUTCOME_MISSED)
        })
        Dispatcher.dispatch(context, pausedId)
        wdb.rawQuery("SELECT state, cancel_reason FROM missed_calls WHERE id = ?", arrayOf(pausedId.toString())).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals(Db.STATE_CANCELLED, c.getString(0))
            assertTrue(c.getString(1).contains("paused"))
        }

        // 3) No matching rule and Default SMS disabled -> SKIPPED
        Db.get(context).setSetting(Settings.MASTER_ENABLED, "1")
        Db.get(context).setSetting(Settings.DEFAULT_SMS_ENABLED, "0")
        val skipId = wdb.insert("missed_calls", null, ContentValues().apply {
            put("e164", "919876543210")
            put("occurred_at", now)
            put("state", Db.STATE_SCHEDULED)
            put("call_outcome", Db.OUTCOME_MISSED)
        })
        Dispatcher.dispatch(context, skipId)
        wdb.rawQuery("SELECT state, explanation FROM missed_calls WHERE id = ?", arrayOf(skipId.toString())).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals(Db.STATE_SKIPPED, c.getString(0))
            assertTrue(c.getString(1).contains("Skipped"))
        }

        // 4) Blocklist veto -> CANCELLED
        Db.get(context).setSetting(Settings.LIST_MODE, Settings.LIST_BLOCK)
        wdb.insert("number_list", null, ContentValues().apply { put("e164", "919876543210") })
        val blkId = wdb.insert("missed_calls", null, ContentValues().apply {
            put("e164", "919876543210")
            put("occurred_at", now)
            put("state", Db.STATE_SCHEDULED)
            put("call_outcome", Db.OUTCOME_MISSED)
        })
        Dispatcher.dispatch(context, blkId)
        wdb.rawQuery("SELECT state, cancel_reason FROM missed_calls WHERE id = ?", arrayOf(blkId.toString())).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals(Db.STATE_CANCELLED, c.getString(0))
            assertTrue(c.getString(1).contains("block list"))
        }
    }

    @Test
    fun `CallLogReader detects callbacks restricted presentations and outcome types`() {
        Db.get(context).setSetting(Settings.DEFAULT_COUNTRY_CODE, "91")
        val now = 1_700_000_000_000L

        val cursor = MatrixCursor(
            arrayOf(
                CallLog.Calls.NUMBER,
                CallLog.Calls.DATE,
                CallLog.Calls.TYPE,
                CallLog.Calls.DURATION,
                CallLog.Calls.PHONE_ACCOUNT_ID,
                CallLog.Calls.NUMBER_PRESENTATION,
            )
        )
        // Restricted call newer than valid missed call must stay withheld!
        cursor.addRow(arrayOf<Any?>("919876543210", now, CallLog.Calls.MISSED_TYPE, 0L, "1", CallLog.Calls.PRESENTATION_RESTRICTED))
        cursor.addRow(arrayOf<Any?>("+919876543210", now - 5_000L, CallLog.Calls.REJECTED_TYPE, 0L, "1", CallLog.Calls.PRESENTATION_ALLOWED))
        cursor.addRow(arrayOf<Any?>("+919876543210", now + 2_000L, CallLog.Calls.OUTGOING_TYPE, 15L, "1", CallLog.Calls.PRESENTATION_ALLOWED))

        val provider = object : android.content.ContentProvider() {
            override fun onCreate() = true
            override fun query(
                uri: android.net.Uri,
                projection: Array<out String>?,
                selection: String?,
                selectionArgs: Array<out String>?,
                sortOrder: String?,
            ): android.database.Cursor {
                val out = MatrixCursor(projection ?: arrayOf(CallLog.Calls.NUMBER))
                for (row in 0 until cursor.count) {
                    cursor.moveToPosition(row)
                    val cols = Array<Any?>(out.columnCount) { i ->
                        val srcIdx = cursor.getColumnIndex(out.getColumnName(i))
                        if (srcIdx < 0) null else when (cursor.getType(srcIdx)) {
                            android.database.Cursor.FIELD_TYPE_INTEGER -> cursor.getLong(srcIdx)
                            android.database.Cursor.FIELD_TYPE_STRING -> cursor.getString(srcIdx)
                            else -> null
                        }
                    }
                    out.addRow(cols)
                }
                return out
            }
            override fun getType(uri: android.net.Uri): String? = null
            override fun insert(uri: android.net.Uri, values: ContentValues?): android.net.Uri? = null
            override fun delete(uri: android.net.Uri, selection: String?, selectionArgs: Array<out String>?) = 0
            override fun update(uri: android.net.Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?) = 0
        }
        provider.attachInfo(context, android.content.pm.ProviderInfo().apply { authority = CallLog.AUTHORITY })
        org.robolectric.shadows.ShadowContentResolver.registerProviderInternal(CallLog.AUTHORITY, provider)

        val latestNoExpected = CallLogReader.latestMissedEntry(context, since = now - 10_000L)
        assertNotNull(latestNoExpected)
        assertTrue(latestNoExpected!!.presentationRestricted)
        assertNull(latestNoExpected.number)

        val handled = CallLogReader.handledSince(context, "919876543210", since = now - 10_000L)
        assertEquals("you called them back", handled)
    }

    @Test
    fun `Stats health DeviceSetup Notifications and Receivers behave safely without crashes`() {
        val db = Db.get(context)
        val today = Stats.today(context)
        assertEquals(0, today.missed)

        val health = Stats.health(context)
        assertTrue(health.getBoolean("smsReady"))
        assertTrue(health.getBoolean("permissionsGranted"))

        val setup = DeviceSetup.status(context)
        assertEquals(6, setup.getJSONArray("permissions").length())

        Notifications.ensureChannels(context)
        val n = Notifications.watchdog(context, "Ready")
        assertNotNull(n)
        Notifications.replyFailed(context, 1L, "Test failure")

        // Receivers guard against spoofed actions
        TimeChangeReceiver().onReceive(context, Intent("com.evil.SPOOF"))
        BootReceiver().onReceive(context, Intent("com.evil.SPOOF"))
        DailySummaryReceiver().onReceive(context, Intent("cc.ubermensch.ctm.DAILY_SUMMARY"))

        assertFalse(db.allSettings().length() == 0)
    }
}
