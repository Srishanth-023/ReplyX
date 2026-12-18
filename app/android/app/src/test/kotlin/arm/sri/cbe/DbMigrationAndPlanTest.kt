package arm.sri.cbe

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class DbMigrationAndPlanTest {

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
    fun `migrates authentic v1 database through v5 preserving rules calls outbox and WhatsApp channels`() {
        // Construct authentic v1 schema recovered from repository commit 61003a7.
        val v1Helper = object : SQLiteOpenHelper(context, "autoreply.db", null, 1) {
            override fun onCreate(db: SQLiteDatabase) {
                db.execSQL(
                    """
                    CREATE TABLE rules (
                      id             INTEGER PRIMARY KEY AUTOINCREMENT,
                      position       INTEGER NOT NULL,
                      enabled        INTEGER NOT NULL DEFAULT 1,
                      name           TEXT NOT NULL,
                      attempt_min    INTEGER,
                      attempt_max    INTEGER,
                      time_start     INTEGER,
                      time_end       INTEGER,
                      contact_filter TEXT NOT NULL DEFAULT 'any',
                      channel        TEXT NOT NULL,
                      delay_seconds  INTEGER
                    )
                    """.trimIndent()
                )
                db.execSQL(
                    """
                    CREATE TABLE rule_messages (
                      id       INTEGER PRIMARY KEY AUTOINCREMENT,
                      rule_id  INTEGER NOT NULL REFERENCES rules(id) ON DELETE CASCADE,
                      position INTEGER NOT NULL,
                      body     TEXT NOT NULL
                    )
                    """.trimIndent()
                )
                db.execSQL(
                    """
                    CREATE TABLE missed_calls (
                      id             INTEGER PRIMARY KEY AUTOINCREMENT,
                      number         TEXT,
                      e164           TEXT,
                      contact_name   TEXT,
                      occurred_at    INTEGER NOT NULL,
                      attempt_index  INTEGER,
                      state          TEXT NOT NULL,
                      cancel_reason  TEXT,
                      rule_id        INTEGER,
                      rule_name      TEXT,
                      dispatched_at  INTEGER
                    )
                    """.trimIndent()
                )
                db.execSQL(
                    """
                    CREATE TABLE outbox (
                      id             INTEGER PRIMARY KEY AUTOINCREMENT,
                      missed_call_id INTEGER REFERENCES missed_calls(id) ON DELETE CASCADE,
                      rule_id        INTEGER,
                      message_index  INTEGER NOT NULL DEFAULT 0,
                      channel        TEXT NOT NULL,
                      to_e164        TEXT NOT NULL,
                      body           TEXT NOT NULL,
                      status         TEXT NOT NULL,
                      error          TEXT,
                      scheduled_at   INTEGER NOT NULL,
                      sent_at        INTEGER,
                      delivered_at   INTEGER
                    )
                    """.trimIndent()
                )
                db.execSQL("CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)")
                db.execSQL("CREATE TABLE number_list (id INTEGER PRIMARY KEY AUTOINCREMENT, e164 TEXT NOT NULL UNIQUE, note TEXT)")
                db.execSQL("CREATE TABLE health_events (id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, detail TEXT, created_at INTEGER NOT NULL)")

                // Populate historical v1 user data including legacy +90 default & WhatsApp rules.
                db.insert("settings", null, ContentValues().apply {
                    put("key", Settings.DEFAULT_COUNTRY_CODE)
                    put("value", "90")
                })
                val ruleId = db.insert("rules", null, ContentValues().apply {
                    put("position", 0)
                    put("enabled", 1)
                    put("name", "Custom VIP rule")
                    put("channel", Db.CHANNEL_BOTH)
                    put("delay_seconds", 45)
                })
                db.insert("rule_messages", null, ContentValues().apply {
                    put("rule_id", ruleId)
                    put("position", 0)
                    put("body", "VIP reply text")
                })
                val callId = db.insert("missed_calls", null, ContentValues().apply {
                    put("number", "+919876543210")
                    put("e164", "919876543210")
                    put("occurred_at", 1_700_000_000_000L)
                    put("state", Db.STATE_DISPATCHED)
                    put("rule_id", ruleId)
                    put("rule_name", "Custom VIP rule")
                })
                db.insert("outbox", null, ContentValues().apply {
                    put("missed_call_id", callId)
                    put("rule_id", ruleId)
                    put("channel", Db.CHANNEL_WHATSAPP)
                    put("to_e164", "919876543210")
                    put("body", "VIP reply text")
                    put("status", Db.STATUS_SENT)
                    put("scheduled_at", 1_700_000_001_000L)
                })
                db.insert("number_list", null, ContentValues().apply {
                    put("e164", "12125550100")
                    put("note", "Legacy friend")
                })
            }

            override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit
        }
        v1Helper.writableDatabase.close()
        v1Helper.close()

        // Upgrade via production Db helper (v1 -> v5)
        val upgraded = Db.get(context)
        val db = upgraded.readableDatabase
        assertEquals(Db.VERSION, db.version)

        // Verify PRAGMAs active
        db.rawQuery("PRAGMA foreign_keys", null).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals(1, c.getInt(0))
        }

        // Verify preserved rules, messages, WhatsApp outbox row, and legacy settings
        assertEquals("90", upgraded.getSetting(Settings.DEFAULT_COUNTRY_CODE, ""))
        assertEquals("1", upgraded.getSetting(Settings.WHATSAPP_ENABLED, ""))
        assertEquals("0", upgraded.getSetting(Settings.WHATSAPP_FALLBACK_TO_SMS, ""))
        assertNotEquals(Settings.WA_MODE_DEVICE, upgraded.getSetting(Settings.WHATSAPP_MODE, ""))
        val rules = RuleEngine.loadOrderedRules(context, enabledOnly = false)
        assertEquals(1, rules.size)
        assertEquals("Custom VIP rule", rules[0].name)
        assertEquals(Db.CHANNEL_BOTH, rules[0].channel)
        assertEquals(listOf("VIP reply text"), rules[0].messages)

        db.rawQuery("SELECT channel, to_e164, parts_total, dispatch_uid FROM outbox", null).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals(Db.CHANNEL_WHATSAPP, c.getString(0))
            assertEquals("919876543210", c.getString(1))
            assertEquals(1, c.getInt(2))
        }

        db.rawQuery("SELECT e164 FROM number_list", null).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals("12125550100", c.getString(0))
        }
    }

    @Test
    fun `verifies indexed query plans and keyset pagination performance on 10k rows`() {
        val db = Db.get(context).writableDatabase
        val base = 1_700_000_000_000L
        db.beginTransaction()
        try {
            val callStmt = db.compileStatement(
                "INSERT INTO missed_calls(number, e164, occurred_at, state, callback_done) VALUES (?, ?, ?, ?, ?)"
            )
            val outStmt = db.compileStatement(
                "INSERT INTO outbox(missed_call_id, channel, to_e164, body, status, scheduled_at, sent_at) VALUES (?, ?, ?, ?, ?, ?, ?)"
            )
            for (i in 1..10_000) {
                val ts = base + i * 1000L
                val e164 = "9198765${(10000 + (i % 500)).toString()}"
                callStmt.bindString(1, "+$e164")
                callStmt.bindString(2, e164)
                callStmt.bindLong(3, ts)
                callStmt.bindString(4, Db.STATE_DISPATCHED)
                callStmt.bindLong(5, if (i % 10 == 0) 0L else 1L)
                val callId = callStmt.executeInsert()

                outStmt.bindLong(1, callId)
                outStmt.bindString(2, Db.CHANNEL_SMS)
                outStmt.bindString(3, e164)
                outStmt.bindString(4, "Msg $i")
                outStmt.bindString(5, Db.STATUS_SENT)
                outStmt.bindLong(6, ts + 500)
                outStmt.bindLong(7, ts + 800)
                outStmt.executeInsert()
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }

        fun queryPlan(sql: String): String {
            val parts = mutableListOf<String>()
            db.rawQuery("EXPLAIN QUERY PLAN $sql", null).use { c ->
                while (c.moveToNext()) parts.add(c.getString(3))
            }
            return parts.joinToString(" | ")
        }

        val logPlan = queryPlan(
            "SELECT * FROM missed_calls mc WHERE (mc.occurred_at < 1700005000000 OR (mc.occurred_at = 1700005000000 AND mc.id < 5000)) ORDER BY mc.occurred_at DESC, mc.id DESC LIMIT 100"
        )
        assertTrue("Expected index usage in logPlan, got: $logPlan", logPlan.contains("INDEX", ignoreCase = true))

        val dedupePlan = queryPlan(
            "SELECT COUNT(*) FROM outbox WHERE to_e164 = '919876510001' AND status IN ('sent') AND sent_at >= 1700000000000"
        )
        assertTrue("Expected index usage in dedupePlan, got: $dedupePlan", dedupePlan.contains("idx_outbox_dedupe", ignoreCase = true) || dedupePlan.contains("idx_outbox_status_sent", ignoreCase = true))

        val cbPlan = queryPlan(
            "SELECT COUNT(*) FROM missed_calls WHERE callback_done = 0 AND e164 IS NOT NULL AND occurred_at >= 1700000000000"
        )
        assertTrue("Expected idx_missed_cb_time in cbPlan, got: $cbPlan", cbPlan.contains("idx_missed_cb_time", ignoreCase = true))

        // Measure keyset tail page query latency at 10k rows
        val startNs = System.nanoTime()
        db.rawQuery(
            "SELECT id, occurred_at FROM missed_calls WHERE occurred_at < ? ORDER BY occurred_at DESC, id DESC LIMIT 100",
            arrayOf((base + 1_000_000L).toString()),
        ).use { c ->
            var n = 0
            while (c.moveToNext()) n++
            assertEquals(100, n)
        }
        val keysetMs = (System.nanoTime() - startNs) / 1_000_000.0
        assertTrue("Keyset 10k query took ${keysetMs}ms", keysetMs < 250.0)
    }
}
