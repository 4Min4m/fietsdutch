package nl.fietsdutch.app

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private var bluetoothResult: MethodChannel.Result? = null

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == BLUETOOTH_REQUEST) {
            bluetoothResult?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            bluetoothResult = null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fietsdutch/battery")
            .setMethodCallHandler { call, result ->
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                when (call.method) {
                    "isIgnoringBatteryOptimizations" ->
                        result.success(pm.isIgnoringBatteryOptimizations(packageName))
                    "requestIgnoreBatteryOptimizations" -> {
                        @SuppressLint("BatteryLife")
                        val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                            .setData(Uri.parse("package:$packageName"))
                        startActivity(intent)
                        result.success(null)
                    }
                    "openBatterySettings" -> {
                        startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fietsdutch/mic")
            .setMethodCallHandler { call, result ->
                val intent = Intent(this, MicService::class.java)
                when (call.method) {
                    "start" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(null)
                    }
                    "stop" -> {
                        stopService(intent)
                        result.success(null)
                    }
                    // The speech recognizer uses a Bluetooth headset's mic
                    // only with this permission (Android 12+).
                    "requestBluetooth" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                            checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
                                PackageManager.PERMISSION_GRANTED
                        ) {
                            result.success(true)
                        } else {
                            bluetoothResult?.success(false)
                            bluetoothResult = result
                            requestPermissions(
                                arrayOf(Manifest.permission.BLUETOOTH_CONNECT), BLUETOOTH_REQUEST
                            )
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}

private const val BLUETOOTH_REQUEST = 4711
