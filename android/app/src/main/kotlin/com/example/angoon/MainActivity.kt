package com.example.angoon

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import java.io.ByteArrayOutputStream
import android.content.Intent
import android.provider.CalendarContract
import androidx.core.content.FileProvider
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "angoon/agenda").setMethodCallHandler { call, result ->
            if (call.method != "addEvent") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val intent = Intent(Intent.ACTION_INSERT, CalendarContract.Events.CONTENT_URI)
                .putExtra(CalendarContract.Events.TITLE, call.argument<String>("title"))
                .putExtra(CalendarContract.Events.DESCRIPTION, call.argument<String>("description"))
            try {
                startActivity(intent)
                result.success(null)
            } catch (_: ActivityNotFoundException) {
                result.error("unavailable", "No calendar app available.", null)
            } catch (_: SecurityException) {
                result.error("denied", "Could not open the calendar.", null)
            }
        }
        val channel = MethodChannel(messenger, "angoon/storage", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue())
        val profile = applicationContext.noBackupFilesDir
        channel.setMethodCallHandler { call, result ->
            try {
                val id = call.argument<String>("repository")
                require(id == null || id.matches(Regex("[A-Za-z0-9_-]{1,128}")))
                val root = if (id == null) profile else File(profile, "repositories/$id")
                val vault = IdentityVault(AtomicFile(File(root, "identity.bin")),
                    if (id == null) "angoon.ssh.v1" else "angoon.ssh.v1.$id")
                val gist = IdentityVault(AtomicFile(File(profile, "gist.bin")), "angoon.gist.v1")
                when (call.method) {
                    "clipboardImage" -> result.success(clipboardImage())
                    "gistForget" -> {
                        gist.forget()
                        result.success(null)
                    }
                    "gistRead" -> {
                        if (gist.publicLine() == null) result.success(null)
                        else {
                            val bytes = gist.unlock()
                            try { result.success(bytes) } finally { bytes.fill(0) }
                        }
                    }
                    "gistSave" -> {
                        val bytes = requireNotNull(call.argument<ByteArray>("secret"))
                        try {
                            gist.create("Angoon Gist", bytes, replace = true)
                            result.success(null)
                        } finally { bytes.fill(0) }
                    }
                    "prepareClone" -> {
                        AngoonDocumentsProvider.prepareClone(root)
                        result.success(null)
                    }
                    "documentsChanged" -> {
                        AngoonDocumentsProvider.changed(applicationContext)
                        result.success(null)
                    }
                    "share" -> {
                        val content = requireNotNull(call.argument<String>("text"))
                        val name = call.argument<String>("file")
                        val intent = share(content, name)
                        runOnUiThread {
                            try {
                                startActivity(Intent.createChooser(intent, "Share a copy"))
                                result.success(null)
                            } catch (_: Exception) {
                                result.error("share", "Could not share this note.", null)
                            }
                        }
                    }
                    "root" -> result.success(root.absolutePath)
                    "public" -> result.success(vault.publicLine())
                    "create" -> {
                        val secret = requireNotNull(call.argument<ByteArray>("secret"))
                        try {
                            vault.create(requireNotNull(call.argument<String>("public")), secret)
                            result.success(null)
                        } finally {
                            secret.fill(0)
                        }
                    }
                    "unlock" -> {
                        val secret = vault.unlock()
                        try { result.success(secret) } finally { secret.fill(0) }
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                if (call.method == "clipboardImage") result.error("clipboard", "Cannot read image.", null)
                else if (call.method == "share") result.error("share", "Could not share this note.", null)
                else if (call.method.startsWith("gist")) result.error("gist", "Token storage unavailable.", null)
                else result.error("vault", "Could not access the SSH key. The existing key is unchanged.", null)
            }
        }
    }

    // Called on the storage channel's background queue, only on Paste.
    private fun clipboardImage(): ByteArray? {
        val clipboard = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
        val clip = clipboard.primaryClip ?: return null
        if (clip.itemCount == 0) return null
        val uri = clip.getItemAt(0).uri ?: return null
        if (uri.scheme != "content" || !(clip.description.hasMimeType("image/*") ||
                contentResolver.getType(uri)?.startsWith("image/") == true)) return null
        return requireNotNull(contentResolver.openInputStream(uri)).use { input ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(16384)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                require(output.size() + count <= 32 * 1024 * 1024)
                output.write(buffer, 0, count)
            }
            output.toByteArray()
        }
    }

    private fun share(text: String, name: String?): Intent {
        val intent = Intent(Intent.ACTION_SEND)
        if (name == null) return intent.setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
        require(name == File(name).name && name.endsWith(".md", ignoreCase = true))
        val copies = File(cacheDir, "shared-notes")
        copies.mkdirs()
        val cutoff = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
        copies.listFiles()?.filter { it.lastModified() < cutoff }?.forEach { it.deleteRecursively() }
        val folder = File(copies, java.util.UUID.randomUUID().toString())
        check(folder.mkdir())
        val copy = File(folder, name)
        copy.writeText(text)
        val uri = FileProvider.getUriForFile(this, "$packageName.copies", copy)
        intent.type = "text/markdown"
        intent.putExtra(Intent.EXTRA_STREAM, uri)
        intent.clipData = ClipData.newUri(contentResolver, name, uri)
        return intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
}

private class IdentityVault(private val file: AtomicFile, private val alias: String) {
    private val algorithm = "AES/GCM/NoPadding"

    fun publicLine(): String? {
        if (!file.baseFile.exists() && !File(file.baseFile.path + ".bak").exists()) return null
        return file.openRead().bufferedReader().use { requireNotNull(it.readLine()) }
    }

    // Public line, newline, 12-byte IV, authenticated ciphertext.
    fun create(publicLine: String, secret: ByteArray, replace: Boolean = false) {
        check(replace || this.publicLine() == null)
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .build())
        val cipher = Cipher.getInstance(algorithm)
        val existing = if (replace) keyStore().getKey(alias, null) as? SecretKey else null
        cipher.init(Cipher.ENCRYPT_MODE, existing ?: generator.generateKey())
        val header = (publicLine + "\n").toByteArray()
        cipher.updateAAD(header)
        check(cipher.iv.size == 12)
        val bytes = header + cipher.iv + cipher.doFinal(secret)
        val output = file.startWrite()
        try {
            output.write(bytes)
            file.finishWrite(output)
        } catch (e: Exception) {
            file.failWrite(output)
            throw e
        }
    }

    private fun keyStore() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    fun forget() {
        keyStore().deleteEntry(alias)
        file.delete()
        check(publicLine() == null)
    }

    fun unlock(): ByteArray {
        val store = keyStore()
        val bytes = file.readFully()
        val offset = bytes.indexOf(10.toByte()) + 1
        require(offset > 0 && bytes.size > offset + 12)
        val cipher = Cipher.getInstance(algorithm)
        cipher.init(Cipher.DECRYPT_MODE, store.getKey(alias, null) as SecretKey,
            GCMParameterSpec(128, bytes, offset, 12))
        cipher.updateAAD(bytes, 0, offset)
        return cipher.doFinal(bytes, offset + 12, bytes.size - offset - 12)
    }
}
