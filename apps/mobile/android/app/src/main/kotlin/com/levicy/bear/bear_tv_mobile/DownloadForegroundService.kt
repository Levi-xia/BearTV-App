package com.levicy.bear.bear_tv_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

class DownloadForegroundService : Service() {
    private val handler = Handler(Looper.getMainLooper())

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
        instance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = buildNotification(
            intent?.getStringExtra("title") ?: "熊熊TV · 后台下载",
            intent?.getStringExtra("text").orEmpty(),
            intent?.getIntExtra("progress", -1) ?: -1,
            intent?.getIntExtra("max", 0) ?: 0,
        )
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Exception) {
            stopSelf()
            return START_NOT_STICKY
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        instance = null
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopForegroundCompat()
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onTimeout(startId: Int) {
        stopForegroundCompat()
        stopSelf()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        stopForegroundCompat()
        stopSelf()
    }

    fun update(title: String, text: String, progress: Int, max: Int) {
        handler.post {
            if (instance !== this) return@post
            val manager = getSystemService(NOTIFICATION_SERVICE) as? NotificationManager
                ?: return@post
            manager.notify(NOTIFICATION_ID, buildNotification(title, text, progress, max))
        }
    }

    private fun buildNotification(
        title: String,
        text: String,
        progress: Int,
        max: Int,
    ): Notification {
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(
                PendingIntent.getActivity(
                    this,
                    0,
                    Intent(this, MainActivity::class.java),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
        if (max > 0 && progress >= 0) {
            builder.setProgress(max, progress.coerceAtMost(max), false)
        } else {
            builder.setProgress(0, 0, true)
        }
        return builder.build()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "后台下载", NotificationManager.IMPORTANCE_LOW),
        )
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    companion object {
        private const val CHANNEL_ID = "bear_tv_mobile_downloads"
        private const val NOTIFICATION_ID = 7421
        @Volatile private var instance: DownloadForegroundService? = null
        @Volatile private var requestedAt = 0L

        fun isRunning(): Boolean = instance != null

        fun start(
            context: Context,
            title: String,
            text: String,
            progress: Int,
            max: Int,
        ): Boolean = try {
            val intent = Intent(context, DownloadForegroundService::class.java).apply {
                putExtra("title", title)
                putExtra("text", text)
                putExtra("progress", progress)
                putExtra("max", max)
            }
            ContextCompat.startForegroundService(context, intent)
            requestedAt = SystemClock.elapsedRealtime()
            true
        } catch (_: Exception) {
            false
        }

        fun update(title: String, text: String, progress: Int, max: Int): Boolean {
            instance?.update(title, text, progress, max)
            if (instance != null) return true
            return requestedAt > 0 && SystemClock.elapsedRealtime() - requestedAt < 5000
        }

        fun stop(context: Context) {
            requestedAt = 0
            runCatching { context.stopService(Intent(context, DownloadForegroundService::class.java)) }
        }
    }
}
