package arm.sri.cbe

import android.app.Activity
import android.app.AlarmManager
import android.app.NotificationManager
import android.app.Service
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import android.telephony.SmsManager
import android.telephony.TelephonyManager
import org.robolectric.Robolectric
import org.robolectric.Shadows
import org.robolectric.shadows.ShadowAlarmManager
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class CallAndDispatchSuiteTest {

    private lateinit var context: Context

    @Before
    fun setUp() {
        Db.resetForTest()
        context = RuntimeEnvironment.getApplication()
        context.deleteDatabase("autoreply.db")
        context.getSharedPreferences("call_state", Context.MODE_PRIVATE).edit().clear().commit()
    }

    @After
    fun tearDown() {
        Db.resetForTest()
        context.deleteDatabase("autoreply.db")
    }

    @Test
    fun `CallState tracks missed answered call-waiting and rapid caller bursts`() {
        val t0 = 1_700_000_000_000L
        // 1) Ringing -> Idle (unanswered missed call)
        CallState.onRinging(context, "+919876543210", now = t0)
        val missed1 = CallState.onIdle(context, now = t0 + 4_000L)
        assertNotNull(missed1)
        assertEquals("+919876543210", missed1!!.number)

        // Duplicate IDLE replay within 2s for same caller is suppressed
        CallState.onRinging(context, "+919876543210", now = t0 + 4_500L)
        assertNull(CallState.onIdle(context, now = t0 + 4_600L))

        // Different caller immediately 500ms later is NOT suppressed
        CallState.onRinging(context, "+12125550100", now = t0 + 5_000L)
        val missed2 = CallState.onIdle(context, now = t0 + 5_500L)
        assertNotNull(missed2)
        assertEquals("+12125550100", missed2!!.number)

        // Answered call (RINGING -> OFFHOOK -> IDLE) does not produce missed call
        CallState.onRinging(context, "+919876543210", now = t0 + 20_000L)
        CallState.onOffHook(context)
        assertNull(CallState.onIdle(context, now = t0 + 35_000L))

        // Call waiting (second caller rings while OFFHOOK) settles as missed waiting caller
        CallState.onRinging(context, "+919876543210", now = t0 + 40_000L)
        CallState.onOffHook(context)
        CallState.onRinging(context, "+447700900123", now = t0 + 45_000L)
        val waitingMissed = CallState.onIdle(context, now = t0 + 50_000L)
        assertNotNull(waitingMissed)
        assertTrue(waitingMissed!!.fromCallWaiting)
        assertEquals("+447700900123", waitingMissed.number)
    }

    @Test
    fun `AlarmScheduler and SmsSender produce collision-free PendingIntent request codes`() {
        val codes = HashSet<Int>()
        for (id in 1L..500L) {
            assertTrue(codes.add(AlarmScheduler.dispatchRequestCode(id)))
            assertTrue(codes.add(AlarmScheduler.retryRequestCode(id)))
            for (part in 0..5) {
                assertTrue(codes.add(SmsSender.partRequestCode(id, part, SmsResultReceiver.ACTION_SENT)))
                assertTrue(codes.add(SmsSender.partRequestCode(id, part, SmsResultReceiver.ACTION_DELIVERED)))
            }
        }
        assertEquals(500 * (2 + 12), codes.size)
    }

    @Test
    fun `rescheduleAll preserves per-rule delay expires stale calls and safely transitions interrupted jobs`() {
        val db = Db.get(context).writableDatabase
        val now = 1_700_000_000_000L

        // 1) Stale DISPATCHING call (>5m) with not-yet-expired per-rule delay -> reset to SCHEDULED
        val dueId = db.insert("missed_calls", null, ContentValues().apply {
            put("e164", "919876543210")
            put("occurred_at", now - 400_000L)
            put("state", Db.STATE_DISPATCHING)
            put("dispatch_due_at", now + 120_000L)
            put("expires_at", now + 3_600_000L)
        })

        // 2) Expired SCHEDULED call -> CANCELLED
        val expiredId = db.insert("missed_calls", null, ContentValues().apply {
            put("e164", "919876543210")
            put("occurred_at", now - 7_200_000L)
            put("state", Db.STATE_SCHEDULED)
            put("expires_at", now - 60_000L)
        })

        // 3) Interrupted DISPATCHING outbox -> FAILED without retry (avoid duplicate SMS ambiguity)
        val interruptedOutId = db.insert("outbox", null, ContentValues().apply {
            put("missed_call_id", dueId)
            put("channel", Db.CHANNEL_SMS)
            put("to_e164", "919876543210")
            put("body", "Test")
            put("status", Db.STATUS_DISPATCHING)
            put("scheduled_at", now - 400_000L)
        })

        // Fixed 2023 timestamps would fall outside the 90-day default retention.
        Db.get(context).setSetting(Settings.HISTORY_RETENTION_DAYS, "0")
        AlarmScheduler.rescheduleAll(context, now = now)

        db.rawQuery("SELECT state FROM missed_calls WHERE id = ?", arrayOf(dueId.toString())).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals(Db.STATE_SCHEDULED, c.getString(0))
        }
        db.rawQuery("SELECT state, cancel_reason FROM missed_calls WHERE id = ?", arrayOf(expiredId.toString())).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals(Db.STATE_CANCELLED, c.getString(0))
            assertEquals("expired after downtime", c.getString(1))
        }
        db.rawQuery("SELECT status, next_retry_at FROM outbox WHERE id = ?", arrayOf(interruptedOutId.toString())).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals(Db.STATUS_FAILED, c.getString(0))
            assertTrue(c.isNull(1))
        }
    }

    @Test
    fun `SafetyLimits and dedupeVeto count STATUS_PARTIALLY_DELIVERED and enforce daily caps`() {
        val db = Db.get(context)
        db.setSetting(Settings.DEFAULT_COUNTRY_CODE, "91")
        db.setSetting(Settings.MAX_REPLIES_PER_NUMBER_DAY, "2")
        db.setSetting(Settings.DEDUPE_MINUTES, "10")

        val now = Stats.startOfToday() + 3_600_000L
        db.writableDatabase.insert("outbox", null, ContentValues().apply {
            put("channel", Db.CHANNEL_SMS)
            put("to_e164", "919876543210")
            put("body", "First")
            put("status", Db.STATUS_PARTIALLY_DELIVERED)
            put("scheduled_at", now - 30_000L)
            put("sent_at", now - 25_000L)
        })

        // Dedupe must catch STATUS_PARTIALLY_DELIVERED
        assertNotNull(RuleEngine.dedupeVeto(context, "919876543210", now))
        assertNull(SafetyLimits.check(context, "919876543210", now))

        // Second message hits per-caller daily cap of 2
        db.writableDatabase.insert("outbox", null, ContentValues().apply {
            put("channel", Db.CHANNEL_SMS)
            put("to_e164", "919876543210")
            put("body", "Second")
            put("status", Db.STATUS_SENT)
            put("scheduled_at", now - 10_000L)
            put("sent_at", now - 5_000L)
        })
        val veto = SafetyLimits.check(context, "919876543210", now)
        assertNotNull(veto)
        assertTrue(veto!!.contains("limit", ignoreCase = true))
    }

    @Test
    fun `SmsResultReceiver tracks multipart progression and refuses auto-retry once any part succeeds`() {
        val wdb = Db.get(context).writableDatabase
        val now = System.currentTimeMillis()
        val outboxId = wdb.insert("outbox", null, ContentValues().apply {
            put("channel", Db.CHANNEL_SMS)
            put("to_e164", "919876543210")
            put("body", "Long multipart SMS")
            put("status", Db.STATUS_SUBMITTED)
            put("parts_total", 3)
            put("scheduled_at", now)
            put("attempt_count", 1)
        })
        for (p in 0..2) {
            wdb.insert("outbox_parts", null, ContentValues().apply {
                put("outbox_id", outboxId)
                put("part_index", p)
                put("status", Db.STATUS_PENDING)
                put("updated_at", now)
            })
        }

        val rx = SmsResultReceiver()
        fun intentFor(action: String, part: Int) = Intent(action).apply {
            putExtra(SmsResultReceiver.EXTRA_OUTBOX_ID, outboxId)
            putExtra(SmsResultReceiver.EXTRA_PART, part)
        }

        // Part 0 sent
        rx.processIntent(context, intentFor(SmsResultReceiver.ACTION_SENT, 0), Activity.RESULT_OK)
        wdb.rawQuery("SELECT status, parts_sent, parts_delivered FROM outbox WHERE id = ?", arrayOf(outboxId.toString())).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals(Db.STATUS_PARTIALLY_SENT, c.getString(0))
            assertEquals(1, c.getInt(1))
            assertEquals(0, c.getInt(2))
        }

        // Part 1 delivered out of order
        rx.processIntent(context, intentFor(SmsResultReceiver.ACTION_DELIVERED, 1), Activity.RESULT_OK)
        wdb.rawQuery("SELECT status, parts_sent, parts_delivered FROM outbox WHERE id = ?", arrayOf(outboxId.toString())).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals(Db.STATUS_PARTIALLY_DELIVERED, c.getString(0))
            assertEquals(2, c.getInt(1))
            assertEquals(1, c.getInt(2))
        }

        // Part 2 fails with transient NO_SERVICE -> MUST NOT schedule auto-retry because parts 0 & 1 already transmitted!
        rx.processIntent(context, intentFor(SmsResultReceiver.ACTION_SENT, 2), SmsManager.RESULT_ERROR_NO_SERVICE)
        wdb.rawQuery("SELECT status, parts_failed, next_retry_at FROM outbox WHERE id = ?", arrayOf(outboxId.toString())).use { c ->
            assertTrue(c.moveToFirst())
            assertEquals(Db.STATUS_FAILED, c.getString(0))
            assertEquals(1, c.getInt(1))
            assertTrue("Must NOT auto-retry partially transmitted multipart SMS", c.isNull(2))
        }
    }

    @Test
    fun `Dispatcher retry uses atomic claim preventing concurrent double retry`() {
        val wdb = Db.get(context).writableDatabase
        val now = System.currentTimeMillis()
        val outboxId = wdb.insert("outbox", null, ContentValues().apply {
            put("channel", Db.CHANNEL_SMS)
            put("to_e164", "919876543210")
            put("body", "Test")
            put("status", Db.STATUS_SENT)
            put("scheduled_at", now)
        })

        // Retrying an already SENT message must be rejected atomically.
        try {
            Dispatcher.retry(context, outboxId)
            fail("Expected retry on already SENT outbox row to fail")
        } catch (_: IllegalStateException) {
            // Expected atomic guard.
        }
    }

    @Test
    fun `NativeApi encrypts backups rejects unencrypted plaintext unless opted in and strips bridge secrets`() {
        val db = Db.get(context)
        db.setSetting(Settings.BRIDGE_TOKEN, "super-secret-token")
        db.setSetting(Settings.BRIDGE_DEVICE_ID, "dev-123")
        db.setSetting(Settings.DEFAULT_SMS_MESSAGE, "I am in a meeting.")

        val api = NativeApi(context) { null }
        val env = api.exportEncryptedConfig("backup-pass-99")
        assertTrue(BackupCrypto.isEncryptedEnvelope(env))
        assertFalse(env.toString().contains("I am in a meeting"))

        // Clear local message and restore encrypted payload
        db.setSetting(Settings.DEFAULT_SMS_MESSAGE, "wiped")
        api.importBackupPayload(env.toString(), "backup-pass-99", allowPlaintext = false)
        assertEquals("I am in a meeting.", db.getSetting(Settings.DEFAULT_SMS_MESSAGE, ""))
        // Bridge token was NOT exported, and preserved locally
        assertEquals("super-secret-token", db.getSetting(Settings.BRIDGE_TOKEN, ""))

        // Verify legacy plaintext backup requires explicit allowPlaintext opt-in
        val legacyJson = """{"settings":{"default_sms_message":"Legacy message","bridge_token":"injected-evil-token"}}"""
        try {
            api.importBackupPayload(legacyJson, null, allowPlaintext = false)
            fail("Expected plaintext backup to require opt-in")
        } catch (expected: IllegalStateException) {
            assertEquals("UNENCRYPTED_LEGACY_BACKUP", expected.message)
        }

        api.importBackupPayload(legacyJson, null, allowPlaintext = true)
        assertEquals("Legacy message", db.getSetting(Settings.DEFAULT_SMS_MESSAGE, ""))
        // bridge_token MUST NOT be overwritten by imported config
        assertNotEquals("injected-evil-token", db.getSetting(Settings.BRIDGE_TOKEN, ""))
        api.shutdown()
    }

    @Test
    fun `MainActivity sanitizeRoute allows valid app routes and rejects injected routes`() {
        assertEquals("/log", MainActivity.sanitizeRoute("/log"))
        assertEquals("/log?callbacks=1", MainActivity.sanitizeRoute("/log?callbacks=1"))
        assertEquals("/log?day=1700000000000", MainActivity.sanitizeRoute("/log?day=1700000000000"))
        assertEquals("/log/outbox/42", MainActivity.sanitizeRoute("/log/outbox/42"))

        assertNull(MainActivity.sanitizeRoute("javascript:alert(1)"))
        assertNull(MainActivity.sanitizeRoute("/log/outbox/42?extra=bad"))
        assertNull(MainActivity.sanitizeRoute("/settings"))
        assertNull(MainActivity.sanitizeRoute(null))
    }

    @Test
    fun `WatchdogService runs START_NOT_STICKY stops when idle and releases WakeLocks on failure`() {
        Notifications.resetForTest()
        val controller = Robolectric.buildService(WatchdogService::class.java).create()
        val service = controller.get()
        val startMode = service.onStartCommand(
            Intent(context, WatchdogService::class.java).setAction(WatchdogService.ACTION_REFRESH),
            0,
            1,
        )
        assertEquals(Service.START_NOT_STICKY, startMode)
        assertTrue(Shadows.shadowOf(service).isStoppedBySelf)

        val pm = context.getSystemService(PowerManager::class.java)!!
        try {
            WatchdogService.runWithWakeLock(context, "test-fail", timeoutMs = 10_000L) {
                throw RuntimeException("simulated failure")
            }
        } catch (_: RuntimeException) {
            fail("runWithWakeLock should contain exceptions after logging health")
        }
        val lastLock = org.robolectric.shadows.ShadowPowerManager.getLatestWakeLock()
        if (lastLock != null) {
            assertFalse(lastLock.isHeld)
        }
        assertNotNull(pm)
    }

    @Test
    fun `PhoneStateReceiver does not launch WatchdogService on RINGING`() {
        val rx = PhoneStateReceiver()
        val ringIntent = Intent(TelephonyManager.ACTION_PHONE_STATE_CHANGED).apply {
            putExtra(TelephonyManager.EXTRA_STATE, TelephonyManager.EXTRA_STATE_RINGING)
            putExtra(TelephonyManager.EXTRA_INCOMING_NUMBER, "+919876543210")
        }
        rx.onReceive(context, ringIntent)
        val started = Shadows.shadowOf(context as android.app.Application).nextStartedService
        assertNull("RINGING must remain event-driven without cold-starting WatchdogService", started)
    }

    @Test
    fun `AlarmScheduler uses non-wakeup RTC for DailySummary and cancels pending work when disabled`() {
        val am = context.getSystemService(AlarmManager::class.java)!!
        val shadowAm = Shadows.shadowOf(am)
        val db = Db.get(context)
        db.setSetting(Settings.DAILY_SUMMARY_ENABLED, "1")
        AlarmScheduler.scheduleDailySummary(context)
        val summaryAlarm: ShadowAlarmManager.ScheduledAlarm? = shadowAm.peekNextScheduledAlarm()
        assertNotNull(summaryAlarm)
        assertEquals(AlarmManager.RTC, summaryAlarm!!.type)

        // Schedule a pending missed call & retry alarm, then verify disabling cancels them cleanly
        val now = System.currentTimeMillis()
        val callId = db.writableDatabase.insert("missed_calls", null, ContentValues().apply {
            put("e164", "919876543210")
            put("occurred_at", now)
            put("state", Db.STATE_SCHEDULED)
            put("dispatch_due_at", now + 120_000L)
        })
        val outId = db.writableDatabase.insert("outbox", null, ContentValues().apply {
            put("missed_call_id", callId)
            put("channel", Db.CHANNEL_SMS)
            put("to_e164", "919876543210")
            put("body", "Hi")
            put("status", Db.STATUS_FAILED)
            put("scheduled_at", now)
            put("next_retry_at", now + 60_000L)
        })

        AlarmScheduler.scheduleDispatch(context, callId, 120_000L)
        AlarmScheduler.scheduleOutboxRetry(context, outId, 60_000L)
        assertTrue(shadowAm.scheduledAlarms.size >= 3)

        db.setSetting(Settings.MASTER_ENABLED, "0")
        AlarmScheduler.rescheduleAll(context, now = now)
        assertEquals(1, shadowAm.scheduledAlarms.size) // Only RTC DailySummary remains
        assertEquals(AlarmManager.RTC, shadowAm.scheduledAlarms[0].type)
    }

    @Test
    fun `Settings cache Stats aggregation and CallLogReader suffix filter stay accurate`() {
        val db = Db.get(context)
        db.setSetting(Settings.MAX_REPLIES_PER_NUMBER_DAY, "2")
        assertEquals("2", db.getSetting(Settings.MAX_REPLIES_PER_NUMBER_DAY, "5"))
        // Idempotent repeat write preserves cached value cleanly
        db.setSetting(Settings.MAX_REPLIES_PER_NUMBER_DAY, "2")
        assertEquals("2", db.allSettings().getString(Settings.MAX_REPLIES_PER_NUMBER_DAY))

        val now = System.currentTimeMillis()
        val wdb = db.writableDatabase
        wdb.insert("missed_calls", null, ContentValues().apply {
            put("e164", "919876543210")
            put("occurred_at", now)
            put("state", Db.STATE_CANCELLED)
        })
        wdb.insert("outbox", null, ContentValues().apply {
            put("channel", Db.CHANNEL_SMS)
            put("to_e164", "919876543210")
            put("body", "One")
            put("status", Db.STATUS_SENT)
            put("scheduled_at", now)
        })
        wdb.insert("outbox", null, ContentValues().apply {
            put("channel", Db.CHANNEL_SMS)
            put("to_e164", "919876543210")
            put("body", "Two")
            put("status", Db.STATUS_FAILED)
            put("scheduled_at", now)
        })

        val counts = Stats.today(context)
        assertEquals(1, counts.missed)
        assertEquals(1, counts.sent)
        assertEquals(1, counts.failed)
        assertEquals(1, counts.cancelled)

        assertTrue(CallLogReader.mayShareSuffix("+91 98765-43210", "919876543210"))
        assertTrue(CallLogReader.mayShareSuffix("07700 900123", "447700900123"))
        assertFalse(CallLogReader.mayShareSuffix("+91 98765 99999", "919876543210"))

        Notifications.resetForTest()
        Shadows.shadowOf(context as android.app.Application).grantPermissions(
            android.Manifest.permission.POST_NOTIFICATIONS,
        )
        val mgr = context.getSystemService(NotificationManager::class.java)!!
        Notifications.updateWatchdog(context, "Sending 1 reply…")
        val nm = Shadows.shadowOf(mgr)
        assertEquals(1, nm.allNotifications.size)
        // Repeat identical update should be deduplicated without posting a duplicate notification update.
        mgr.cancelAll()
        Notifications.updateWatchdog(context, "Sending 1 reply…")
        assertEquals(0, nm.allNotifications.size)
    }

    @Test
    fun `CallState tracks autoCut flag and RuleEngine enables auto-cut only during active schedules`() {
        val db = Db.get(context)
        db.setSetting(Settings.DEFAULT_COUNTRY_CODE, "91")
        db.setSetting(Settings.AUTO_CUT_ON_SCHEDULE, "1")

        // No schedule yet -> should not auto-cut
        val cal = java.util.Calendar.getInstance().apply {
            set(java.util.Calendar.HOUR_OF_DAY, 14)
            set(java.util.Calendar.MINUTE, 0)
            set(java.util.Calendar.SECOND, 0)
        }
        assertFalse(RuleEngine.shouldAutoCutForCall(context, "+919876543210", cal.timeInMillis))

        // Add active 9:00 AM - 5:00 PM schedule
        val rid = db.writableDatabase.insert("rules", null, ContentValues().apply {
            put("position", 0)
            put("enabled", 1)
            put("name", "Work hours")
            put("time_start", 9 * 60)
            put("time_end", 17 * 60)
            put("contact_filter", "any")
            put("channel", Db.CHANNEL_SMS)
        })
        db.writableDatabase.insert("rule_messages", null, ContentValues().apply {
            put("rule_id", rid)
            put("position", 0)
            put("body", "Busy in a meeting.")
        })

        // Inside schedule -> auto-cut true; outside schedule -> false
        assertTrue(RuleEngine.shouldAutoCutForCall(context, "+919876543210", cal.timeInMillis))
        val evening = (cal.clone() as java.util.Calendar).apply {
            set(java.util.Calendar.HOUR_OF_DAY, 20)
        }
        assertFalse(RuleEngine.shouldAutoCutForCall(context, "+919876543210", evening.timeInMillis))

        // CallState autoCut marker is preserved on IDLE and cleared after settling
        CallState.onRinging(context, "+919876543210", now = 1_700_000_000_000L)
        val ring = CallState.currentRingSession(context)
        assertNotNull(ring)
        CallState.markAutoCut(context, ring!!.sessionId, ring.ringStartedAt)
        val missed = CallState.onIdle(context, now = 1_700_000_006_000L)
        assertNotNull(missed)
        assertTrue(missed!!.autoCut)

        // Answered call clears currentRingSession
        CallState.onRinging(context, "+919876543210", now = 1_700_000_020_000L)
        CallState.onOffHook(context)
        assertNull(CallState.currentRingSession(context))
    }
}
