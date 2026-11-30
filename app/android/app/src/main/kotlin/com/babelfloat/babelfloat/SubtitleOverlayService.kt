package com.babelfloat.babelfloat

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import androidx.core.content.ContextCompat
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

/**
 * Native Android ForegroundService combining:
 * 1. OPPO-style global floating subtitle overlay (`TYPE_APPLICATION_OVERLAY`)
 * 2. Real-time `AudioPlaybackCapture` (Android 10+ system audio loopback via MediaProjection)
 * 3. Real-time `AudioRecord` microphone capture
 * Both streams push 16 kHz mono f32 PCM straight into Rust `libbabel_bridge.so` via JNI.
 */
class SubtitleOverlayService : Service() {

    companion object {
        const val ACTION_START_OVERLAY = "com.babelfloat.ACTION_START_OVERLAY"
        const val ACTION_HIDE_OVERLAY = "com.babelfloat.ACTION_HIDE_OVERLAY"
        const val ACTION_START_CAPTURE = "com.babelfloat.ACTION_START_CAPTURE"
        const val ACTION_STOP_CAPTURE = "com.babelfloat.ACTION_STOP_CAPTURE"

        const val EXTRA_CAPTURE_MODE = "capture_mode"
        const val EXTRA_RESULT_CODE = "result_code"
        const val EXTRA_RESULT_DATA = "result_data"
        const val EXTRA_SHOW_OVERLAY = "show_overlay"

        @Volatile
        private var instance: SubtitleOverlayService? = null

        fun updateCaption(
            sourceText: String,
            translatedText: String,
            fontSizeSp: Float,
            opacity: Float,
        ) {
            instance?.applyCaptionUpdate(sourceText, translatedText, fontSizeSp, opacity)
        }
    }

    private lateinit var windowManager: WindowManager
    private var rootView: LinearLayout? = null
    private var rootBackground: GradientDrawable? = null
    private var sourceTextView: TextView? = null
    private var translatedTextView: TextView? = null

    private var mediaProjection: MediaProjection? = null
    private val capturing = AtomicBoolean(false)
    private var sysThread: Thread? = null
    private var micThread: Thread? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: ACTION_START_OVERLAY
        val hasProjection = intent?.hasExtra(EXTRA_RESULT_DATA) == true
        startForegroundWithType(includeMediaProjection = hasProjection)

