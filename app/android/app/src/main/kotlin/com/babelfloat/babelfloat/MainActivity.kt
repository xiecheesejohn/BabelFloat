package com.babelfloat.babelfloat

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.babelfloat/native"
        private const val REQ_RECORD_AUDIO = 4101
        private const val REQ_MEDIA_PROJECTION = 4102
    }

    private var pendingCaptureMode: String = "system_and_microphone"
    private var pendingShowOverlay: Boolean = true
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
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
        if (requestCode == REQ_RECORD_AUDIO) {
            continueAfterMicPermission()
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
