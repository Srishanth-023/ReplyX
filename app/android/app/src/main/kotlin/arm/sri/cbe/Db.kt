package arm.sri.cbe

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import org.json.JSONArray
import org.json.JSONObject

/**
 * The single store for rules, call history and the outbox.
 *
 * Native code owns this database outright. The alarm that sends a reply can fire when
 * no Flutter engine is alive, so the decision logic has to live here; the UI is a thin
 * client that reads and writes through [NativeApi] rather than opening its own handle.
 */
class Db private constructor(context: Context) :
    SQLiteOpenHelper(context.applicationContext, NAME, null, VERSION) {

    companion object {
        private const val NAME = "autoreply.db"
        const val VERSION = 10

        @Volatile
        private var instance: Db? = null

        fun get(context: Context): Db =
            instance ?: synchronized(this) {
                instance ?: Db(context).also { instance = it }
            }

        internal fun resetForTest() {
            synchronized(this) {
                instance?.close()
                instance = null
            }
        }

        const val STATE_SCHEDULED = "scheduled"
        const val STATE_DISPATCHING = "dispatching"
        const val STATE_CANCELLED = "cancelled"
        const val STATE_DISPATCHED = "dispatched"
        const val STATE_SKIPPED = "skipped"

        const val STATUS_PENDING = "pending"
        const val STATUS_DISPATCHING = "dispatching"
        const val STATUS_SUBMITTED = "submitted"
        const val STATUS_PARTIALLY_SENT = "partially_sent"
        const val STATUS_SENT = "sent"
        const val STATUS_PARTIALLY_DELIVERED = "partially_delivered"
        const val STATUS_DELIVERED = "delivered"
        const val STATUS_FAILED = "failed"
        const val STATUS_CANCELLED = "cancelled"
        const val STATUS_EXPIRED = "expired"

        const val CHANNEL_SMS = "sms"
        const val CHANNEL_WHATSAPP = "whatsapp"
        const val CHANNEL_BOTH = "both"

        const val OUTCOME_MISSED = "missed"
        const val OUTCOME_REJECTED = "rejected"
        const val OUTCOME_UNKNOWN = "unknown"
    }

    override fun onConfigure(db: SQLiteDatabase) {
        db.setForeignKeyConstraintsEnabled(true)
        db.enableWriteAheadLogging()
        // WAL + NORMAL gives crash-safe durability with much faster writes and lower flash wear.
        db.rawQuery("PRAGMA synchronous = NORMAL", null).close()
        db.rawQuery("PRAGMA temp_store = MEMORY", null).close()
        // Cap SQLite page cache at ~4 MiB for low RAM & steady performance.
        db.rawQuery("PRAGMA cache_size = -4000", null).close()
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE rules (
              id                   INTEGER PRIMARY KEY AUTOINCREMENT,
              position             INTEGER NOT NULL,
              enabled              INTEGER NOT NULL DEFAULT 1,
              name                 TEXT NOT NULL,
              attempt_min          INTEGER,
              attempt_max          INTEGER,
              time_start           INTEGER,
              time_end             INTEGER,
              days_of_week         TEXT,
              allow_in_quiet_hours INTEGER NOT NULL DEFAULT 0,
              paused_until         INTEGER,
              specific_numbers     TEXT,
              contact_filter       TEXT NOT NULL DEFAULT 'any',
              channel              TEXT NOT NULL,
              delay_seconds        INTEGER,
              voicemail_enabled    INTEGER NOT NULL DEFAULT 1,
              voicemail_greeting_mode TEXT NOT NULL DEFAULT 'inherit',
              voicemail_text       TEXT,
              voicemail_file_path  TEXT
            )
            """.trimIndent()
        )
        db.execSQL("CREATE INDEX idx_rules_enabled_pos ON rules(enabled, position, id)")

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
        db.execSQL("CREATE INDEX idx_rule_messages ON rule_messages(rule_id, position)")

        db.execSQL(
            """
            CREATE TABLE missed_calls (
              id              INTEGER PRIMARY KEY AUTOINCREMENT,
              number          TEXT,
              e164            TEXT,
              contact_name    TEXT,
              occurred_at     INTEGER NOT NULL,
              attempt_index   INTEGER,
              state           TEXT NOT NULL,
              cancel_reason   TEXT,
              rule_id         INTEGER,
              rule_name       TEXT,
              dispatched_at   INTEGER,
              event_key       TEXT,
              call_outcome    TEXT,
              subscription_id INTEGER,
              expires_at      INTEGER,
              dispatch_due_at INTEGER,
              callback_done   INTEGER NOT NULL DEFAULT 0,
              explanation     TEXT
            )
            """.trimIndent()
        )
        db.execSQL("CREATE INDEX idx_missed_time ON missed_calls(occurred_at DESC)")
        db.execSQL("CREATE INDEX idx_missed_number ON missed_calls(e164, occurred_at DESC)")
        db.execSQL("CREATE INDEX idx_missed_state_time ON missed_calls(state, occurred_at)")
        db.execSQL("CREATE INDEX idx_missed_cb_time ON missed_calls(callback_done, occurred_at DESC)")
        db.execSQL("CREATE UNIQUE INDEX idx_missed_event_key ON missed_calls(event_key) WHERE event_key IS NOT NULL")

        db.execSQL(
            """
            CREATE TABLE outbox (
              id              INTEGER PRIMARY KEY AUTOINCREMENT,
              missed_call_id  INTEGER REFERENCES missed_calls(id) ON DELETE CASCADE,
              rule_id         INTEGER,
              message_index   INTEGER NOT NULL DEFAULT 0,
              channel         TEXT NOT NULL,
              to_e164         TEXT NOT NULL,
              body            TEXT NOT NULL,
              status          TEXT NOT NULL,
              error           TEXT,
              scheduled_at    INTEGER NOT NULL,
              sent_at         INTEGER,
              delivered_at    INTEGER,
              dispatch_uid    TEXT,
              parts_total     INTEGER NOT NULL DEFAULT 1,
              parts_sent      INTEGER NOT NULL DEFAULT 0,
              parts_delivered INTEGER NOT NULL DEFAULT 0,
              parts_failed    INTEGER NOT NULL DEFAULT 0,
              attempt_count   INTEGER NOT NULL DEFAULT 0,
              next_retry_at   INTEGER
            )
            """.trimIndent()
        )
        db.execSQL("CREATE INDEX idx_outbox_call ON outbox(missed_call_id)")
        db.execSQL("CREATE INDEX idx_outbox_time ON outbox(scheduled_at DESC)")
        db.execSQL("CREATE INDEX idx_outbox_status_sent ON outbox(status, sent_at)")
        db.execSQL("CREATE INDEX idx_outbox_dest_time ON outbox(to_e164, scheduled_at DESC)")
        db.execSQL("CREATE INDEX idx_outbox_dedupe ON outbox(to_e164, status, sent_at DESC)")
        db.execSQL("CREATE INDEX idx_outbox_retry ON outbox(status, next_retry_at) WHERE next_retry_at IS NOT NULL")

        createOutboxPartsTable(db)

        db.execSQL("CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)")

        db.execSQL(
            """
            CREATE TABLE number_list (
              id   INTEGER PRIMARY KEY AUTOINCREMENT,
              e164 TEXT NOT NULL UNIQUE,
              note TEXT
            )
            """.trimIndent()
        )

        db.execSQL(
            """
            CREATE TABLE health_events (
              id         INTEGER PRIMARY KEY AUTOINCREMENT,
              kind       TEXT NOT NULL,
              detail     TEXT,
              created_at INTEGER NOT NULL
            )
            """.trimIndent()
        )
        db.execSQL("CREATE INDEX idx_health_time ON health_events(created_at DESC)")

        createTemplatesTable(db)
        createModesAndFavoritesTables(db)
        createVoicemailsTable(db)
        seedDefaults(db)
    }

    private fun createTemplatesTable(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS message_templates (
              id              INTEGER PRIMARY KEY AUTOINCREMENT,
              body            TEXT NOT NULL,
              mode_id         INTEGER REFERENCES modes(id) ON DELETE SET NULL,
              voice_file_path TEXT,
              created_at      INTEGER NOT NULL
            )
            """.trimIndent()
        )
        db.execSQL(
            "CREATE UNIQUE INDEX IF NOT EXISTS idx_templates_mode ON message_templates(mode_id) WHERE mode_id IS NOT NULL"
        )
    }

    private fun createModesAndFavoritesTables(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS modes (
              id                      INTEGER PRIMARY KEY AUTOINCREMENT,
              name                    TEXT NOT NULL UNIQUE,
              voicemail_enabled       INTEGER NOT NULL DEFAULT 1,
              voicemail_greeting_mode TEXT NOT NULL DEFAULT 'inherit',
              voicemail_text          TEXT,
              voicemail_file_path     TEXT,
              created_at              INTEGER NOT NULL
            )
            """.trimIndent()
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS favorites (
              id           INTEGER PRIMARY KEY AUTOINCREMENT,
              e164         TEXT NOT NULL UNIQUE,
              display_name TEXT NOT NULL,
              created_at   INTEGER NOT NULL
            )
            """.trimIndent()
        )
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS favorite_messages (
              id              INTEGER PRIMARY KEY AUTOINCREMENT,
              favorite_id     INTEGER NOT NULL REFERENCES favorites(id) ON DELETE CASCADE,
              body            TEXT NOT NULL,
              mode_id         INTEGER REFERENCES modes(id) ON DELETE SET NULL,
              is_selected     INTEGER NOT NULL DEFAULT 0,
              voice_file_path TEXT,
              voicemail_text  TEXT,
              created_at      INTEGER NOT NULL
            )
            """.trimIndent()
        )
        db.execSQL(
            "CREATE INDEX IF NOT EXISTS idx_fav_msg_fav ON favorite_messages(favorite_id, is_selected DESC, id DESC)"
        )
    }

    private fun createVoicemailsTable(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS voicemails (
              id              INTEGER PRIMARY KEY AUTOINCREMENT,
              missed_call_id  INTEGER REFERENCES missed_calls(id) ON DELETE SET NULL,
              number          TEXT,
              e164            TEXT,
              contact_name    TEXT,
              file_path       TEXT NOT NULL,
              duration_ms     INTEGER NOT NULL DEFAULT 0,
              greeting_source TEXT NOT NULL DEFAULT 'tts',
              greeting_label  TEXT,
              greeting_text   TEXT,
              created_at      INTEGER NOT NULL,
              is_read         INTEGER NOT NULL DEFAULT 0
            )
            """.trimIndent()
        )
        db.execSQL(
            "CREATE INDEX IF NOT EXISTS idx_voicemails_time ON voicemails(created_at DESC, id DESC)"
        )
        db.execSQL(
            "CREATE INDEX IF NOT EXISTS idx_voicemails_unread ON voicemails(is_read, created_at DESC)"
        )
    }

    private fun createOutboxPartsTable(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS outbox_parts (
              outbox_id  INTEGER NOT NULL REFERENCES outbox(id) ON DELETE CASCADE,
              part_index INTEGER NOT NULL,
              status     TEXT NOT NULL,
              error      TEXT,
              updated_at INTEGER NOT NULL,
              PRIMARY KEY (outbox_id, part_index)
            )
            """.trimIndent()
        )
    }

    private fun seedDefaultTemplatesIfEmpty(db: SQLiteDatabase, activeMessage: String) {
        val count = db.rawQuery("SELECT COUNT(*) FROM message_templates", null)
            .use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
        if (count > 0) return

        val starters = linkedSetOf(
            activeMessage,
            "In a meeting right now — I'll call you back soon.",
            "Driving at the moment. I'll get back to you once I stop.",
        ).filter { it.isNotBlank() }

        val now = System.currentTimeMillis()
        starters.forEachIndexed { i, body ->
            db.insert("message_templates", null, ContentValues().apply {
                put("body", body)
                put("created_at", now + i)
            })
        }
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        if (oldVersion < 2) {
            val fallbackMsg = "Sorry, I missed your call. I'll get back to you shortly."
            insertSettingIfAbsent(db, Settings.DEFAULT_SMS_MESSAGE, fallbackMsg)
            insertSettingIfAbsent(db, Settings.DEFAULT_SMS_ENABLED, "1")
            db.execSQL(
                """
                DELETE FROM rules WHERE name IN ('First call', 'Second call', 'Third call onwards')
                AND time_start IS NULL AND time_end IS NULL
                AND id IN (
                    SELECT rule_id FROM rule_messages WHERE body IN (
                        'Sorry, I can''t take calls right now. I''ll get back to you shortly.',
                        'Still tied up — is it urgent? Text me here and I''ll read it.',
                        'Looks urgent. I''ll call you back within 15 minutes.'
                    )
                )
                """.trimIndent()
            )
        }
        if (oldVersion < 3) {
            createTemplatesTable(db)
            val currentMsg = db.rawQuery(
                "SELECT value FROM settings WHERE key = ?",
                arrayOf(Settings.DEFAULT_SMS_MESSAGE),
            ).use { c ->
                if (c.moveToFirst()) c.getString(0)
                else "Sorry, I missed your call. I'll get back to you shortly."
            }
            seedDefaultTemplatesIfEmpty(db, currentMsg)
            db.execSQL(
                "UPDATE settings SET value = '0' WHERE key = ? AND value = '60'",
                arrayOf(Settings.DEFAULT_DELAY_SECONDS),
            )
        }
        if (oldVersion < 4) {
            addColumnIfMissing(db, "rules", "days_of_week", "TEXT")
            addColumnIfMissing(db, "rules", "allow_in_quiet_hours", "INTEGER NOT NULL DEFAULT 0")
            addColumnIfMissing(db, "rules", "paused_until", "INTEGER")
            addColumnIfMissing(db, "rules", "specific_numbers", "TEXT")

            addColumnIfMissing(db, "missed_calls", "event_key", "TEXT")
            addColumnIfMissing(db, "missed_calls", "call_outcome", "TEXT")
            addColumnIfMissing(db, "missed_calls", "subscription_id", "INTEGER")
            addColumnIfMissing(db, "missed_calls", "expires_at", "INTEGER")
            addColumnIfMissing(db, "missed_calls", "callback_done", "INTEGER NOT NULL DEFAULT 0")
            addColumnIfMissing(db, "missed_calls", "explanation", "TEXT")

            addColumnIfMissing(db, "outbox", "dispatch_uid", "TEXT")
            addColumnIfMissing(db, "outbox", "parts_total", "INTEGER NOT NULL DEFAULT 1")
            addColumnIfMissing(db, "outbox", "parts_sent", "INTEGER NOT NULL DEFAULT 0")
            addColumnIfMissing(db, "outbox", "parts_delivered", "INTEGER NOT NULL DEFAULT 0")
            addColumnIfMissing(db, "outbox", "parts_failed", "INTEGER NOT NULL DEFAULT 0")
            addColumnIfMissing(db, "outbox", "attempt_count", "INTEGER NOT NULL DEFAULT 0")
            addColumnIfMissing(db, "outbox", "next_retry_at", "INTEGER")

            createOutboxPartsTable(db)

            db.execSQL("CREATE INDEX IF NOT EXISTS idx_rules_enabled_pos ON rules(enabled, position, id)")
            db.execSQL("CREATE INDEX IF NOT EXISTS idx_missed_state_time ON missed_calls(state, occurred_at)")
            db.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS idx_missed_event_key ON missed_calls(event_key) WHERE event_key IS NOT NULL")
            db.execSQL("CREATE INDEX IF NOT EXISTS idx_outbox_status_sent ON outbox(status, sent_at)")
            db.execSQL("CREATE INDEX IF NOT EXISTS idx_outbox_dest_time ON outbox(to_e164, scheduled_at DESC)")

            seedNewV4Settings(db)
        }
        if (oldVersion < 5) {
            addColumnIfMissing(db, "missed_calls", "dispatch_due_at", "INTEGER")
            db.execSQL("CREATE INDEX IF NOT EXISTS idx_missed_cb_time ON missed_calls(callback_done, occurred_at DESC)")
            db.execSQL("CREATE INDEX IF NOT EXISTS idx_outbox_dedupe ON outbox(to_e164, status, sent_at DESC)")
            db.execSQL("CREATE INDEX IF NOT EXISTS idx_outbox_retry ON outbox(status, next_retry_at) WHERE next_retry_at IS NOT NULL")
        }
        if (oldVersion < 6) {
            seedNewV4Settings(db)
            db.execSQL(
                """
                UPDATE settings SET value = ?
                WHERE key = ? AND value = ?
                  AND NOT EXISTS (
                      SELECT 1 FROM settings WHERE key = ? AND TRIM(value) != ''
                  )
                """.trimIndent(),
                arrayOf(
                    Settings.WA_MODE_DEVICE,
                    Settings.WHATSAPP_MODE,
                    Settings.WA_MODE_BRIDGE,
                    Settings.BRIDGE_TOKEN,
                ),
            )
        }
        if (oldVersion < 7) {
            createModesAndFavoritesTables(db)
            addColumnIfMissing(
                db,
                "message_templates",
                "mode_id",
                "INTEGER REFERENCES modes(id) ON DELETE SET NULL",
            )
            db.execSQL(
                "CREATE UNIQUE INDEX IF NOT EXISTS idx_templates_mode ON message_templates(mode_id) WHERE mode_id IS NOT NULL"
            )
            insertSettingIfAbsent(db, Settings.ACTIVE_MODE_ID, "0")
            insertSettingIfAbsent(db, Settings.FALLBACK_NAME, "there")
        }
        if (oldVersion < 8) {
            createVoicemailsTable(db)
            addColumnIfMissing(db, "favorite_messages", "voice_file_path", "TEXT")
            addColumnIfMissing(db, "favorite_messages", "voicemail_text", "TEXT")
            addColumnIfMissing(db, "message_templates", "voice_file_path", "TEXT")
            seedVoicemailSettings(db)
        }
        if (oldVersion < 9) {
            addColumnIfMissing(db, "modes", "voicemail_enabled", "INTEGER NOT NULL DEFAULT 1")
            addColumnIfMissing(db, "modes", "voicemail_greeting_mode", "TEXT NOT NULL DEFAULT 'inherit'")
            addColumnIfMissing(db, "modes", "voicemail_text", "TEXT")
            addColumnIfMissing(db, "modes", "voicemail_file_path", "TEXT")
            insertSettingIfAbsent(db, Settings.VOICEMAIL_RETENTION_DAYS, "30")
        }
        if (oldVersion < 10) {
            addColumnIfMissing(db, "rules", "voicemail_enabled", "INTEGER NOT NULL DEFAULT 1")
            addColumnIfMissing(db, "rules", "voicemail_greeting_mode", "TEXT NOT NULL DEFAULT 'inherit'")
            addColumnIfMissing(db, "rules", "voicemail_text", "TEXT")
            addColumnIfMissing(db, "rules", "voicemail_file_path", "TEXT")
        }
    }

    private fun seedVoicemailSettings(db: SQLiteDatabase) {
        insertSettingIfAbsent(db, Settings.VOICEMAIL_ENABLED, "0")
        insertSettingIfAbsent(db, Settings.VOICEMAIL_ANSWER_DELAY_SECONDS, "20")
        insertSettingIfAbsent(db, Settings.VOICEMAIL_MAX_DURATION_SECONDS, "60")
        insertSettingIfAbsent(db, Settings.VOICEMAIL_GREETING_MODE, Settings.VM_MODE_TTS)
        insertSettingIfAbsent(db, Settings.VOICEMAIL_GREETING_TEXT, Settings.DEFAULT_VOICEMAIL_GREETING)
        insertSettingIfAbsent(db, Settings.VOICEMAIL_GREETING_FILE, "")
        insertSettingIfAbsent(db, Settings.VOICEMAIL_TTS_RATE, "1.0")
        insertSettingIfAbsent(db, Settings.VOICEMAIL_BEEP_ENABLED, "1")
        insertSettingIfAbsent(db, Settings.VOICEMAIL_AUDIENCE, Settings.VM_AUDIENCE_ALL)
        insertSettingIfAbsent(db, Settings.VOICEMAIL_RETENTION_DAYS, "30")
    }

    private fun addColumnIfMissing(db: SQLiteDatabase, table: String, column: String, definition: String) {
        val exists = db.rawQuery("PRAGMA table_info($table)", null).use { c ->
            var found = false
            val nameIdx = c.getColumnIndex("name")
            while (c.moveToNext()) {
                if (nameIdx >= 0 && c.getString(nameIdx) == column) {
                    found = true
                    break
                }
            }
            found
        }
        if (!exists) {
            db.execSQL("ALTER TABLE $table ADD COLUMN $column $definition")
        }
    }

    private fun insertSettingIfAbsent(db: SQLiteDatabase, key: String, value: String) {
        db.insertWithOnConflict(
            "settings", null,
            ContentValues().apply {
                put("key", key)
                put("value", value)
            },
            SQLiteDatabase.CONFLICT_IGNORE,
        )
    }

    private fun seedNewV4Settings(db: SQLiteDatabase) {
        insertSettingIfAbsent(db, Settings.PAUSE_UNTIL, "0")
        insertSettingIfAbsent(db, Settings.DEFAULT_CHANNEL, Db.CHANNEL_SMS)
        insertSettingIfAbsent(db, Settings.AUTO_CUT_ON_SCHEDULE, "1")
        insertSettingIfAbsent(db, Settings.REPLY_ON_REJECTED, "0")
        insertSettingIfAbsent(db, Settings.REPLY_EXPIRY_MINUTES, "60")
        insertSettingIfAbsent(db, Settings.RULE_PRIORITY_MODE, Settings.PRIORITY_TIMED_FIRST)
        insertSettingIfAbsent(db, Settings.AVAILABILITY_REASON, "in a meeting")
        insertSettingIfAbsent(db, Settings.CALLBACK_ETA_MINUTES, "15")
        insertSettingIfAbsent(db, Settings.MAX_REPLIES_PER_NUMBER_DAY, "5")
        insertSettingIfAbsent(db, Settings.MAX_SMS_PER_DAY, "50")
        insertSettingIfAbsent(db, Settings.AUTO_RETRY_SMS, "1")
        insertSettingIfAbsent(db, Settings.NOTIFICATION_PRIVACY, Settings.PRIVACY_FULL)
        insertSettingIfAbsent(db, Settings.HISTORY_RETENTION_DAYS, "90")
    }

    /** A working configuration out of the box, so the app does something useful on day one. */
    private fun seedDefaults(db: SQLiteDatabase) {
        val defaultMessage = "Sorry, I missed your call. I'll get back to you shortly."
        val defaults = mapOf(
            Settings.MASTER_ENABLED to "1",
            Settings.PAUSE_UNTIL to "0",
            Settings.DEFAULT_DELAY_SECONDS to "0",
            Settings.DEFAULT_SMS_MESSAGE to defaultMessage,
            Settings.DEFAULT_SMS_ENABLED to "1",
            Settings.DEFAULT_CHANNEL to Db.CHANNEL_SMS,
            Settings.COUNTER_RESET_MODE to Settings.RESET_ON_ANSWERED,
            Settings.QUIET_ENABLED to "0",
            Settings.QUIET_START to "1380",
            Settings.QUIET_END to "480",
            Settings.DAILY_SUMMARY_ENABLED to "1",
            Settings.DAILY_SUMMARY_MINUTE to "1260",
            Settings.THEME to Settings.THEME_DARK,
            Settings.WHATSAPP_MODE to Settings.WA_MODE_LOCAL,
            Settings.BRIDGE_URL to "https://ctm.ubermensch.cc",
            Settings.DEFAULT_COUNTRY_CODE to "auto",
            Settings.DEDUPE_MINUTES to "10",
            Settings.LIST_MODE to Settings.LIST_OFF,
            Settings.SIM_SUBSCRIPTION_ID to Settings.SIM_DEFAULT.toString(),
            Settings.SETUP_COMPLETE to "0",
            Settings.AUTO_CUT_ON_SCHEDULE to "1",
            Settings.REPLY_ON_REJECTED to "0",
            Settings.REPLY_EXPIRY_MINUTES to "60",
            Settings.RULE_PRIORITY_MODE to Settings.PRIORITY_TIMED_FIRST,
            Settings.AVAILABILITY_REASON to "in a meeting",
            Settings.FALLBACK_NAME to "there",
            Settings.CALLBACK_ETA_MINUTES to "15",
            Settings.MAX_REPLIES_PER_NUMBER_DAY to "5",
            Settings.MAX_SMS_PER_DAY to "50",
            Settings.AUTO_RETRY_SMS to "1",
            Settings.NOTIFICATION_PRIVACY to Settings.PRIVACY_FULL,
            Settings.HISTORY_RETENTION_DAYS to "90",
            Settings.ACTIVE_MODE_ID to "0",
            Settings.VOICEMAIL_ENABLED to "0",
            Settings.VOICEMAIL_ANSWER_DELAY_SECONDS to "20",
            Settings.VOICEMAIL_MAX_DURATION_SECONDS to "60",
            Settings.VOICEMAIL_GREETING_MODE to Settings.VM_MODE_TTS,
            Settings.VOICEMAIL_GREETING_TEXT to Settings.DEFAULT_VOICEMAIL_GREETING,
            Settings.VOICEMAIL_GREETING_FILE to "",
            Settings.VOICEMAIL_TTS_RATE to "1.0",
            Settings.VOICEMAIL_BEEP_ENABLED to "1",
            Settings.VOICEMAIL_AUDIENCE to Settings.VM_AUDIENCE_ALL,
            Settings.VOICEMAIL_RETENTION_DAYS to "30",
        )
        defaults.forEach { (key, value) ->
            db.insert("settings", null, ContentValues().apply {
                put("key", key)
                put("value", value)
            })
        }
        seedDefaultTemplatesIfEmpty(db, defaultMessage)
    }

    // ---- small helpers used across the native layer -------------------------------

    fun setSetting(key: String, value: String) {
        writableDatabase.insertWithOnConflict(
            "settings", null,
            ContentValues().apply {
                put("key", key)
                put("value", value)
            },
            SQLiteDatabase.CONFLICT_REPLACE,
        )
    }

    fun getSetting(key: String, fallback: String): String {
        readableDatabase.rawQuery("SELECT value FROM settings WHERE key = ?", arrayOf(key))
            .use { c -> if (c.moveToFirst()) return c.getString(0) ?: fallback }
        return fallback
    }

    fun allSettings(): JSONObject {
        val out = JSONObject()
        readableDatabase.rawQuery("SELECT key, value FROM settings", null).use { c ->
            while (c.moveToNext()) out.put(c.getString(0), c.getString(1))
        }
        return out
    }

    fun logHealth(kind: String, detail: String? = null) {
        val db = writableDatabase
        db.insert("health_events", null, ContentValues().apply {
            put("kind", kind)
            put("detail", detail)
            put("created_at", System.currentTimeMillis())
        })
        // Bounded prune keeping at most 500 recent diagnostics events (indexed scan with OFFSET 500).
        db.execSQL(
            """
            DELETE FROM health_events
            WHERE id <= (SELECT id FROM health_events ORDER BY id DESC LIMIT 1 OFFSET 500)
            """.trimIndent()
        )
    }

    /** Removes call/outbox rows older than [retentionDays] when retention is enabled (> 0). */
    fun pruneExpiredHistory(retentionDays: Int): Int {
        if (retentionDays <= 0) return 0
        val cutoff = System.currentTimeMillis() - retentionDays * 24L * 60L * 60L * 1000L
        val db = writableDatabase
        var deleted = 0
        db.beginTransaction()
        try {
            // Standalone testSends have missed_call_id IS NULL; prune them by scheduled_at too.
            deleted += db.delete(
                "outbox",
                "missed_call_id IS NULL AND scheduled_at < ?",
                arrayOf(cutoff.toString()),
            )
            deleted += db.delete(
                "missed_calls",
                "occurred_at < ? AND state != ?",
                arrayOf(cutoff.toString(), STATE_SCHEDULED),
            )
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        if (deleted > 0) compact(db)
        return deleted
    }

    /** Shrinks the WAL file and refreshes query stats after a large delete; failures are harmless. */
    private fun compact(db: SQLiteDatabase) {
        try {
            db.rawQuery("PRAGMA wal_checkpoint(TRUNCATE)", null).close()
            db.rawQuery("PRAGMA optimize", null).close()
        } catch (_: Exception) {
        }
    }
}

// ---- Cursor conveniences ---------------------------------------------------------

fun Cursor.strOrNull(column: String): String? {
    val idx = getColumnIndex(column)
    return if (idx < 0 || isNull(idx)) null else getString(idx)
}

fun Cursor.str(column: String, fallback: String = ""): String = strOrNull(column) ?: fallback

fun Cursor.intOrNull(column: String): Int? {
    val idx = getColumnIndex(column)
    return if (idx < 0 || isNull(idx)) null else getInt(idx)
}

fun Cursor.int(column: String, fallback: Int = 0): Int = intOrNull(column) ?: fallback

fun Cursor.longOrNull(column: String): Long? {
    val idx = getColumnIndex(column)
    return if (idx < 0 || isNull(idx)) null else getLong(idx)
}

fun Cursor.long(column: String, fallback: Long = 0L): Long = longOrNull(column) ?: fallback

fun Cursor.bool(column: String): Boolean = int(column, 0) != 0

fun JSONObject.putOrNull(key: String, value: Any?): JSONObject =
    if (value == null) put(key, JSONObject.NULL) else put(key, value)

fun <T> List<T>.toJsonArray(transform: (T) -> Any): JSONArray {
    val arr = JSONArray()
    forEach { arr.put(transform(it)) }
    return arr
}
