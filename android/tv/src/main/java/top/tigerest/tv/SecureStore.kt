package top.tigerest.tv

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Texts that must not lie about in the open: the sign-ins of the servers and of the comments. Encrypted with a key that
 * never leaves the television. Some boxes have a keystore that does not work: there the text is kept in the app's own
 * private folder as it is, which no other app can read either.
 */
class SecureStore(context: Context) {
    private val prefs = context.getSharedPreferences("secure", Context.MODE_PRIVATE)

    fun read(name: String): String? {
        val kept = prefs.getString(name, null) ?: return null
        if (kept.startsWith(PLAIN)) return kept.substring(PLAIN.length)
        return runCatching {
            val bytes = Base64.decode(kept, Base64.NO_WRAP)
            val cipher = Cipher.getInstance(FORM)
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, 12))
            String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.UTF_8)
        }.getOrNull()
    }
    /** null removes it. */
    fun write(name: String, text: String?) {
        if (text == null) { prefs.edit().remove(name).commit(); return }
        val sealed = runCatching {
            val cipher = Cipher.getInstance(FORM); cipher.init(Cipher.ENCRYPT_MODE, key())
            Base64.encodeToString(cipher.iv + cipher.doFinal(text.toByteArray()), Base64.NO_WRAP)
        }.getOrElse { PLAIN + text }
        prefs.edit().putString(name, sealed).commit()
    }
    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).setKeySize(256).build())
            generateKey()
        }
    }
    private companion object { const val ALIAS = "tigerest-tv"; const val FORM = "AES/GCM/NoPadding"; const val PLAIN = "plain:" }
}
