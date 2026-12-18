package com.example.attendence_poc

import android.Manifest
import android.app.ActivityManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "teklyn_hr/attendance_camera")
            .setMethodCallHandler { call, result ->
                if (call.method == "faceCount") {
                    val path = call.arguments as? String
                    if (path == null) {
                        result.error("invalid_image", "Missing camera capture.", null)
                    } else {
                        countFaces(path, result)
                    }
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "teklyn_hr/device_setup")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "mapsConfigured" -> {
                        val appInfo = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
                            packageManager.getApplicationInfo(
                                packageName,
                                PackageManager.ApplicationInfoFlags.of(
                                    PackageManager.GET_META_DATA.toLong()
                                )
                            )
                        } else {
                            @Suppress("DEPRECATION")
                            packageManager.getApplicationInfo(
                                packageName,
                                PackageManager.GET_META_DATA
                            )
                        }
                        val apiKey = appInfo.metaData
                            ?.getString("com.google.android.geo.API_KEY")
                            ?.trim()
                            .orEmpty()
                        val validKey = apiKey.isNotEmpty() &&
                            !apiKey.startsWith("YOUR_", ignoreCase = true) &&
                            !apiKey.startsWith("REPLACE", ignoreCase = true) &&
                            !apiKey.contains("PLACEHOLDER", ignoreCase = true)
                        result.success(validKey)
                    }
                    "status" -> result.success(
                        mapOf(
                            "preciseLocation" to (
                                checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
                                    PackageManager.PERMISSION_GRANTED
                            ),
                            "backgroundInSettings" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R),
                            "notificationsInSettings" to (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU),
                            "batteryReady" to (
                                getSystemService(PowerManager::class.java)
                                    ?.isIgnoringBatteryOptimizations(packageName) == true &&
                                    (Build.VERSION.SDK_INT < Build.VERSION_CODES.P ||
                                        getSystemService(ActivityManager::class.java)?.isBackgroundRestricted == false)
                            )
                        )
                    )
                    "openBatterySettings" -> result.success(
                        open(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) ||
                            open(
                                Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.fromParts("package", packageName, null)
                                )
                            )
                    )
                    "openEmailApp" -> result.success(
                        open(Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_EMAIL))
                    )
                    else -> result.notImplemented()
                }
            }
    }

    private fun countFaces(path: String, result: MethodChannel.Result) {
        val detector = FaceDetection.getClient()
        try {
            val image = InputImage.fromFilePath(this, Uri.fromFile(java.io.File(path)))
            detector.process(image)
                .addOnSuccessListener { faces -> result.success(faces.size) }
                .addOnFailureListener { result.error("detection_failed", "Could not check the photo.", null) }
                .addOnCompleteListener { detector.close() }
        } catch (_: Exception) {
            detector.close()
            result.error("invalid_image", "Could not read the photo.", null)
        }
    }

    private fun open(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }
}
