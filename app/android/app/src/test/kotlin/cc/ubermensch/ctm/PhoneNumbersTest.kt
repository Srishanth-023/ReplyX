package cc.ubermensch.ctm

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PhoneNumbersTest {

    @Test
    fun `normalizes international and national formats accurately`() {
        assertEquals("12125551234", PhoneNumbers.toReplyE164("+1 (212) 555-1234", "1"))
        assertEquals("12125551234", PhoneNumbers.toReplyE164("2125551234", "1"))
        assertEquals("447700900123", PhoneNumbers.toReplyE164("07700 900123", "44"))
        assertEquals("447700900123", PhoneNumbers.toReplyE164("+44 07700 900123", "44"))
        assertEquals("919876543210", PhoneNumbers.toReplyE164("09876543210", "91"))
        assertEquals("919876543210", PhoneNumbers.toReplyE164("9876543210", "91"))
        assertEquals("905321112233", PhoneNumbers.toReplyE164("0532 111 22 33", "90"))
        assertEquals("49301234567", PhoneNumbers.toReplyE164("0049 30 1234567", "1"))
        assertEquals("447700900123", PhoneNumbers.toReplyE164("011 44 7700 900123", "1"))
        assertEquals("819012345678", PhoneNumbers.toReplyE164("0011 81 90 1234 5678", "61"))
    }

    @Test
    fun `blocks withheld alphanumeric short codes emergency and premium destinations`() {
        val withheld = PhoneNumbers.classify("Private", "1")
        assertEquals(PhoneNumbers.DestinationClass.WITHHELD, withheld.classification)
        assertFalse(withheld.isReplyAllowed)
        assertNull(PhoneNumbers.toReplyE164("unknown", "1"))
        assertNull(PhoneNumbers.toReplyE164("-1", "1"))

        val alpha = PhoneNumbers.classify("VM-HDFCBK", "91")
        assertEquals(PhoneNumbers.DestinationClass.INVALID, alpha.classification)
        assertFalse(alpha.isReplyAllowed)

        val shortCode = PhoneNumbers.classify("56161", "91")
        assertEquals(PhoneNumbers.DestinationClass.SHORT_CODE, shortCode.classification)
        assertFalse(shortCode.isReplyAllowed)
        assertNull(PhoneNumbers.toReplyE164("56161", "91"))

        val emergency = PhoneNumbers.classify("911", "1")
        assertEquals(PhoneNumbers.DestinationClass.EMERGENCY, emergency.classification)
        assertFalse(emergency.isReplyAllowed)

        val emergencyEu = PhoneNumbers.classify("112", "49")
        assertEquals(PhoneNumbers.DestinationClass.EMERGENCY, emergencyEu.classification)
        assertFalse(emergencyEu.isReplyAllowed)

        val premiumUs = PhoneNumbers.classify("+1 900 555 0199", "1")
        assertEquals(PhoneNumbers.DestinationClass.PREMIUM_OR_SERVICE, premiumUs.classification)
        assertFalse(premiumUs.isReplyAllowed)

        val tollFree = PhoneNumbers.classify("+1 800 555 0100", "1")
        assertEquals(PhoneNumbers.DestinationClass.PREMIUM_OR_SERVICE, tollFree.classification)
        assertFalse(tollFree.isReplyAllowed)

        val satellite = PhoneNumbers.classify("+881631112233", "1")
        assertEquals(PhoneNumbers.DestinationClass.PREMIUM_OR_SERVICE, satellite.classification)
        assertFalse(satellite.isReplyAllowed)
    }

    @Test
    fun `prevents cross country suffix collisions in sameNumber`() {
        assertTrue(PhoneNumbers.sameNumber("12125551234", "+1 (212) 555-1234"))
        assertFalse(PhoneNumbers.sameNumber("15551234567", "445551234567"))
        assertFalse(PhoneNumbers.sameNumber("919876543210", "909876543210"))
    }

    @Test
    fun `formats numbers consistently`() {
        assertEquals("+1 (212) 555-1234", PhoneNumbers.pretty("12125551234"))
        assertEquals("+90 532 111 22 33", PhoneNumbers.pretty("905321112233"))
        assertEquals("Unknown", PhoneNumbers.pretty(null))
    }
}
