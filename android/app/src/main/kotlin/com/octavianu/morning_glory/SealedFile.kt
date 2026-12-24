package com.octavianu.morning_glory

import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

// Text locked with a password: MAGIC, salt, nonce, then AES-GCM, which also notices any change.
// Never change this format: files saved by an older version must still open.
object SealedFile {
    private val MAGIC = "MGSAVE1\n".toByteArray()
    private const val SALT = 16
    private const val NONCE = 12
    private const val TAG_BITS = 128
    private const val ROUNDS = 600_000

    class NotOurs : Exception()

    fun seal(text: String, password: String): ByteArray {
        val random = SecureRandom()
        val salt = ByteArray(SALT).also(random::nextBytes)
        val nonce = ByteArray(NONCE).also(random::nextBytes)
        return MAGIC + salt + nonce + cipher(Cipher.ENCRYPT_MODE, password, salt, nonce).doFinal(text.toByteArray())
    }

    // Throws NotOurs, or AEADBadTagException for a wrong password or a damaged file.
    fun open(file: ByteArray, password: String): String {
        val start = MAGIC.size + SALT + NONCE
        if (file.size < start + TAG_BITS / 8 || !file.copyOf(MAGIC.size).contentEquals(MAGIC)) throw NotOurs()
        val salt = file.copyOfRange(MAGIC.size, MAGIC.size + SALT)
        val nonce = file.copyOfRange(MAGIC.size + SALT, start)
        return String(cipher(Cipher.DECRYPT_MODE, password, salt, nonce).doFinal(file, start, file.size - start))
    }

    private fun cipher(mode: Int, password: String, salt: ByteArray, nonce: ByteArray): Cipher {
        val spec = PBEKeySpec(password.toCharArray(), salt, ROUNDS, 256)
        val key = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
        return Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(mode, SecretKeySpec(key, "AES"), GCMParameterSpec(TAG_BITS, nonce))
            updateAAD(MAGIC)
        }
    }
}
