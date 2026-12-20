package arm.sri.cbe

import android.content.ContentValues
import android.content.Context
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
import org.robolectric.annotation.Config
import java.io.File

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class VoicemailTest {

    private lateinit var context: Context

    @Before
    fun setUp() {
        Db.resetForTest()
        context = RuntimeEnvironment.getApplication()
        context.deleteDatabase("autoreply.db")
        VoicemailAudio.greetingsDir(context).listFiles()?.forEach { it.delete() }
        VoicemailAudio.voicemailsDir(context).listFiles()?.forEach { it.delete() }
        Db.get(context).setSetting(Settings.DEFAULT_COUNTRY_CODE, "1")
        Db.get(context).setSetting(Settings.VOICEMAIL_ENABLED, "1")
        Db.get(context).setSetting(Settings.VOICEMAIL_GREETING_MODE, Settings.VM_MODE_TTS)
        Db.get(context).setSetting(
            Settings.VOICEMAIL_GREETING_TEXT,
            "Hi {name}, please leave a voicemail after the beep.",
        )
    }

    @After
    fun tearDown() {
        Db.resetForTest()
        context.deleteDatabase("autoreply.db")
        VoicemailAudio.greetingsDir(context).listFiles()?.forEach { it.delete() }
        VoicemailAudio.voicemailsDir(context).listFiles()?.forEach { it.delete() }
    }

    @Test
    fun `resolves default TTS greeting with placeholders when no favorite or mode matches`() {
        val greeting = VoicemailResolver.resolveGreeting(
            context = context,
            e164 = "12125550100",
            contactName = "Jordan Lee",
        )
        assertEquals(Settings.VM_MODE_TTS, greeting.source)
        assertEquals("Default greeting", greeting.label)
        assertEquals("Hi Jordan, please leave a voicemail after the beep.", greeting.text)
        assertNull(greeting.filePath)
    }

    @Test
    fun `resolves default voice recording when recording mode enabled and file exists`() {
        val file = File(VoicemailAudio.greetingsDir(context), "default_test.m4a").apply {
            writeBytes(byteArrayOf(1, 2, 3, 4))
        }
        Db.get(context).setSetting(Settings.VOICEMAIL_GREETING_MODE, Settings.VM_MODE_RECORDING)
        Db.get(context).setSetting(Settings.VOICEMAIL_GREETING_FILE, file.absolutePath)

        val greeting = VoicemailResolver.resolveGreeting(
            context = context,
            e164 = "12125550100",
            contactName = "Jordan",
        )
        assertEquals(Settings.VM_MODE_RECORDING, greeting.source)
        assertEquals(file.absolutePath, greeting.filePath)
        assertEquals("Default recording", greeting.label)
    }

    @Test
    fun `favorite mode-specific recording overrides mode template and default`() {
        val db = Db.get(context).writableDatabase
        val drivingId = db.insert("modes", null, ContentValues().apply {
            put("name", "Driving")
            put("created_at", 1000L)
        })
        db.insert("message_templates", null, ContentValues().apply {
            put("body", "I am driving right now, leave a message.")
            put("mode_id", drivingId)
            put("created_at", 1000L)
        })
        val favId = db.insert("favorites", null, ContentValues().apply {
            put("e164", "12125550155")
            put("display_name", "Mom")
            put("created_at", 1000L)
        })
        val momVoice = File(VoicemailAudio.greetingsDir(context), "mom_driving.m4a").apply {
            writeBytes(byteArrayOf(9, 8, 7, 6))
        }
        db.insert("favorite_messages", null, ContentValues().apply {
            put("favorite_id", favId)
            put("body", "Hi Mom, driving right now")
            put("mode_id", drivingId)
            put("is_selected", 1)
            put("voice_file_path", momVoice.absolutePath)
            put("created_at", 2000L)
        })
        db.insert("favorite_messages", null, ContentValues().apply {
            put("favorite_id", favId)
            put("body", "Hi Mom, general voicemail")
            put("voicemail_text", "Hey Mom, leave a quick voice note!")
            put("is_selected", 1)
            put("created_at", 1000L)
        })

        // Driving mode active -> Mom gets her Driving recording; others get Driving template TTS
        Db.get(context).setSetting(Settings.ACTIVE_MODE_ID, drivingId.toString())
        val momDriving = VoicemailResolver.resolveGreeting(context, "12125550155", "Mom")
        assertEquals(Settings.VM_MODE_RECORDING, momDriving.source)
        assertEquals(momVoice.absolutePath, momDriving.filePath)
        assertEquals("Favorite · Mom (Driving)", momDriving.label)

        val otherDriving = VoicemailResolver.resolveGreeting(context, "12125550199", "Sam")
        assertEquals(Settings.VM_MODE_TTS, otherDriving.source)
        assertEquals("Mode · Driving", otherDriving.label)
        assertEquals("I am driving right now, leave a message.", otherDriving.text)

        // Driving mode off -> Mom gets her custom voicemailText via TTS
        Db.get(context).setSetting(Settings.ACTIVE_MODE_ID, "0")
        val momNormal = VoicemailResolver.resolveGreeting(context, "12125550155", "Mom")
        assertEquals(Settings.VM_MODE_TTS, momNormal.source)
        assertEquals("Favorite · Mom", momNormal.label)
        assertEquals("Hey Mom, leave a quick voice note!", momNormal.text)
    }

    @Test
    fun `audience filter respects favorites only and mode only`() {
        val db = Db.get(context).writableDatabase
        db.insert("favorites", null, ContentValues().apply {
            put("e164", "12125550155")
            put("display_name", "Mom")
            put("created_at", 1000L)
        })
        val meetingId = db.insert("modes", null, ContentValues().apply {
            put("name", "Meeting")
            put("created_at", 1000L)
        })

        Db.get(context).setSetting(Settings.VOICEMAIL_AUDIENCE, Settings.VM_AUDIENCE_FAVORITES)
        assertTrue(VoicemailResolver.shouldAnswerForCall(context, "+12125550155"))
        assertFalse(VoicemailResolver.shouldAnswerForCall(context, "+12125550199"))
        assertFalse(VoicemailResolver.shouldAnswerForCall(context, null))

        Db.get(context).setSetting(Settings.VOICEMAIL_AUDIENCE, Settings.VM_AUDIENCE_MODE_ONLY)
        Db.get(context).setSetting(Settings.ACTIVE_MODE_ID, "0")
        assertFalse(VoicemailResolver.shouldAnswerForCall(context, "+12125550155"))

        Db.get(context).setSetting(Settings.ACTIVE_MODE_ID, meetingId.toString())
        assertTrue(VoicemailResolver.shouldAnswerForCall(context, "+12125550199"))
    }

    @Test
    fun `managed audio path check blocks traversal and call state suppresses missed call SMS for voicemail`() {
        val good = File(VoicemailAudio.greetingsDir(context), "safe.m4a")
        assertTrue(VoicemailAudio.isManagedGreetingPath(context, good.absolutePath))
        assertFalse(VoicemailAudio.isManagedGreetingPath(context, "${good.parent}/../outside.m4a"))

        CallState.onRinging(context, "+12125550155", now = 10_000L)
        val ring = CallState.currentRingSession(context)
        assertNotNull(ring)
        CallState.markVoicemailActive(context, ring!!.sessionId, ring.ringStartedAt)
        assertTrue(CallState.isVoicemailActiveForCurrentSession(context))
        val missed = CallState.onIdle(context, now = 25_000L)
        assertNull("Voicemail-handled call should not emit duplicate missed-call SMS", missed)
    }

    @Test
    fun `sanitizeRoute allows voicemail notification route`() {
        assertEquals("/voicemail", MainActivity.sanitizeRoute("/voicemail"))
        assertEquals("/modes", MainActivity.sanitizeRoute("/modes"))
        assertEquals("/guide", MainActivity.sanitizeRoute("/guide"))
    }

    @Test
    fun `direct mode voicemail greeting and per-mode disable flag work properly`() {
        val db = Db.get(context).writableDatabase
        val modeVoice = File(VoicemailAudio.greetingsDir(context), "sleep_mode.m4a").apply {
            writeBytes(byteArrayOf(4, 5, 6, 7))
        }
        val sleepId = db.insert("modes", null, ContentValues().apply {
            put("name", "Sleeping")
            put("voicemail_enabled", 1)
            put("voicemail_greeting_mode", Settings.VM_MODE_RECORDING)
            put("voicemail_file_path", modeVoice.absolutePath)
            put("created_at", 1000L)
        })
        val focusId = db.insert("modes", null, ContentValues().apply {
            put("name", "Focus")
            put("voicemail_enabled", 0)
            put("voicemail_greeting_mode", "inherit")
            put("created_at", 2000L)
        })
        val driveId = db.insert("modes", null, ContentValues().apply {
            put("name", "Driving")
            put("voicemail_enabled", 1)
            put("voicemail_greeting_mode", Settings.VM_MODE_TTS)
            put("voicemail_text", "Driving now, leave a note {name}.")
            put("created_at", 3000L)
        })

        // Sleeping mode uses its direct recording greeting
        ModeSwitcher.setActiveMode(context, sleepId)
        val sleepGreeting = VoicemailResolver.resolveGreeting(context, "12125550199", "Alex")
        assertEquals(Settings.VM_MODE_RECORDING, sleepGreeting.source)
        assertEquals(modeVoice.absolutePath, sleepGreeting.filePath)
        assertEquals("Mode · Sleeping", sleepGreeting.label)

        // Driving mode uses its direct TTS greeting with placeholder
        ModeSwitcher.setActiveMode(context, driveId)
        val driveGreeting = VoicemailResolver.resolveGreeting(context, "12125550199", "Alex")
        assertEquals(Settings.VM_MODE_TTS, driveGreeting.source)
        assertEquals("Driving now, leave a note Alex.", driveGreeting.text)

        // Focus mode disables voicemail
        ModeSwitcher.setActiveMode(context, focusId)
        assertFalse(VoicemailResolver.shouldAnswerForCall(context, "+12125550199"))

        // ModeSwitcher cycles alphabetically: Normal -> Driving -> Focus -> Sleeping -> Normal
        ModeSwitcher.setActiveMode(context, 0L)
        assertEquals("Driving", ModeSwitcher.cycle(context, 1)?.name)
        assertEquals("Focus", ModeSwitcher.cycle(context, 1)?.name)
        assertEquals("Sleeping", ModeSwitcher.cycle(context, 1)?.name)
        assertNull(ModeSwitcher.cycle(context, 1))
    }

    @Test
    fun `storage cleanup removes expired voicemails and orphan audio files`() {
        val db = Db.get(context).writableDatabase
        val now = System.currentTimeMillis()
        val oldFile = File(VoicemailAudio.voicemailsDir(context), "vm_old.m4a").apply {
            writeBytes(byteArrayOf(1, 2, 3))
        }
        val freshFile = File(VoicemailAudio.voicemailsDir(context), "vm_fresh.m4a").apply {
            writeBytes(byteArrayOf(1, 2, 3, 4))
        }
        val orphanFile = File(VoicemailAudio.greetingsDir(context), "orphan.m4a").apply {
            writeBytes(byteArrayOf(9, 9))
            setLastModified(System.currentTimeMillis() - 60L * 60 * 1000L) // past the settle grace
        }

        db.insert("voicemails", null, ContentValues().apply {
            put("file_path", oldFile.absolutePath)
            put("duration_ms", 5000L)
            put("created_at", now - 40L * 24 * 60 * 60 * 1000L)
            put("is_read", 1)
        })
        db.insert("voicemails", null, ContentValues().apply {
            put("file_path", freshFile.absolutePath)
            put("duration_ms", 5000L)
            put("created_at", now - 2L * 24 * 60 * 60 * 1000L)
            put("is_read", 0)
        })

        val before = VoicemailAudio.storageStats(context)
        assertEquals(1, before.getInt("orphanCount"))

        assertEquals(1, VoicemailAudio.pruneExpiredVoicemails(context, 30))
        assertEquals(1, VoicemailAudio.pruneOrphanFiles(context))
        assertFalse(oldFile.exists())
        assertTrue(freshFile.exists())
        assertFalse(orphanFile.exists())
    }

    @Test
    fun `schedule and rule voicemail works and yields to favorite and protects recordings`() {
        val db = Db.get(context).writableDatabase
        val schedVoice = File(VoicemailAudio.greetingsDir(context), "office_sched.m4a").apply {
            writeBytes(byteArrayOf(3, 2, 1))
        }
        val ruleId = db.insert("rules", null, ContentValues().apply {
            put("position", 0)
            put("enabled", 1)
            put("name", "Office hours")
            put("time_start", 0)
            put("time_end", 1439)
            put("contact_filter", "any")
            put("channel", Db.CHANNEL_SMS)
            put("voicemail_enabled", 1)
            put("voicemail_greeting_mode", Settings.VM_MODE_RECORDING)
            put("voicemail_file_path", schedVoice.absolutePath)
        })
        db.insert("rule_messages", null, ContentValues().apply {
            put("rule_id", ruleId)
            put("position", 0)
            put("body", "In office, will call back.")
        })

        // Non-favorite gets the schedule voicemail recording
        val schedGreeting = VoicemailResolver.resolveGreeting(context, "12125550199", "Sam")
        assertEquals(Settings.VM_MODE_RECORDING, schedGreeting.source)
        assertEquals(schedVoice.absolutePath, schedGreeting.filePath)
        assertEquals("Schedule · Office hours", schedGreeting.label)

        // Schedule recording is NOT pruned as an orphan
        assertEquals(0, VoicemailAudio.pruneOrphanFiles(context))
        assertTrue(schedVoice.exists())

        // Favorite caller overrides the schedule voicemail
        val favId = db.insert("favorites", null, ContentValues().apply {
            put("e164", "12125550155")
            put("display_name", "Mom")
            put("created_at", 1000L)
        })
        db.insert("favorite_messages", null, ContentValues().apply {
            put("favorite_id", favId)
            put("body", "Mom leave a quick message")
            put("is_selected", 1)
            put("created_at", 1000L)
        })
        val favGreeting = VoicemailResolver.resolveGreeting(context, "12125550155", "Mom")
        assertEquals(Settings.VM_MODE_TTS, favGreeting.source)
        assertEquals("Favorite · Mom", favGreeting.label)

        // Disabling voicemail on the schedule stops voicemail for non-favorites
        db.update("rules", ContentValues().apply { put("voicemail_enabled", 0) }, "id = ?", arrayOf(ruleId.toString()))
        assertFalse(VoicemailResolver.shouldAnswerForCall(context, "+12125550199"))
        assertTrue(VoicemailResolver.shouldAnswerForCall(context, "+12125550155"))
    }
}
