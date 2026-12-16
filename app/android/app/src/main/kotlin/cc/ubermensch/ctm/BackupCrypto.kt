package cc.ubermensch.ctm

import org.json.JSONObject
import java.nio.charset.StandardCharsets
import java.security.SecureRandom
import java.util.Arrays
import java.util.Base64
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/**
 * Versioned portable backup encryption using PBKDF2-HMAC-SHA256 + AES-256-GCM.
 *
 * Format (v2):
 * ```json
 * {
 *   "format": "replyx-backup",
 *   "version": 2,
 *   "kdf": "PBKDF2WithHmacSHA256",
 *   "iterations": 210000,
 *   "cipher": "AES/GCM/NoPadding",
 *   "salt": "<base64>",
 *   "iv": "<base64>",
 *   "ciphertext": "<base64>"
 * }
 * ```
 * Tampering with any header field or ciphertext fails GCM tag verification via AAD.
 */
object BackupCrypto {

    const val FORMAT_ID = "replyx-backup"
    const val FORMAT_VERSION = 2
    const val KDF_NAME = "PBKDF2WithHmacSHA256"
    const val CIPHER_NAME = "AES/GCM/NoPadding"
    const val DEFAULT_ITERATIONS = 210_000
    const val MIN_PASSPHRASE_LENGTH = 6
    const val MAX_PAYLOAD_BYTES = 2 * 1024 * 1024 // 2 MiB guard

    private const val SALT_BYTES = 16
    private const val IV_BYTES = 12
    private const val KEY_BITS = 256
    private const val TAG_BITS = 128

    private val random = SecureRandom()

    fun isEncryptedEnvelope(json: JSONObject): Boolean =
        json.optString("format") == FORMAT_ID

    fun encrypt(
        plaintext: String,
        passphrase: String,
        iterations: Int = DEFAULT_ITERATIONS,
    ): JSONObject {
        val trimmed = passphrase.trim()
        if (trimmed.length < MIN_PASSPHRASE_LENGTH) {
            throw IllegalArgumentException(
                "Passphrase must be at least $MIN_PASSPHRASE_LENGTH characters",
            )
        }
        val plainBytes = plaintext.toByteArray(StandardCharsets.UTF_8)
        if (plainBytes.size > MAX_PAYLOAD_BYTES) {
            throw IllegalArgumentException("Backup payload exceeds maximum supported size")
        }

        val salt = ByteArray(SALT_BYTES).also { random.nextBytes(it) }
        val iv = ByteArray(IV_BYTES).also { random.nextBytes(it) }
        val keyBytes = deriveKey(passphrase.toCharArray(), salt, iterations)

        return try {
            val cipher = Cipher.getInstance(CIPHER_NAME)
            val keySpec = SecretKeySpec(keyBytes, "AES")
            cipher.init(Cipher.ENCRYPT_MODE, keySpec, GCMParameterSpec(TAG_BITS, iv))
            cipher.updateAAD(aadBytes(FORMAT_VERSION, KDF_NAME, iterations))
            val encrypted = cipher.doFinal(plainBytes)

            val enc = Base64.getEncoder()
            JSONObject()
                .put("format", FORMAT_ID)
                .put("version", FORMAT_VERSION)
                .put("kdf", KDF_NAME)
                .put("iterations", iterations)
                .put("cipher", CIPHER_NAME)
                .put("salt", enc.encodeToString(salt))
                .put("iv", enc.encodeToString(iv))
                .put("ciphertext", enc.encodeToString(encrypted))
        } finally {
            Arrays.fill(keyBytes, 0.toByte())
        }
    }

    fun decrypt(envelope: JSONObject, passphrase: String): String {
        if (!isEncryptedEnvelope(envelope)) {
            throw IllegalArgumentException("Not an encrypted ReplyX backup envelope")
        }
        val version = envelope.optInt("version", -1)
        if (version != FORMAT_VERSION) {
            throw IllegalArgumentException("Unsupported encrypted backup version: $version")
        }
        val kdf = envelope.optString("kdf", "")
        if (kdf != KDF_NAME) {
            throw IllegalArgumentException("Unsupported key derivation function: $kdf")
        }
        val cipherName = envelope.optString("cipher", "")
        if (cipherName != CIPHER_NAME) {
            throw IllegalArgumentException("Unsupported backup cipher: $cipherName")
        }
        val iterations = envelope.optInt("iterations", 0)
        if (iterations !in 50_000..1_000_000) {
            throw IllegalArgumentException("Invalid KDF iteration count")
        }
        if (passphrase.isEmpty()) {
            throw IllegalArgumentException("Backup passphrase is required")
        }

        val dec = Base64.getDecoder()
        val salt = decodeStrict(dec, envelope.optString("salt", ""), SALT_BYTES)
        val iv = decodeStrict(dec, envelope.optString("iv", ""), IV_BYTES)
        val ciphertext = try {
            dec.decode(envelope.optString("ciphertext", ""))
        } catch (_: IllegalArgumentException) {
            throw IllegalArgumentException("Corrupted backup ciphertext encoding")
        }
        if (ciphertext.size < 16 || ciphertext.size > MAX_PAYLOAD_BYTES) {
            throw IllegalArgumentException("Invalid encrypted backup payload size")
        }

        val keyBytes = deriveKey(passphrase.toCharArray(), salt, iterations)
        return try {
            val cipher = Cipher.getInstance(CIPHER_NAME)
            cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(keyBytes, "AES"), GCMParameterSpec(TAG_BITS, iv))
            cipher.updateAAD(aadBytes(version, kdf, iterations))
            val plain = cipher.doFinal(ciphertext)
            String(plain, StandardCharsets.UTF_8)
        } catch (_: AEADBadTagException) {
            throw IllegalArgumentException("Wrong passphrase or corrupted backup file")
        } finally {
            Arrays.fill(keyBytes, 0.toByte())
        }
    }

    private fun deriveKey(chars: CharArray, salt: ByteArray, iterations: Int): ByteArray {
        val spec = PBEKeySpec(chars, salt, iterations, KEY_BITS)
        return try {
            SecretKeyFactory.getInstance(KDF_NAME).generateSecret(spec).encoded
        } finally {
            Arrays.fill(chars, '\u0000')
            spec.clearPassword()
        }
    }

    private fun aadBytes(version: Int, kdf: String, iterations: Int): ByteArray =
        "$FORMAT_ID:v$version:$kdf:$iterations".toByteArray(StandardCharsets.UTF_8)

    private fun decodeStrict(decoder: Base64.Decoder, raw: String, exactBytes: Int): ByteArray {
        val decoded = try {
            decoder.decode(raw)
        } catch (_: IllegalArgumentException) {
            throw IllegalArgumentException("Malformed backup encoding")
        }
        if (decoded.size != exactBytes) {
            throw IllegalArgumentException("Invalid backup cryptographic parameter length")
        }
        return decoded
    }
}
