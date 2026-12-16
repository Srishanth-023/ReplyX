package cc.ubermensch.ctm

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class BackupCryptoTest {

    @Test
    fun `encrypts and decrypts portable configuration envelopes with unique random IV and salt`() {
        val sampleJson = """{"schemaVersion":5,"rules":[{"name":"First call"}],"numbers":["+919876543210"]}"""
        val env1 = BackupCrypto.encrypt(sampleJson, "correct-horse-battery", iterations = 50_000)
        val env2 = BackupCrypto.encrypt(sampleJson, "correct-horse-battery", iterations = 50_000)

        assertTrue(BackupCrypto.isEncryptedEnvelope(env1))
        assertEquals(BackupCrypto.FORMAT_ID, env1.getString("format"))
        assertEquals(BackupCrypto.FORMAT_VERSION, env1.getInt("version"))
        assertNotEquals(env1.getString("salt"), env2.getString("salt"))
        assertNotEquals(env1.getString("iv"), env2.getString("iv"))
        assertNotEquals(env1.getString("ciphertext"), env2.getString("ciphertext"))
        assertFalse(env1.toString().contains("9876543210"))

        val recovered = BackupCrypto.decrypt(env1, "correct-horse-battery")
        assertEquals(sampleJson, recovered)
    }

    @Test
    fun `rejects wrong passphrase and tampered envelopes via GCM tag`() {
        val env = BackupCrypto.encrypt("""{"ok":true}""", "secret123", iterations = 50_000)

        try {
            BackupCrypto.decrypt(env, "wrong-password")
            org.junit.Assert.fail("Expected wrong passphrase rejection")
        } catch (expected: IllegalArgumentException) {
            assertTrue(expected.message!!.contains("Wrong passphrase", ignoreCase = true))
        }

        // Tamper ciphertext byte
        val badCipher = org.json.JSONObject(env.toString())
        val ct = badCipher.getString("ciphertext")
        val flipped = (if (ct.first() == 'A') 'B' else 'A') + ct.substring(1)
        badCipher.put("ciphertext", flipped)
        try {
            BackupCrypto.decrypt(badCipher, "secret123")
            org.junit.Assert.fail("Expected tampered ciphertext rejection")
        } catch (_: IllegalArgumentException) {
            // Expected GCM auth failure.
        }

        // Tamper AAD-authenticated iteration metadata
        val badIter = org.json.JSONObject(env.toString()).put("iterations", 50_001)
        try {
            BackupCrypto.decrypt(badIter, "secret123")
            org.junit.Assert.fail("Expected tampered header AAD rejection")
        } catch (_: IllegalArgumentException) {
            // Expected AAD mismatch.
        }
    }

    @Test(expected = IllegalArgumentException::class)
    fun `rejects short passphrases on encryption`() {
        BackupCrypto.encrypt("""{"ok":true}""", "12345")
    }
}
