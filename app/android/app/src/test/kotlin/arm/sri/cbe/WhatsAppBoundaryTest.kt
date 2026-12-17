package arm.sri.cbe

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * Regression guards verifying preserved WhatsApp boundary identifiers and defaults.
 */
class WhatsAppBoundaryTest {

    @Test
    fun `preserves WhatsApp channel constants and settings keys`() {
        assertEquals("whatsapp", Db.CHANNEL_WHATSAPP)
        assertEquals("both", Db.CHANNEL_BOTH)
        assertEquals("whatsapp_mode", Settings.WHATSAPP_MODE)
        assertEquals("local", Settings.WA_MODE_LOCAL)
        assertEquals("bridge", Settings.WA_MODE_BRIDGE)
        assertEquals("device", Settings.WA_MODE_DEVICE)
        assertEquals("bridge_url", Settings.BRIDGE_URL)
        assertEquals("bridge_token", Settings.BRIDGE_TOKEN)
        assertEquals("bridge_device_id", Settings.BRIDGE_DEVICE_ID)
        assertEquals("bridge_session_id", Settings.BRIDGE_SESSION_ID)
    }
}
