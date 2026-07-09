package com.thundfruit.thunderfruits

import android.app.Activity
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.view.WindowManager
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream

/**
 * MainActivity — Thunder Fruits shell bridge.
 *
 * Provides the [PICKER_CHANNEL] method channel used by
 * lib/curtain/partner_canvas.dart to satisfy `<input type="file">`
 * uploads inside the gray-mode WebView.  The pending Flutter result
 * is captured before dispatching the OS chooser and resumed inside
 * [onActivityResult] with the resolved absolute paths.
 *
 * Additionally forces the system UI to draw behind the status/nav
 * bars so the Flutter SafeArea math resolves consistently on devices
 * with camera cut-outs (Samsung Fold, Pixel 8, etc.).
 */
class MainActivity : FlutterActivity() {

    private companion object {
        // [FINGERPRINT] Unique channel name — must match the constant
        // in lib/curtain/partner_canvas.dart. Do NOT share with sibling
        // projects.
        const val PICKER_CHANNEL = "thundfruit/file_pick_bridge"
        const val PICKER_REQ = 0x9F31
    }

    private var pendingPicker: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Edge-to-edge so the Flutter side controls status bar cover.
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            window.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED)
        }
        // OneLink / thunderfruits:// intent capture is handled by the
        // AppsFlyer SDK's own attribution pipeline (onDeepLinking).
        // We intentionally do NOT bridge the intent to Flutter here —
        // that duplicated attribution and broke offline commits.
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PICKER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFiles" -> {
                        val multi = (call.argument<Boolean>("multi")) ?: false
                        launchPicker(multi, result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun launchPicker(multi: Boolean, result: MethodChannel.Result) {
        pendingPicker = result
        val chooser = Intent(Intent.ACTION_GET_CONTENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            if (multi) putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        try {
            startActivityForResult(Intent.createChooser(chooser, "Pick a file"), PICKER_REQ)
        } catch (t: Throwable) {
            pendingPicker = null
            result.success(emptyList<String>())
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICKER_REQ) return
        val callback = pendingPicker
        pendingPicker = null

        if (resultCode != Activity.RESULT_OK || data == null) {
            callback?.success(emptyList<String>())
            return
        }

        val chosen = ArrayList<String>()
        try {
            val clip = data.clipData
            if (clip != null) {
                for (i in 0 until clip.itemCount) {
                    materialise(clip.getItemAt(i).uri)?.let(chosen::add)
                }
            } else {
                data.data?.let { materialise(it)?.let(chosen::add) }
            }
        } catch (_: Throwable) {}
        callback?.success(chosen)
    }

    /**
     * Copies a content:// URI into the app cache so the WebView plugin
     * can read a stable file path across activity restarts.
     */
    private fun materialise(uri: Uri?): String? {
        if (uri == null) return null
        return try {
            val displayName = queryName(uri) ?: "tf_upload_${System.currentTimeMillis()}"
            val out = File(cacheDir, "tf_share/$displayName").apply {
                parentFile?.mkdirs()
                if (exists()) delete()
            }
            contentResolver.openInputStream(uri)?.use { input: InputStream ->
                FileOutputStream(out).use { sink -> input.copyTo(sink) }
            } ?: return null
            out.absolutePath
        } catch (_: Throwable) {
            null
        }
    }

    private fun queryName(uri: Uri): String? {
        return try {
            val projection = arrayOf(OpenableColumns.DISPLAY_NAME, MediaStore.MediaColumns.DISPLAY_NAME)
            contentResolver.query(uri, projection, null, null, null)?.use { c: Cursor ->
                if (c.moveToFirst()) {
                    val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        .let { if (it >= 0) it else c.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME) }
                    if (idx >= 0) return@use c.getString(idx)
                }
                null
            }
        } catch (_: Throwable) {
            null
        }
    }
}