        when (action) {
            ACTION_START_OVERLAY -> {
                if (Settings.canDrawOverlays(this)) {
                    attachOverlayViewIfNeeded()
                }
            }
            ACTION_HIDE_OVERLAY -> {
                detachOverlayView()
                if (!capturing.get()) {
                    stopSelf()
                }
            }
            ACTION_START_CAPTURE -> {
                val showOverlay = intent?.getBooleanExtra(EXTRA_SHOW_OVERLAY, true) ?: true
                if (showOverlay && Settings.canDrawOverlays(this)) {
                    attachOverlayViewIfNeeded()
                }
                val mode = intent?.getStringExtra(EXTRA_CAPTURE_MODE) ?: "system_and_microphone"
                val resultCode = intent?.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED)
                    ?: Activity.RESULT_CANCELED
                @Suppress("DEPRECATION")
                val resultData: Intent? = intent?.getParcelableExtra(EXTRA_RESULT_DATA)
                startAudioCapture(mode, resultCode, resultData)
            }
            ACTION_STOP_CAPTURE -> {
                stopAudioCapture()
                detachOverlayView()
                stopSelf()
            }
        }
        return START_NOT_STICKY
    }

    private fun startForegroundWithType(includeMediaProjection: Boolean) {
        val channelId = "babelfloat_live_caption"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "BabelFloat 实时字幕",
                NotificationManager.IMPORTANCE_LOW,
            )
            val nm = getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(channel)
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setContentTitle("BabelFloat 实时字幕运行中")
            .setContentText("正在实时采集与翻译音频，返回应用可调整设置")
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            var serviceType = 0
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                serviceType = ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            }
            val hasMicPerm = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.RECORD_AUDIO,
            ) == PackageManager.PERMISSION_GRANTED
            if (hasMicPerm) {
                serviceType = serviceType or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            }
            if (includeMediaProjection) {
                serviceType = serviceType or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            }
            if (serviceType != 0) {
                startForeground(1001, notification, serviceType)
            } else {
                startForeground(1001, notification)
            }
        } else {
            startForeground(1001, notification)
        }
    }

    @SuppressLint("MissingPermission")
    private fun startAudioCapture(mode: String, resultCode: Int, resultData: Intent?) {
        stopAudioCapture()
        if (!NativeAudioBridge.ensureLoaded()) return

        capturing.set(true)
        val wantSystem = mode == "system_only" || mode == "system_and_microphone"
        val wantMic = mode == "microphone_only" || mode == "system_and_microphone"

        if (wantSystem && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            resultCode == Activity.RESULT_OK && resultData != null
        ) {
            val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            val proj = mpm.getMediaProjection(resultCode, resultData)
            mediaProjection = proj
            if (proj != null) {
                sysThread = thread(name = "babel-android-sys-audio", isDaemon = true) {
                    runSystemPlaybackCaptureLoop(proj)
                }
            }
        }

        if (wantMic) {
            micThread = thread(name = "babel-android-mic-audio", isDaemon = true) {
                runMicrophoneCaptureLoop()
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun runSystemPlaybackCaptureLoop(proj: MediaProjection) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        val config = AudioPlaybackCaptureConfiguration.Builder(proj)
            .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
            .addMatchingUsage(AudioAttributes.USAGE_GAME)
            .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
            .build()
        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(16_000)
            .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
            .build()
        val minBuf = AudioRecord.getMinBufferSize(
            16_000,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        ).coerceAtLeast(3200)

        val recorder = try {
            AudioRecord.Builder()
                .setAudioFormat(format)
                .setBufferSizeInBytes(minBuf * 2)
                .setAudioPlaybackCaptureConfig(config)
                .build()
        } catch (_: Throwable) {
            return
        }

        pumpRecorderToRust(recorder, sourceKind = 0)
    }

    @SuppressLint("MissingPermission")
    private fun runMicrophoneCaptureLoop() {
        val minBuf = AudioRecord.getMinBufferSize(
            16_000,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        ).coerceAtLeast(3200)

        val recorder = try {
            AudioRecord(
                MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                16_000,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                minBuf * 2,
            )
        } catch (_: Throwable) {
            return
        }

        pumpRecorderToRust(recorder, sourceKind = 1)
    }

    private fun pumpRecorderToRust(recorder: AudioRecord, sourceKind: Int) {
        if (recorder.state != AudioRecord.STATE_INITIALIZED) {
            recorder.release()
            return
        }
        val shortBuf = ShortArray(640) // 40 ms @ 16 kHz
        val floatBuf = FloatArray(640)
        try {
            recorder.startRecording()
            while (capturing.get()) {
                val n = recorder.read(shortBuf, 0, shortBuf.size)
                if (n > 0) {
                    for (i in 0 until n) {
                        floatBuf[i] = shortBuf[i] / 32768.0f
                    }
                    NativeAudioBridge.nativePushAudio(sourceKind, floatBuf, n)
                } else if (n < 0) {
                    break
                }
            }
        } catch (_: Throwable) {
        } finally {
            try {
                recorder.stop()
            } catch (_: Throwable) {
            }
            recorder.release()
        }
    }

    private fun stopAudioCapture() {
        capturing.set(false)
        sysThread?.join(500)
        micThread?.join(500)
        sysThread = null
        micThread = null
        mediaProjection?.stop()
        mediaProjection = null
    }

    private fun dp(value: Float): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        value,
        resources.displayMetrics,
    ).toInt()

    @SuppressLint("ClickableViewAccessibility")
    private fun attachOverlayViewIfNeeded() {
        if (rootView != null) return

        val marginH = dp(14f)
        val params = WindowManager.LayoutParams(
            resources.displayMetrics.widthPixels - marginH * 2,
            WindowManager.LayoutParams.WRAP_CONTENT,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            } else {
                @Suppress("DEPRECATION")
                WindowManager.LayoutParams.TYPE_PHONE
            },
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            y = dp(72f)
        }

        val bg = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(18f).toFloat()
            setColor(Color.argb(220, 20, 22, 26))
            setStroke(dp(1f), Color.argb(42, 255, 255, 255))
        }
        rootBackground = bg

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16f), dp(12f), dp(16f), dp(12f))
            background = bg
        }

        val srcTv = TextView(this).apply {
            setTextColor(0xB8FFFFFF.toInt())
            textSize = 13f
            maxLines = 3
            ellipsize = android.text.TextUtils.TruncateAt.START
            text = "BabelFloat 实时字幕监听中（拖动可调整位置）..."
        }
        val trTv = TextView(this).apply {
            setTextColor(0xFFFFFFFF.toInt())
            textSize = 15.5f
            maxLines = 3
            ellipsize = android.text.TextUtils.TruncateAt.START
            setPadding(0, dp(4f), 0, 0)
            visibility = View.GONE
        }

        container.addView(srcTv)
        container.addView(trTv)

        var startY = 0
        var touchY = 0f
        val maxY = (resources.displayMetrics.heightPixels - dp(160f)).coerceAtLeast(dp(80f))
        val minY = dp(24f)
        container.setOnTouchListener { _, event ->
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    startY = params.y
                    touchY = event.rawY
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    params.y = (startY - (event.rawY - touchY).toInt()).coerceIn(minY, maxY)
                    windowManager.updateViewLayout(container, params)
                    true
                }
                else -> false
            }
        }

        windowManager.addView(container, params)
        rootView = container
        sourceTextView = srcTv
        translatedTextView = trTv
    }

    private fun detachOverlayView() {
        rootView?.let {
            try {
                windowManager.removeView(it)
            } catch (_: Throwable) {
            }
        }
        rootView = null
        sourceTextView = null
        translatedTextView = null
    }

    private fun applyCaptionUpdate(
        sourceText: String,
        translatedText: String,
        fontSizeSp: Float,
        opacity: Float,
    ) {
        rootView?.post {
            val alpha = (opacity.coerceIn(0.35f, 0.96f) * 255).toInt()
            rootBackground?.setColor(Color.argb(alpha, 20, 22, 26))

            sourceTextView?.apply {
                textSize = (fontSizeSp - 2f).coerceIn(11f, 20f)
                text = sourceText
                visibility = if (sourceText.isBlank()) View.GONE else View.VISIBLE
            }
            translatedTextView?.apply {
                textSize = fontSizeSp.coerceIn(12f, 24f)
                text = translatedText
                visibility = if (translatedText.isBlank()) View.GONE else View.VISIBLE
            }
        }
    }

    override fun onDestroy() {
        stopAudioCapture()
        detachOverlayView()
        if (instance === this) {
            instance = null
        }
        super.onDestroy()
    }
}
