package com.mediai.mediai

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import android.content.ClipData
import android.content.ClipboardManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.os.SystemClock
import java.util.UUID
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileNotFoundException
import java.security.KeyStore
import java.security.MessageDigest
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    companion object {
        // Serialize access across activity recreation. AtomicFile itself has no locking.
        private val io = Executors.newSingleThreadExecutor()
        private var clipLabel: String? = null
        private var clearAt = 0L
    }

    private val handler = Handler(Looper.getMainLooper())
    private val expireClip = Runnable { clearInvitation() }

    private fun clearInvitation() {
        val label = clipLabel ?: return
        // Android restricts background clipboard access. Retry on focus.
        if (!hasWindowFocus() || SystemClock.elapsedRealtime() < clearAt) return
        try {
            val clipboard = getSystemService(ClipboardManager::class.java)
            val description = clipboard.primaryClipDescription ?: return
            if (description.label?.toString() == label) {
                if (Build.VERSION.SDK_INT >= 28) clipboard.clearPrimaryClip()
                else clipboard.setPrimaryClip(ClipData.newPlainText("", ""))
            }
            clipLabel = null
        } catch (_: SecurityException) {
            // Clipboard is unavailable while locked.
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) clearInvitation()
    }

    override fun onDestroy() {
        handler.removeCallbacks(expireClip)
        super.onDestroy()
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(false)
        MethodChannel(engine.dartExecutor.binaryMessenger, "mediai/invitation")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "copy" -> {
                            val code = requireNotNull(call.arguments as? String)
                            require(code.matches(Regex("[A-Za-z0-9_-]{32}")))
                            val label = UUID.randomUUID().toString()
                            val clip = ClipData.newPlainText(label, code)
                            if (Build.VERSION.SDK_INT >= 24) {
                                clip.description.extras = PersistableBundle().apply {
                                    putBoolean("android.content.extra.IS_SENSITIVE", true)
                                }
                            }
                            getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
                            clipLabel = label
                            clearAt = SystemClock.elapsedRealtime() + 60000
                            handler.removeCallbacks(expireClip)
                            handler.postDelayed(expireClip, 60000)
                            result.success(null)
                        }
                        "clear" -> {
                            clearAt = 0L
                            clearInvitation()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("clipboard", "Clipboard unavailable", null)
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "mediai/doses/v1")
            .setMethodCallHandler { call, result ->
                io.execute {
                    try {
                        val owner = requireNotNull(call.argument<String>("owner"))
                        val namespace = call.argument<String>("namespace") ?: "doses"
                        require(namespace == "doses" || namespace == "appointment-reminders")
                        val vault = DoseVault(noBackupFilesDir, owner, namespace)
                        when (call.method) {
                            "read" -> result.success(vault.read())
                            "write" -> {
                                vault.write(requireNotNull(call.argument<String>("value")))
                                result.success(null)
                            }
                            else -> result.notImplemented()
                        }
                    } catch (_: Exception) {
                        result.error("storage", "Secure storage unavailable", null)
                    }
                }
            }
    }
}

private class DoseVault(directory: File, owner: String, namespace: String) {
    // Keep the existing dose vault AAD and alias stable so saved offline doses
    // remain readable. Appointment preferences use a separate encrypted vault.
    private val aad = (if (namespace == "doses") "mediai.doses.v1:$owner"
        else "mediai.appointment-reminders.v1:$owner").toByteArray()
    private val alias = (if (namespace == "doses") "dose-" else "appointment-") + MessageDigest.getInstance("SHA-256")
        .digest(aad).joinToString("") { "%02x".format(it) }
    private val file = AtomicFile(File(directory, alias))
    private val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun key(create: Boolean): SecretKey {
        val existing = store.getKey(alias, null)
        if (existing is SecretKey) return existing
        check(create && !file.baseFile.exists())
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build())
        }.generateKey()
    }

    fun read(): String? {
        val bytes = try {
            file.openRead().use { it.readBytes() }
        } catch (e: FileNotFoundException) {
            if (file.baseFile.exists()) throw e
            return null
        }
        require(bytes.size >= 28)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, bytes, 0, 12))
        cipher.updateAAD(aad)
        return String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.UTF_8)
    }

    fun write(value: String) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(true))
        cipher.updateAAD(aad)
        val iv = cipher.iv
        require(iv.size == 12)
        val encrypted = cipher.doFinal(value.toByteArray())
        val output = file.startWrite()
        try {
            output.write(iv)
            output.write(encrypted)
            output.fd.sync()
            file.finishWrite(output)
        } catch (e: Exception) {
            file.failWrite(output)
            throw e
        }
        check(read() == value)
    }
}
