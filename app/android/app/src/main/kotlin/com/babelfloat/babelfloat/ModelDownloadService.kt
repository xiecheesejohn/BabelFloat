package com.babelfloat.babelfloat

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import org.json.JSONArray
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

/**
 * Background ForegroundService for offline AI model downloads on Android:
 * - Resumable HTTP Range (`Range: bytes=...` / `206 Partial Content`) with `.part` files preserved on pause/cancel/error
 * - Screen-off survival via `dataSync` ForegroundService + `PowerManager.PARTIAL_WAKE_LOCK` + `WifiLock`
 * - Live Notification Bar progress, speed, and 1-tap Pause/Cancel action
 */
class ModelDownloadService : Service() {

    private data class DownloadTask(
        val label: String,
        val url: String,
        val destPath: String,
    )

    companion object {
        const val ACTION_START_DOWNLOAD = "com.babelfloat.ACTION_START_DOWNLOAD"
        const val ACTION_CANCEL_DOWNLOAD = "com.babelfloat.ACTION_CANCEL_DOWNLOAD"
        const val EXTRA_TASKS_JSON = "tasks_json"
        const val EXTRA_IS_ENGLISH = "is_english"

        private const val CHANNEL_ID = "babelfloat_model_download"
        private const val NOTIF_ID = 1002
        private const val RESULT_NOTIF_ID = 1003

        @Volatile
        var running: Boolean = false
            private set

        @Volatile
        var progress: Double = 0.0
            private set

        @Volatile
        var statusMessage: String = ""
            private set

        @Volatile
        var completed: Boolean = false
            private set

        @Volatile
        var cancelled: Boolean = false
            private set

        @Volatile
        var errorMessage: String? = null
            private set

        @Volatile
        var fileIndex: Int = 0
            private set

        @Volatile
        var fileCount: Int = 0
            private set

        @Volatile
        var downloadedBytes: Long = 0L
            private set

        @Volatile
        var totalBytes: Long = -1L
            private set

        fun getStatusMap(): Map<String, Any> {
            val map = HashMap<String, Any>()
            map["running"] = running
            map["progress"] = progress
            map["status"] = statusMessage
            map["completed"] = completed
            map["cancelled"] = cancelled
            map["fileIndex"] = fileIndex
            map["fileCount"] = fileCount
            map["downloadedBytes"] = downloadedBytes
            map["totalBytes"] = totalBytes
            errorMessage?.let { map["error"] = it }
            return map
        }
    }

    private val cancelRequested = AtomicBoolean(false)
    private var workerThread: Thread? = null
    private var isEnglish = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_CANCEL_DOWNLOAD -> {
                cancelRequested.set(true)
                if (!running) {
                    stopSelf()
                }
                return START_NOT_STICKY
            }

            ACTION_START_DOWNLOAD -> {
                if (running) {
                    return START_NOT_STICKY
                }
                val rawJson = intent.getStringExtra(EXTRA_TASKS_JSON) ?: "[]"
                isEnglish = intent.getBooleanExtra(EXTRA_IS_ENGLISH, false)
                val tasks = parseTasks(rawJson)
                if (tasks.isEmpty()) {
                    stopSelf()
                    return START_NOT_STICKY
                }

                ensureNotificationChannel()
                cancelRequested.set(false)
                running = true
                completed = false
                cancelled = false
                errorMessage = null
                progress = 0.0
                fileIndex = 0
                fileCount = tasks.size
                downloadedBytes = 0L
                totalBytes = -1L
                statusMessage = if (isEnglish) {
                    "Preparing resumable model download..."
                } else {
                    "准备断点续传下载离线模型..."
                }

                startForegroundCompat(
                    buildProgressNotification(
                        title = if (isEnglish) "BabelFloat Downloading Models" else "BabelFloat 正在下载离线模型",
                        text = statusMessage,
                        percent = 0,
                        indeterminate = true,
                    ),
                )

                workerThread = thread(name = "babel-android-model-dl", isDaemon = true) {
                    runDownloadQueue(tasks)
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun parseTasks(rawJson: String): List<DownloadTask> {
        val out = ArrayList<DownloadTask>()
        try {
            val arr = JSONArray(rawJson)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val label = obj.optString("label", "")
                val url = obj.optString("url", "")
                val destPath = obj.optString("destPath", "")
                if (url.isNotEmpty() && destPath.isNotEmpty()) {
                    out.add(DownloadTask(label = label, url = url, destPath = destPath))
                }
            }
        } catch (_: Throwable) {
        }
        return out
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            val existing = nm.getNotificationChannel(CHANNEL_ID)
            if (existing == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    if (isEnglish) "Model Downloads" else "离线模型下载进度",
                    NotificationManager.IMPORTANCE_LOW,
                )
                ch.setShowBadge(false)
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIF_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            startForeground(NOTIF_ID, notification)
        }
    }

