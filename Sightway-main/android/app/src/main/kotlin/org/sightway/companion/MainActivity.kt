package org.sightway.companion

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private val disk = Executors.newSingleThreadExecutor()
    private val vision = Executors.newSingleThreadExecutor()
    private val model = Vision()
    private var picker: MethodChannel.Result? = null
    private val prefs by lazy { getSharedPreferences("sightway", MODE_PRIVATE) }

    private fun key(): SecretKey {
        val alias = "sightway.camera"
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance("AES", "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build())
        }.generateKey()
    }

    private fun seal(value: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        check(cipher.iv.size == 12)
        return Base64.encodeToString(cipher.iv + cipher.doFinal(value.toByteArray()), Base64.NO_WRAP)
    }

    private fun open(value: String): String {
        val bytes = Base64.decode(value, Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, 12))
        return String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.UTF_8)
    }

    private fun runTask(result: MethodChannel.Result, worker: java.util.concurrent.ExecutorService = disk,
                        task: () -> Any?) {
        worker.execute {
            try {
                val value = task()
                runOnUiThread { if (!isDestroyed) result.success(value) }
            } catch (_: Exception) {
                runOnUiThread { if (!isDestroyed) result.error("device", "Operation failed", null) }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.sightway.companion/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sdk" -> result.success(Build.VERSION.SDK_INT)
                    "read" -> runTask(result) {
                        val name = call.arguments as String
                        prefs.getString(name, null)?.let { if (name == "camera") open(it) else it }
                    }
                    "write" -> runTask(result) {
                        val name = call.argument<String>("key")!!
                        val value = call.argument<String>("value")
                        check(prefs.edit().putString(name,
                            if (value != null && name == "camera") seal(value) else value).commit())
                        null
                    }
                    "pick" -> {
                        if (picker != null) {
                            result.error("busy", "Already selecting a file", null)
                        } else try {
                            picker = result
                            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT)
                                .addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), 9702)
                        } catch (_: Exception) {
                            picker = null
                            result.error("pick", "No document picker", null)
                        }
                    }
                    "detect" -> runTask(result, vision) { model.detect(assets, call.arguments as ByteArray) }
                    "release" -> runTask(result, vision) { model.close(); null }
                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Activity result bridge")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != 9702) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = picker ?: return
        picker = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) { result.success(null); return }
        runTask(result) {
            require(uri.scheme == "content")
            contentResolver.openInputStream(uri)!!.use { stream ->
                val bytes = ByteArray(4097)
                var n = 0
                while (n < bytes.size) {
                    val count = stream.read(bytes, n, bytes.size - n)
                    if (count <= 0) break
                    n += count
                }
                require(n in 1..4096)
                String(bytes, 0, n, Charsets.US_ASCII)
            }
        }
    }

    override fun onDestroy() {
        vision.execute { model.close() }
        vision.shutdown()
        disk.shutdown()
        super.onDestroy()
    }
}
