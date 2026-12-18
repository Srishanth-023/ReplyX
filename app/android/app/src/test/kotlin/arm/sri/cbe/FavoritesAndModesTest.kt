package arm.sri.cbe

import android.content.ContentValues
import android.content.Context
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class FavoritesAndModesTest {

    private lateinit var context: Context

    @Before
    fun setUp() {
        Db.resetForTest()
        context = RuntimeEnvironment.getApplication()
        context.deleteDatabase("autoreply.db")
        Db.get(context).setSetting(Settings.DEFAULT_COUNTRY_CODE, "1")
        Db.get(context).setSetting(Settings.DEFAULT_SMS_MESSAGE, "Common default reply")
        Db.get(context).setSetting(Settings.DEFAULT_SMS_ENABLED, "1")
    }

    @After
    fun tearDown() {
        Db.resetForTest()
        context.deleteDatabase("autoreply.db")
    }

    @Test
    fun `favorite custom selected message overrides schedule and common default`() {
        val db = Db.get(context).writableDatabase
        // Add an always-on rule that would otherwise match
        val ruleId = db.insert("rules", null, ContentValues().apply {
            put("position", 0)
            put("enabled", 1)
            put("name", "Schedule rule")
            put("contact_filter", "any")
            put("channel", Db.CHANNEL_SMS)
        })
        db.insert("rule_messages", null, ContentValues().apply {
            put("rule_id", ruleId)
            put("position", 0)
            put("body", "Schedule message")
        })

        // Add favorite caller with multiple general messages, one selected
        val favId = db.insert("favorites", null, ContentValues().apply {
            put("e164", "12125550199")
            put("display_name", "Alex")
            put("created_at", 1000L)
        })
        db.insert("favorite_messages", null, ContentValues().apply {
            put("favorite_id", favId)
            put("body", "Old custom message")
            put("is_selected", 0)
            put("created_at", 1000L)
        })
        db.insert("favorite_messages", null, ContentValues().apply {
            put("favorite_id", favId)
            put("body", "Selected custom for Alex")
            put("is_selected", 1)
            put("created_at", 2000L)
        })

        val favMatch = RuleEngine.match(
            context = context,
            e164 = "12125550199",
            attemptIndex = 1,
            at = 1_700_000_000_000L,
            knownOverride = true,
        )
        assertNotNull(favMatch)
        assertEquals(listOf("Selected custom for Alex"), favMatch!!.messages)

        // Non-favorite still gets schedule rule
        val otherMatch = RuleEngine.match(
            context = context,
            e164 = "12125550100",
            attemptIndex = 1,
            at = 1_700_000_000_000L,
            knownOverride = false,
        )
        assertNotNull(otherMatch)
        assertEquals(listOf("Schedule message"), otherMatch!!.messages)
    }

    @Test
    fun `active mode switches both template reply and favorite mode-mapped message`() {
        val db = Db.get(context).writableDatabase
        val drivingId = db.insert("modes", null, ContentValues().apply {
            put("name", "Driving")
            put("created_at", 1000L)
        })
        db.insert("message_templates", null, ContentValues().apply {
            put("body", "Driving right now — will call later.")
            put("mode_id", drivingId)
            put("created_at", 1000L)
        })

        val favId = db.insert("favorites", null, ContentValues().apply {
            put("e164", "12125550155")
            put("display_name", "Mom")
            put("created_at", 1000L)
        })
        db.insert("favorite_messages", null, ContentValues().apply {
            put("favorite_id", favId)
            put("body", "Hi Mom, busy now")
            put("is_selected", 1)
            put("created_at", 1000L)
        })
        db.insert("favorite_messages", null, ContentValues().apply {
            put("favorite_id", favId)
            put("body", "Mom I am driving, call you when parked")
            put("mode_id", drivingId)
            put("is_selected", 1)
            put("created_at", 2000L)
        })

        // Activate Driving mode
        Db.get(context).setSetting(Settings.ACTIVE_MODE_ID, drivingId.toString())

        val momMatch = RuleEngine.match(
            context = context,
            e164 = "12125550155",
            attemptIndex = 1,
            at = 1_700_000_000_000L,
            knownOverride = true,
        )
        assertEquals(listOf("Mom I am driving, call you when parked"), momMatch?.messages)

        val callerMatch = RuleEngine.match(
            context = context,
            e164 = "12125550188",
            attemptIndex = 1,
            at = 1_700_000_000_000L,
            knownOverride = false,
        )
        assertEquals(listOf("Driving right now — will call later."), callerMatch?.messages)

        // Deactivate mode -> Mom falls back to her selected general message, other falls back to default
        Db.get(context).setSetting(Settings.ACTIVE_MODE_ID, "0")

        val momNormal = RuleEngine.match(
            context = context,
            e164 = "12125550155",
            attemptIndex = 1,
            at = 1_700_000_000_000L,
            knownOverride = true,
        )
        assertEquals(listOf("Hi Mom, busy now"), momNormal?.messages)

        val callerNormal = RuleEngine.match(
            context = context,
            e164 = "12125550188",
            attemptIndex = 1,
            at = 1_700_000_000_000L,
            knownOverride = false,
        )
        assertEquals(listOf("Common default reply"), callerNormal?.messages)
    }
}
