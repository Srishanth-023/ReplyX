package arm.sri.cbe

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TemplateEngineTest {

    @Test
    fun `renders all supported placeholders deterministically`() {
        val data = TemplateEngine.ContextData(
            contactName = "Alex Rivera",
            nowMs = 1_700_000_000_000L,
            attemptIndex = 2,
            callbackEtaMinutes = 15,
            availabilityReason = "in a meeting",
        )
        val out = TemplateEngine.render(
            "Hi {name}, I am {reason} (missed call #{attempt}).",
            data,
        )
        assertEquals("Hi Alex, I am in a meeting (missed call #2).", out)
    }

    @Test
    fun `falls back cleanly when contact name is absent and flags unknown tokens`() {
        val data = TemplateEngine.ContextData(
            contactName = null,
            nowMs = 1_700_000_000_000L,
            attemptIndex = 1,
            callbackEtaMinutes = 10,
            availabilityReason = "driving",
        )
        assertEquals("Hi there!", TemplateEngine.render("Hi {name}!", data))

        val customFallback = data.copy(fallbackName = "friend")
        assertEquals("Hi friend!", TemplateEngine.render("Hi {name}!", customFallback))

        val unknown = TemplateEngine.unknownPlaceholders("Hello {name}, {location}, {bogus}")
        assertEquals(listOf("location", "bogus"), unknown)
        assertTrue(TemplateEngine.unknownPlaceholders("Plain text").isEmpty())
    }
}
