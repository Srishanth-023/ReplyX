package cc.ubermensch.ctm

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PhoneNumbersTest {

    @Test
    fun `normalizes diverse international and national numbering plans accurately`() {
        // US / NANP valid fictional 555-01xx & real subscriber patterns
        assertEquals("12125550100", PhoneNumbers.toReplyE164("+1 (212) 555-0100", "1"))
        assertEquals("12125550100", PhoneNumbers.toReplyE164("2125550100", "1"))
        // UK mobile + trunk 0 stripping even when entered after +44
        assertEquals("447911123456", PhoneNumbers.toReplyE164("07911 123456", "44"))
        assertEquals("447911123456", PhoneNumbers.toReplyE164("+44 07911 123456", "44"))
        // India mobile (10 digits starting 6-9) & trunk 0
        assertEquals("919876543210", PhoneNumbers.toReplyE164("09876543210", "91"))
        assertEquals("919876543210", PhoneNumbers.toReplyE164("9876543210", "91"))
        assertEquals("919123456789", PhoneNumbers.toReplyE164("9123456789", "91"))
        // Italy MUST preserve leading 0 in E.164 for fixed-line numbers
        assertEquals("390212345678", PhoneNumbers.toReplyE164("+39 02 12345678", "39"))
        assertEquals("390212345678", PhoneNumbers.toReplyE164("02 12345678", "39"))
        // Turkey mobile
        assertEquals("905321112233", PhoneNumbers.toReplyE164("0532 111 22 33", "90"))
        // International dialing prefixes (00 from EU, 011 from NANP, 0011 from AU, 8 trunk in RU)
        assertEquals("49301234567", PhoneNumbers.toReplyE164("0049 30 1234567", "1"))
        assertEquals("447911123456", PhoneNumbers.toReplyE164("011 44 7911 123456", "1"))
        assertEquals("819012345678", PhoneNumbers.toReplyE164("0011 81 90 1234 5678", "61"))
        assertEquals("79161234567", PhoneNumbers.toReplyE164("8 916 123 45 67", "7"))
        // Variable national lengths, tel: scheme, & Unicode directional markers
        assertEquals("5511987654321", PhoneNumbers.toReplyE164("tel:+55 (11) 98765-4321", "1"))
        assertEquals("971501234567", PhoneNumbers.toReplyE164("\u202A+971 50 123 4567\u202C", "1"))
    }

    @Test
    fun `blocks withheld alphanumeric short codes emergency toll-free and premium destinations`() {
        val withheld = PhoneNumbers.classify("Private", "1")
        assertEquals(PhoneNumbers.DestinationClass.WITHHELD, withheld.classification)
        assertFalse(withheld.isReplyAllowed)
        assertNull(PhoneNumbers.toReplyE164("unknown", "1"))
        assertNull(PhoneNumbers.toReplyE164("-1", "1"))
        assertNull(PhoneNumbers.toReplyE164("", "91"))

        val alpha = PhoneNumbers.classify("VM-HDFCBK", "91")
        assertEquals(PhoneNumbers.DestinationClass.INVALID, alpha.classification)
        assertFalse(alpha.isReplyAllowed)

        val vanity = PhoneNumbers.classify("+1-800-FLOWERS", "1")
        assertEquals(PhoneNumbers.DestinationClass.INVALID, vanity.classification)
        assertFalse(vanity.isReplyAllowed)

        val shortCode = PhoneNumbers.classify("56161", "91")
        assertEquals(PhoneNumbers.DestinationClass.SHORT_CODE, shortCode.classification)
        assertFalse(shortCode.isReplyAllowed)
        assertNull(PhoneNumbers.toReplyE164("56161", "91"))

        for ((raw, cc) in listOf("911" to "1", "112" to "49", "999" to "44", "100" to "91", "108" to "91")) {
            val em = PhoneNumbers.classify(raw, cc)
            assertEquals("Expected EMERGENCY for $raw/$cc", PhoneNumbers.DestinationClass.EMERGENCY, em.classification)
            assertFalse(em.isReplyAllowed)
        }

        for ((raw, cc) in listOf(
            "+1 900 555 0199" to "1",
            "+1 800 555 0100" to "1",
            "+44 800 1111" to "44",
            "+49 900 1234567" to "49",
            "+91 1800 112 233" to "91",
            "+881631112233" to "1",
        )) {
            val res = PhoneNumbers.classify(raw, cc)
            assertEquals("Expected PREMIUM_OR_SERVICE for $raw", PhoneNumbers.DestinationClass.PREMIUM_OR_SERVICE, res.classification)
            assertFalse(res.isReplyAllowed)
        }

        // Overlong / impossible / all-zeros inputs
        assertEquals(PhoneNumbers.DestinationClass.INVALID, PhoneNumbers.classify("0000000000", "91").classification)
        assertEquals(PhoneNumbers.DestinationClass.INVALID, PhoneNumbers.classify("+12345678901234567", "1").classification)
        assertEquals(PhoneNumbers.DestinationClass.INVALID, PhoneNumbers.classify("+15550101234", "1").classification)
        assertEquals(PhoneNumbers.DestinationClass.INVALID, PhoneNumbers.classify("+44 7700 900123", "44").classification)
    }

    @Test
    fun `prevents cross-country suffix collisions while supporting legacy local canonicalization`() {
        assertTrue(PhoneNumbers.sameNumber("12125550100", "+1 (212) 555-0100"))
        assertTrue(PhoneNumbers.sameNumber("09876543210", "+919876543210", "91"))
        assertTrue(PhoneNumbers.sameNumber("9876543210", "+91 98765 43210", "91"))
        assertTrue(PhoneNumbers.sameNumber("02 12345678", "+39 02 12345678", "39"))

        assertFalse(PhoneNumbers.sameNumber("15551234567", "445551234567"))
        assertFalse(PhoneNumbers.sameNumber("919876543210", "909876543210"))
        assertFalse(PhoneNumbers.sameNumber("919876543210", "+90 9876543210", "91"))
    }

    @Test
    fun `formats numbers consistently using international libphonenumber conventions`() {
        assertTrue(PhoneNumbers.pretty("12125550100").startsWith("+1 212"))
        assertTrue(PhoneNumbers.pretty("905321112233").startsWith("+90 532"))
        assertEquals("+39 02 1234 5678", PhoneNumbers.pretty("390212345678"))
        assertEquals("Unknown", PhoneNumbers.pretty(null))
        assertNotNull(PhoneNumbers.countryCodeForIso("in"))
        assertEquals("91", PhoneNumbers.countryCodeForIso("IN"))
        assertEquals("1", PhoneNumbers.countryCodeForIso("us"))
    }
}
