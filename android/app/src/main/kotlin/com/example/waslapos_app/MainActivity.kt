package com.example.waslapos_app

import android.content.Intent
import android.media.AudioManager
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private lateinit var bluetoothPrint: BluetoothPrintBridge
    private var tones: ToneGenerator? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bluetoothPrint = BluetoothPrintBridge(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "waslapos/bluetooth_print")
            .setMethodCallHandler(bluetoothPrint::handle)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "waslapos/update")
            .setMethodCallHandler(::handleUpdate)
        // Alarm for a line sold below cost; a missing sound device must never stop a sale.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "waslapos/sound")
            .setMethodCallHandler { call, result ->
                if (call.method != "alarm") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val generator = tones
                        ?: ToneGenerator(AudioManager.STREAM_NOTIFICATION, ToneGenerator.MAX_VOLUME)
                            .also { tones = it }
                    generator.startTone(ToneGenerator.TONE_CDMA_HIGH_PBX_SLS, 1200)
                } catch (_: RuntimeException) {
                }
                result.success(null)
            }
    }

    /** Hands a downloaded update to the system installer, which keeps the app's data. */
    private fun handleUpdate(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "canInstall" -> result.success(
                    Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()
                )
                "openInstallSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startActivity(
                            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                    }
                    result.success(null)
                }
                "install" -> {
                    val file = File(call.argument<String>("path") ?: "")
                    val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
                    startActivity(
                        Intent(Intent.ACTION_VIEW)
                            .setDataAndType(uri, "application/vnd.android.package-archive")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("update", error.message, null)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (::bluetoothPrint.isInitialized) bluetoothPrint.permissionResult(requestCode, grantResults)
    }

    override fun onDestroy() {
        if (::bluetoothPrint.isInitialized) bluetoothPrint.close()
        tones?.release()
        tones = null
        super.onDestroy()
    }
}