    private fun openAppPendingIntent(): PendingIntent {
        val launch = packageManager.getLaunchIntentForPackage(packageName)
            ?: Intent(this, MainActivity::class.java)
        launch.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        return PendingIntent.getActivity(this, 101, launch, piFlags)
    }

    private fun cancelActionPendingIntent(): PendingIntent {
        val cancelIntent = Intent(this, ModelDownloadService::class.java).apply {
            action = ACTION_CANCEL_DOWNLOAD
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        return PendingIntent.getService(this, 102, cancelIntent, piFlags)
    }

    private fun buildProgressNotification(
        title: String,
        text: String,
        percent: Int,
        indeterminate: Boolean,
    ): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val cancelTitle = if (isEnglish) "Pause" else "暂停"
        @Suppress("DEPRECATION")
        val cancelAction = Notification.Action.Builder(
            android.R.drawable.ic_media_pause,
            cancelTitle,
            cancelActionPendingIntent(),
        ).build()

        return builder
            .setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openAppPendingIntent())
            .setProgress(100, percent.coerceIn(0, 100), indeterminate)
            .addAction(cancelAction)
            .build()
    }

    private fun postResultNotification(title: String, text: String, isSuccess: Boolean) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notif = builder
            .setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(
                if (isSuccess) android.R.drawable.stat_sys_download_done
                else android.R.drawable.stat_notify_error,
            )
            .setAutoCancel(true)
            .setContentIntent(openAppPendingIntent())
            .build()
        nm.notify(RESULT_NOTIF_ID, notif)
    }

    private fun runDownloadQueue(tasks: List<DownloadTask>) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        val wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "BabelFloat::ModelDownloadLock").apply {
            setReferenceCounted(false)
            acquire(2 * 60 * 60 * 1000L)
        }
        val wifiLock = try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                @Suppress("DEPRECATION")
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wm?.createWifiLock(mode, "BabelFloat::ModelWifiLock")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Throwable) {
            null
        }

        try {
            val count = tasks.size
            for (idx in tasks.indices) {
                if (cancelRequested.get()) {
                    cancelled = true
                    break
                }
                fileIndex = idx
                val task = tasks[idx]
                val destFile = File(task.destPath)
                if (destFile.exists() && destFile.length() > 0L) {
                    progress = ((idx + 1).toDouble() / count.toDouble()).coerceIn(0.0, 1.0)
                    statusMessage = if (isEnglish) {
                        "Already present, skipped: ${task.label}"
                    } else {
                        "已存在，跳过：${task.label}"
                    }
                    continue
                }

                destFile.parentFile?.mkdirs()
                val partFile = File("${destFile.path}.part")

                var attempt = 0
                var lastErr: Throwable? = null
                var fileDone = false
                while (attempt < 3 && !cancelRequested.get() && !fileDone) {
                    attempt += 1
                    try {
                        fileDone = downloadSingleWithResume(
                            idx = idx,
                            count = count,
                            task = task,
                            destFile = destFile,
                            partFile = partFile,
                            nm = nm,
                        )
                    } catch (e: Throwable) {
                        lastErr = e
                        if (!cancelRequested.get() && attempt < 3) {
                            statusMessage = if (isEnglish) {
                                "Retrying (${attempt}/3) ${task.label} from partial cache..."
                            } else {
                                "网络波动，正在从断点重试 (${attempt}/3)：${task.label}..."
                            }
                            nm.notify(
                                NOTIF_ID,
                                buildProgressNotification(
                                    title = if (isEnglish) "BabelFloat Retrying Download" else "BabelFloat 正在断点重连",
                                    text = statusMessage,
                                    percent = (progress * 100.0).toInt().coerceIn(0, 100),
                                    indeterminate = true,
                                ),
                            )
                            try {
                                Thread.sleep(2000L * attempt)
                            } catch (_: InterruptedException) {
                                break
                            }
                        }
                    }
                }

                if (cancelRequested.get()) {
                    cancelled = true
                    break
                }
                if (!fileDone) {
                    throw lastErr ?: IOException("Failed to download ${task.label}")
                }
            }

            if (cancelled || cancelRequested.get()) {
                cancelled = true
                completed = false
                val cachedMb = String.format(Locale.US, "%.1f", downloadedBytes / (1024.0 * 1024.0))
                statusMessage = if (isEnglish) {
                    "Download paused (${cachedMb} MB kept — click again to resume)"
                } else {
                    "已暂停下载（已保留 ${cachedMb} MB 进度，下次可断点续传）"
                }
                postResultNotification(
                    title = if (isEnglish) "Model download paused" else "模型下载已暂停",
                    text = statusMessage,
                    isSuccess = false,
                )
            } else {
                completed = true
                progress = 1.0
                statusMessage = if (isEnglish) {
                    "Models downloaded and ready for offline use!"
                } else {
                    "模型下载完成，可立即离线使用！"
                }
                postResultNotification(
                    title = if (isEnglish) "Offline models ready" else "离线模型下载完成",
                    text = statusMessage,
                    isSuccess = true,
                )
            }
        } catch (e: Throwable) {
            val msg = e.message ?: e.javaClass.simpleName
            errorMessage = msg
            completed = false
            statusMessage = if (isEnglish) {
                "Download failed: $msg (partial progress saved; toggle mirror or retry)"
            } else {
                "下载中断：$msg（已保留断点进度，切换镜像或网络恢复后点击继续）"
            }
            postResultNotification(
                title = if (isEnglish) "Model download interrupted" else "模型下载中断（进度已保存）",
                text = statusMessage,
                isSuccess = false,
            )
        } finally {
            try {
                if (wakeLock.isHeld) wakeLock.release()
            } catch (_: Throwable) {
            }
            try {
                if (wifiLock?.isHeld == true) wifiLock.release()
            } catch (_: Throwable) {
            }
            running = false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
            stopSelf()
        }
    }

    private fun openHttpWithRange(rawUrl: String, existingBytes: Long): HttpURLConnection {
        var current = rawUrl
        for (hop in 0 until 8) {
            val conn = (URL(current).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = 20_000
                readTimeout = 30_000
                requestMethod = "GET"
                setRequestProperty("User-Agent", "BabelFloat-Android")
                if (existingBytes > 0L) {
                    setRequestProperty("Range", "bytes=$existingBytes-")
                }
            }
            conn.connect()
            val code = conn.responseCode
            if (code in listOf(301, 302, 303, 307, 308)) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (loc.isNullOrBlank()) {
                    throw IOException("Redirect without Location (HTTP $code)")
                }
                current = URL(URL(current), loc).toString()
                continue
            }
            return conn
        }
        throw IOException("Too many redirects for $rawUrl")
    }

    private fun parseTotalFromContentRange(header: String?): Long {
        if (header.isNullOrBlank()) return -1L
        val slashIdx = header.lastIndexOf('/')
        if (slashIdx < 0 || slashIdx + 1 >= header.length) return -1L
        val tail = header.substring(slashIdx + 1).trim()
        if (tail == "*") return -1L
        return tail.toLongOrNull() ?: -1L
    }

    private fun downloadSingleWithResume(
        idx: Int,
        count: Int,
        task: DownloadTask,
        destFile: File,
        partFile: File,
        nm: NotificationManager,
    ): Boolean {
        var existingBytes = if (partFile.exists()) partFile.length().coerceAtLeast(0L) else 0L
        val conn = openHttpWithRange(task.url, existingBytes)
        try {
            val code = conn.responseCode
            val contentRange = conn.getHeaderField("Content-Range")
            var fileTotalBytes = -1L

            if (code == 416) {
                val rangeTotal = parseTotalFromContentRange(contentRange)
                if (rangeTotal > 0L && existingBytes >= rangeTotal) {
                    if (destFile.exists()) destFile.delete()
                    if (!partFile.renameTo(destFile)) {
                        partFile.copyTo(destFile, overwrite = true)
                        partFile.delete()
                    }
                    downloadedBytes = rangeTotal
                    totalBytes = rangeTotal
                    progress = ((idx + 1).toDouble() / count.toDouble()).coerceIn(0.0, 1.0)
                    return true
                }
                partFile.delete()
                throw IOException("HTTP 416 range mismatch")
            }

            if (code == 206) {
                val crTotal = parseTotalFromContentRange(contentRange)
                fileTotalBytes = if (crTotal > 0L) {
                    crTotal
                } else if (conn.contentLengthLong > 0L) {
                    existingBytes + conn.contentLengthLong
                } else {
                    -1L
                }
            } else if (code == 200) {
                existingBytes = 0L
                fileTotalBytes = conn.contentLengthLong
            } else {
                throw IOException("HTTP $code")
            }

            var received = existingBytes
            downloadedBytes = received
            totalBytes = fileTotalBytes

            val initialStatus = if (isEnglish) {
                "Downloading (${idx + 1}/$count): ${task.label}"
            } else {
                "正在下载 (${idx + 1}/$count)：${task.label}"
            }
            statusMessage = initialStatus

            RandomAccessFile(partFile, "rw").use { raf ->
                if (code == 200) {
                    raf.setLength(0L)
                }
                raf.seek(existingBytes)

                val buf = ByteArray(32 * 1024)
                var lastUiTick = System.currentTimeMillis()
                var lastNotifTick = lastUiTick
                var speedWindowBytes = 0L
                var speedWindowStart = lastUiTick

                conn.inputStream.use { input ->
                    while (true) {
                        if (cancelRequested.get()) {
                            raf.fd.sync()
                            return false
                        }
                        val read = input.read(buf)
                        if (read == -1) break
                        raf.write(buf, 0, read)
                        received += read.toLong()
                        speedWindowBytes += read.toLong()
                        downloadedBytes = received

                        val now = System.currentTimeMillis()
                        if (now - lastUiTick >= 150L) {
                            lastUiTick = now
                            val elapsedSec = ((now - speedWindowStart).coerceAtLeast(1L)) / 1000.0
                            val speedMbps = (speedWindowBytes / (1024.0 * 1024.0)) / elapsedSec
                            if (now - speedWindowStart >= 2000L) {
                                speedWindowStart = now
                                speedWindowBytes = 0L
                            }
                            val fileFrac = if (fileTotalBytes > 0L) {
                                (received.toDouble() / fileTotalBytes.toDouble()).coerceIn(0.0, 1.0)
                            } else {
                                0.5
                            }
                            progress = ((idx + fileFrac) / count.toDouble()).coerceIn(0.0, 1.0)
                            val dlMb = String.format(Locale.US, "%.1f", received / (1024.0 * 1024.0))
                            val totMb = if (fileTotalBytes > 0L) {
                                String.format(Locale.US, "/%.1f MB", fileTotalBytes / (1024.0 * 1024.0))
                            } else {
                                " MB"
                            }
                            val speedTxt = String.format(Locale.US, "%.1f MB/s", speedMbps)
                            statusMessage = if (isEnglish) {
                                "Downloading (${idx + 1}/$count) ${task.label} · $dlMb$totMb ($speedTxt)"
                            } else {
                                "下载中 (${idx + 1}/$count) ${task.label} · $dlMb$totMb ($speedTxt)"
                            }

                            if (now - lastNotifTick >= 500L) {
                                lastNotifTick = now
                                val pct = (progress * 100.0).toInt().coerceIn(0, 100)
                                nm.notify(
                                    NOTIF_ID,
                                    buildProgressNotification(
                                        title = if (isEnglish) {
                                            "Downloading Models (${idx + 1}/$count · $pct%)"
                                        } else {
                                            "正在下载离线模型 (${idx + 1}/$count · $pct%)"
                                        },
                                        text = "${task.label} · $dlMb$totMb · $speedTxt",
                                        percent = pct,
                                        indeterminate = fileTotalBytes <= 0L,
                                    ),
                                )
                            }
                        }
                    }
                }
                raf.fd.sync()
            }

            if (fileTotalBytes > 0L && received < fileTotalBytes) {
                throw IOException("Incomplete stream ($received/$fileTotalBytes bytes)")
            }

            if (destFile.exists()) destFile.delete()
            if (!partFile.renameTo(destFile)) {
                partFile.copyTo(destFile, overwrite = true)
                partFile.delete()
            }
            progress = ((idx + 1).toDouble() / count.toDouble()).coerceIn(0.0, 1.0)
            return true
        } finally {
            conn.disconnect()
        }
    }

    override fun onDestroy() {
        cancelRequested.set(true)
        try {
            workerThread?.join(500)
        } catch (_: InterruptedException) {
        }
        workerThread = null
        running = false
        super.onDestroy()
    }
}
