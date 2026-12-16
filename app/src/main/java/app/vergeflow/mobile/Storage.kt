// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import org.json.JSONObject
import java.io.File
import java.io.InputStream
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal fun InputStream.limited(): ByteArray {
    val buf = ByteArray(16 * 1024)
    val out = java.io.ByteArrayOutputStream()
    while (true) {
        val n = read(buf)
        if (n < 0) break
        if (out.size() + n > LIMIT) throw FlowIssue("too_large")
        out.write(buf, 0, n)
    }
    if (out.size() == 0) throw FlowIssue("empty_profile")
    return out.toByteArray()
}

internal class Vault(context: Context) {
    private val dir = File(context.noBackupFilesDir, "profiles").apply { mkdirs() }
    private val key: SecretKey by lazy {
        val alias = "vf.profiles.v1"
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(alias, null) as? SecretKey) ?: KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).setKeySize(256).build())
            generateKey()
        }
    }
    private val index = "index.v1"
    private fun file(id: String) = AtomicFile(File(dir, id))
    @Synchronized private fun get(id: String): ByteArray {
        val bytes = file(id).readFully()
        require(bytes.size >= 28)
        return Cipher.getInstance("AES/GCM/NoPadding").run {
            init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, bytes, 0, 12))
            updateAAD(id.toByteArray())
            doFinal(bytes, 12, bytes.size - 12)
        }
    }
    @Synchronized private fun put(id: String, data: ByteArray) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key)
        cipher.updateAAD(id.toByteArray())
        check(cipher.iv.size == 12)
        val encrypted = cipher.doFinal(data)
        val f = file(id)
        val output = f.startWrite()
        try {
            output.write(cipher.iv)
            output.write(encrypted)
            f.finishWrite(output)
        } catch (e: Exception) {
            f.failWrite(output)
            throw e
        }
    }
    fun load(): Settings {
        val value = if (file(index).baseFile.exists() || File(dir, "$index.bak").exists()) Settings.from(JSONObject(String(get(index), Charsets.UTF_8))) else Settings()
        val keep = value.profiles.map { it.revision }.toSet()
        dir.listFiles()?.filter { it.name.endsWith(".flow") && it.name !in keep }?.forEach { it.delete() }
        return value
    }
    fun save(value: Settings) = put(index, value.toJson().toString().toByteArray())
    fun read(p: Profile) = get(p.revision)
    fun write(bytes: ByteArray) = (UUID.randomUUID().toString() + ".flow").also { put(it, bytes) }
    @Synchronized fun delete(id: String) { if (id.endsWith(".flow")) file(id).delete() }
}

internal object Core {
    init { System.loadLibrary("vergeflow") }
    external fun bindService(service: FlowVpn?): Boolean
    private external fun call(request: ByteArray, body: ByteArray?, fd: Int): ByteArray?
    fun run(op: String, request: JSONObject = JSONObject(), body: ByteArray? = null, fd: Int = -1): JSONObject {
        val bytes = call(request.put("op", op).toString().toByteArray(), body, fd) ?: throw FlowIssue("core_failed")
        val data = JSONObject(String(bytes, Charsets.UTF_8))
        data.optString("error").takeIf { it.isNotBlank() }?.let { throw FlowIssue(Translations.current.errors[it] ?: "core_failed") }
        return data
    }
}
