package com.babelfloat.babelfloat

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.babelfloat/native"
        private const val REQ_RECORD_AUDIO = 4101
        private const val REQ_MEDIA_PROJECTION = 4102
        private const val REQ_STARTUP_PERMS = 4103
        private const val REQ_SINGLE_PERM = 4104
    }

    private var pendingCaptureMode: String = "system_and_microphone"
    private var pendingShowOverlay: Boolean = true
    private var pendingResult: MethodChannel.Result? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        @Suppress("DEPRECATION")
        window.statusBarColor = Color.TRANSPARENT
        @Suppress("DEPRECATION")
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                } else {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
            }
        }
        val controller = WindowInsetsControllerCompat(window, window.decorView)
        controller.isAppearanceLightStatusBars = false
        controller.isAppearanceLightNavigationBars = false
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSafeWindowInsets" -> {
                        result.success(buildSafeWindowInsetsMap())
                    }

                    "getAppVersionInfo" -> {
                        result.success(buildAppVersionInfoMap())
                    }

                    "installAndroidApk" -> {
                        val apkPath = call.argument<String>("apkPath") ?: ""
                        result.success(installAndroidApk(apkPath))
                    }

                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        result.success(openExternalUrl(url))
                    }

                    "checkAndroidPermissions" -> {
                        result.success(buildPermissionsMap())
                    }

                    "requestStartupPermissions" -> {
                        val missing = ArrayList<String>()
                        if (ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.RECORD_AUDIO,
                            ) != PackageManager.PERMISSION_GRANTED
                        ) {
                            missing.add(Manifest.permission.RECORD_AUDIO)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                            ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.POST_NOTIFICATIONS,
                            ) != PackageManager.PERMISSION_GRANTED
                        ) {
                            missing.add(Manifest.permission.POST_NOTIFICATIONS)
                        }
                        if (missing.isEmpty()) {
                            result.success(buildPermissionsMap())
                        } else {
                            pendingPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                missing.toTypedArray(),
                                REQ_STARTUP_PERMS,
                            )
                        }
                    }

                    "requestMicrophonePermission" -> {
                        if (ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.RECORD_AUDIO,
                            ) == PackageManager.PERMISSION_GRANTED
                        ) {
                            result.success(buildPermissionsMap())
                        } else {
                            pendingPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                REQ_SINGLE_PERM,
                            )
                        }
                    }

                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                            ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.POST_NOTIFICATIONS,
                            ) != PackageManager.PERMISSION_GRANTED
                        ) {
                            pendingPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                REQ_SINGLE_PERM,
                            )
                        } else {
                            result.success(buildPermissionsMap())
                        }
                    }

                    "openNotificationSettings" -> {
                        openAppNotificationSettings()
                        result.success(true)
                    }

                    "requestOverlayPermission" -> {
                        if (!Settings.canDrawOverlays(this)) {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName"),
                            )
                            startActivity(intent)
                        }
                        result.success(Settings.canDrawOverlays(this))
                    }

                    "requestIgnoreBatteryOptimizations" -> {
                        requestBatteryOptimizationIgnore()
                        result.success(true)
                    }

                    "openAppSettings" -> {
                        openApplicationDetailsSettings()
                        result.success(true)
                    }

                    "startAndroidModelDownload" -> {
                        val tasksJson = call.argument<String>("tasksJson") ?: "[]"
                        val isEnglish = call.argument<Boolean>("isEnglish") ?: false
                        val svc = Intent(this, ModelDownloadService::class.java).apply {
                            action = ModelDownloadService.ACTION_START_DOWNLOAD
                            putExtra(ModelDownloadService.EXTRA_TASKS_JSON, tasksJson)
                            putExtra(ModelDownloadService.EXTRA_IS_ENGLISH, isEnglish)
                        }
                        ContextCompat.startForegroundService(this, svc)
                        result.success(true)
                    }

                    "cancelAndroidModelDownload" -> {
                        if (ModelDownloadService.running) {
                            val svc = Intent(this, ModelDownloadService::class.java).apply {
                                action = ModelDownloadService.ACTION_CANCEL_DOWNLOAD
                            }
                            startService(svc)
                        }
                        result.success(true)
                    }

                    "getAndroidDownloadStatus" -> {
                        result.success(ModelDownloadService.getStatusMap())
                    }

                    "showFloatingOverlay" -> {
                        if (!Settings.canDrawOverlays(this)) {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName"),
                            )
                            startActivity(intent)
                            result.error("OVERLAY_PERMISSION", "请在系统设置中允许 BabelFloat 显示在其他应用上层", null)
                        } else {
                            val svc = Intent(this, SubtitleOverlayService::class.java).apply {
                                action = SubtitleOverlayService.ACTION_START_OVERLAY
                            }
                            ContextCompat.startForegroundService(this, svc)
                            result.success(true)
                        }
                    }

                    "hideFloatingOverlay" -> {
                        val svc = Intent(this, SubtitleOverlayService::class.java).apply {
                            action = SubtitleOverlayService.ACTION_HIDE_OVERLAY
                        }
                        startService(svc)
                        result.success(true)
                    }

                    "updateOverlayCaption" -> {
                        val src = call.argument<String>("sourceText") ?: ""
                        val tr = call.argument<String>("translatedText") ?: ""
                        val fontSize = (call.argument<Double>("fontSize") ?: 15.0).toFloat()
                        val opacity = (call.argument<Double>("opacity") ?: 0.86).toFloat()
                        SubtitleOverlayService.updateCaption(src, tr, fontSize, opacity)
                        result.success(true)
                    }

                    "startSystemAudioCapture" -> {
                        pendingCaptureMode =
                            call.argument<String>("captureMode") ?: "system_and_microphone"
                        pendingShowOverlay = call.argument<Boolean>("showOverlay") ?: true
                        pendingResult = result
                        beginAndroidAudioPermissionFlow()
                    }

                    "stopSystemAudioCapture" -> {
                        val svc = Intent(this, SubtitleOverlayService::class.java).apply {
                            action = SubtitleOverlayService.ACTION_STOP_CAPTURE
                        }
                        startService(svc)
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun buildAppVersionInfoMap(): Map<String, Any> {
        var versionName = "0.2.0"
        var versionCode = 1L
        try {
            val pi = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, 0)
            }
            versionName = pi.versionName ?: versionName
            versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pi.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pi.versionCode.toLong()
            }
        } catch (_: Throwable) {
        }
        val primaryAbi = Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a"
        val canInstall = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else {
            true
        }
        return mapOf(
            "versionName" to versionName,
            "versionCode" to versionCode,
            "abi" to primaryAbi,
            "canInstallPackages" to canInstall,
        )
    }

    private fun installAndroidApk(apkPath: String): Map<String, Any> {
        val file = File(apkPath)
        if (!file.exists() || !file.isFile) {
            return mapOf("status" to "error", "message" to "APK 文件不存在：$apkPath")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            try {
                val permIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName"),
                )
                startActivity(permIntent)
            } catch (_: Throwable) {
                openApplicationDetailsSettings()
            }
            return mapOf("status" to "needs_permission")
        }
        return try {
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            mapOf("status" to "launched")
        } catch (e: Throwable) {
            mapOf("status" to "error", "message" to (e.message ?: e.toString()))
        }
    }

    private fun openExternalUrl(url: String): Boolean {
        if (url.isBlank()) return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun buildSafeWindowInsetsMap(): Map<String, Double> {
        val density = resources.displayMetrics.density.coerceAtLeast(1f).toDouble()
        val rootInsets = ViewCompat.getRootWindowInsets(window.decorView)
        var topPx = 0
        var bottomPx = 0
        var leftPx = 0
        var rightPx = 0
        if (rootInsets != null) {
            val mask = WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout()
            val insets = rootInsets.getInsetsIgnoringVisibility(mask)
            topPx = insets.top
            bottomPx = insets.bottom
            leftPx = insets.left
            rightPx = insets.right
        }
        if (topPx <= 0) {
            val resId = resources.getIdentifier("status_bar_height", "dimen", "android")
            if (resId > 0) {
                topPx = resources.getDimensionPixelSize(resId)
            }
        }
        return mapOf(
            "top" to (topPx / density),
            "bottom" to (bottomPx / density),
            "left" to (leftPx / density),
            "right" to (rightPx / density),
        )
    }

    private fun buildPermissionsMap(): Map<String, Any> {
        val mic = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED
        val notifications = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
        val overlay = Settings.canDrawOverlays(this)
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        val batteryIgnored = pm.isIgnoringBatteryOptimizations(packageName)

        return mapOf(
            "microphone" to mic,
            "notifications" to notifications,
            "overlay" to overlay,
            "batteryOptimizationIgnored" to batteryIgnored,
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    private fun openAppNotificationSettings() {
        try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                }
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.parse("package:$packageName")
                }
            }
            startActivity(intent)
        } catch (_: Throwable) {
            openApplicationDetailsSettings()
        }
    }

    @SuppressLint("BatteryLife")
    private fun requestBatteryOptimizationIgnore() {
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        if (pm.isIgnoringBatteryOptimizations(packageName)) return
        try {
            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:$packageName")
            }
            startActivity(intent)
        } catch (_: Throwable) {
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            } catch (_: Throwable) {
                openApplicationDetailsSettings()
            }
        }
    }

    private fun openApplicationDetailsSettings() {
        try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
            }
            startActivity(intent)
        } catch (_: Throwable) {
        }
    }

    private fun beginAndroidAudioPermissionFlow() {
        val needsMic = pendingCaptureMode == "microphone_only" ||
            pendingCaptureMode == "system_and_microphone"
        if (needsMic && ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.RECORD_AUDIO,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.RECORD_AUDIO),
                REQ_RECORD_AUDIO,
            )
            return
        }
        continueAfterMicPermission()
    }

    private fun continueAfterMicPermission() {
        val needsSystem = pendingCaptureMode == "system_only" ||
            pendingCaptureMode == "system_and_microphone"
        if (needsSystem && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            @Suppress("DEPRECATION")
            startActivityForResult(mpm.createScreenCaptureIntent(), REQ_MEDIA_PROJECTION)
        } else {
            launchCaptureService(Activity.RESULT_CANCELED, null)
            pendingResult?.success(true)
            pendingResult = null
        }
    }

    private fun launchCaptureService(resultCode: Int, data: Intent?) {
        val svc = Intent(this, SubtitleOverlayService::class.java).apply {
            action = SubtitleOverlayService.ACTION_START_CAPTURE
            putExtra(SubtitleOverlayService.EXTRA_CAPTURE_MODE, pendingCaptureMode)
            putExtra(SubtitleOverlayService.EXTRA_SHOW_OVERLAY, pendingShowOverlay)
            putExtra(SubtitleOverlayService.EXTRA_RESULT_CODE, resultCode)
            if (data != null) {
                putExtra(SubtitleOverlayService.EXTRA_RESULT_DATA, data)
            }
        }
        ContextCompat.startForegroundService(this, svc)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        when (requestCode) {
            REQ_RECORD_AUDIO -> continueAfterMicPermission()
            REQ_STARTUP_PERMS, REQ_SINGLE_PERM -> {
                pendingPermissionResult?.success(buildPermissionsMap())
                pendingPermissionResult = null
            }
        }
    }

    @Deprecated("Required for MediaProjection result handling in FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_MEDIA_PROJECTION) {
            launchCaptureService(resultCode, data)
            if (resultCode == Activity.RESULT_OK) {
                pendingResult?.success(true)
            } else {
                pendingResult?.error("PROJECTION_DENIED", "未授予系统音频录制权限（可仅用麦克风或重试授权）", null)
            }
            pendingResult = null
        }
    }
}
