package com.example.shoppilot

import android.app.Activity
import android.content.ActivityNotFoundException
import android.speech.RecognizerIntent
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var waiting: MethodChannel.Result? = null
    private var limit = 0
    private var listening: MethodChannel.Result? = null
    private val printers by lazy { Printers(this) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shoppilot/printer").setMethodCallHandler(printers::handle)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shoppilot/voice").setMethodCallHandler { call, result ->
            if (call.method != "listen") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            listening?.success(null)
            listening = result
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, call.argument<String>("language"))
            try {
                startActivityForResult(intent, LISTEN)
            } catch (e: ActivityNotFoundException) {
                listening = null
                result.error("none", "This phone has no voice input. Install or turn on Google voice typing.", null)
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shoppilot/files").setMethodCallHandler { call, result ->
            if (call.method != "pick") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            waiting?.success(null)
            waiting = result
            limit = call.argument<Int>("max")!!
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(call.argument<String>("type")!!)
            startActivityForResult(intent, PICK_FILE)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        printers.onPermission(requestCode, grantResults)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == LISTEN) {
            val words = if (resultCode == Activity.RESULT_OK) data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull() else null
            listening?.success(words)
            listening = null
            return
        }
        if (requestCode != PICK_FILE) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = waiting ?: return
        waiting = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            result.success(null)
            return
        }
        try {
            // One byte over the app's limit is enough to tell it the file is too large.
            val bytes = contentResolver.openInputStream(uri)!!.use { input ->
                val out = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(16384)
                while (out.size() <= limit) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    out.write(buffer, 0, read)
                }
                out.toByteArray()
            }
            result.success(bytes)
        } catch (e: Exception) {
            result.error("read", "Could not read the file", null)
        }
    }

    companion object {
        private const val PICK_FILE = 4201
        private const val LISTEN = 4203
    }
}
