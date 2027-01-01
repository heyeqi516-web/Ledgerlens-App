package dev.sierror.ledger

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Keys are bound to the configured endpoint. Nothing here is exported with a book. */
internal class Credentials(context: Context) {
    private val saved = context.getSharedPreferences("ledger_tokens", Context.MODE_PRIVATE)
    init { saved.edit().remove("privateUpdates").apply() }
    private val alias = "dev.sierror.ledger.services.1"
    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val found = store.getKey(alias, null)
        if (found is SecretKey) return found
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        val spec = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256).build()
        generator.init(spec)
        return generator.generateKey()
    }
    private fun encode(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.NO_WRAP)
    fun access(scope: String, operation: String, value: String?): Any? {
        require(scope == "coingecko" || (scope.startsWith("chat:https://") && scope.length <= 400))
        if (operation == "exists") return saved.contains(scope)
        if (operation == "remove") return saved.edit().remove(scope).commit()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        if (operation == "write") {
            require(!value.isNullOrEmpty() && value.length <= 4096)
            cipher.init(Cipher.ENCRYPT_MODE, key())
            cipher.updateAAD(scope.toByteArray())
            val seal = encode(cipher.iv) + "." + encode(cipher.doFinal(value.toByteArray()))
            return saved.edit().putString(scope, seal).commit()
        }
        require(operation == "read")
        val seal = saved.getString(scope, null)?.split(".") ?: return null
        val parameters = GCMParameterSpec(128, Base64.decode(seal[0], Base64.NO_WRAP))
        cipher.init(Cipher.DECRYPT_MODE, key(), parameters)
        cipher.updateAAD(scope.toByteArray())
        return cipher.doFinal(Base64.decode(seal[1], Base64.NO_WRAP)).decodeToString()
    }
}
