package arm.sri.cbe

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Seals the bridge bearer token with a non-exportable Android Keystore key (AES-256-GCM),
 * so a copied database or rooted-file dump does not yield a usable token.
 * Stored form: `enc1:` + base64(iv || ciphertext). Unprefixed values are legacy plaintext.
 */
object TokenVault {
    const val PREFIX = "enc1:"
    private const val TAG = "TokenVault"
    private const val ALIAS = "replyx_bridge_token"
    private const val TRANSFORM = "AES/GCM/NoPadding"
    private const val IV_BYTES = 12

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(
                ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return gen.generateKey()
    }

    /** Returns the sealed form, or [plain] unchanged if the Keystore is unavailable. */
    fun seal(plain: String): String = try {
        val c = Cipher.getInstance(TRANSFORM).apply { init(Cipher.ENCRYPT_MODE, key()) }
        PREFIX + Base64.encodeToString(c.iv + c.doFinal(plain.toByteArray()), Base64.NO_WRAP)
    } catch (e: Exception) {
        AppLog.w(TAG, "keystore unavailable; token left unsealed", e)
        plain
    }

    /** Plain token, or null if a sealed value can no longer be decrypted (key lost). */
    fun open(stored: String): String? {
        if (!stored.startsWith(PREFIX)) return stored
        return try {
            val raw = Base64.decode(stored.removePrefix(PREFIX), Base64.NO_WRAP)
            val c = Cipher.getInstance(TRANSFORM).apply {
                init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, raw, 0, IV_BYTES))
            }
            String(c.doFinal(raw, IV_BYTES, raw.size - IV_BYTES))
        } catch (e: Exception) {
            AppLog.w(TAG, "could not unseal token", e)
            null
        }
    }
}
