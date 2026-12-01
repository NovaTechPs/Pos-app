package com.example.waslapos_app

import android.media.AudioManager
import android.media.ToneGenerator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private lateinit var bluetoothPrint: BluetoothPrintBridge
    private var tones: ToneGenerator? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bluetoothPrint = BluetoothPrintBridge(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "waslapos/bluetooth_print")
            .setMethodCallHandler(bluetoothPrint::handle)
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
