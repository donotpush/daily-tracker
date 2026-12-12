package com.donotpush.daily_tracker

import android.net.Uri
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

// FlutterFragmentActivity is required by the health plugin (Health Connect
// permission dialog). The channel below saves/opens files through Android's
// system file picker, so no storage permission is needed.
class MainActivity : FlutterFragmentActivity() {
    private var pendingResult: MethodChannel.Result? = null
    private var pendingBytes: ByteArray? = null

    private val createDocument =
        registerForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) { uri: Uri? ->
            val result = pendingResult
            val bytes = pendingBytes
            pendingResult = null
            pendingBytes = null
            if (result == null) return@registerForActivityResult
            if (uri == null || bytes == null) {
                result.success(false)
                return@registerForActivityResult
            }
            try {
                val out = contentResolver.openOutputStream(uri, "wt") ?: throw IllegalStateException("Could not open the file")
                out.use { it.write(bytes) }
                result.success(true)
            } catch (e: Exception) {
                result.error("WRITE_FAILED", e.message, null)
            }
        }

    private val openDocument =
        registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
            val result = pendingResult
            pendingResult = null
            if (result == null) return@registerForActivityResult
            if (uri == null) {
                result.success(null)
                return@registerForActivityResult
            }
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                    ?: throw IllegalStateException("Could not open the file")
                result.success(bytes)
            } catch (e: Exception) {
                result.error("READ_FAILED", e.message, null)
            }
        }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "daily_tracker/platform").setMethodCallHandler { call, result ->
            when (call.method) {
                "timeZone" -> result.success(TimeZone.getDefault().id)
                "saveFile" -> {
                    if (pendingResult != null) {
                        result.error("BUSY", "A file dialog is already open", null)
                    } else {
                        pendingResult = result
                        pendingBytes = call.argument<ByteArray>("bytes")
                        createDocument.launch(call.argument<String>("name") ?: "export")
                    }
                }
                "openFile" -> {
                    if (pendingResult != null) {
                        result.error("BUSY", "A file dialog is already open", null)
                    } else {
                        pendingResult = result
                        openDocument.launch(arrayOf("*/*"))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
