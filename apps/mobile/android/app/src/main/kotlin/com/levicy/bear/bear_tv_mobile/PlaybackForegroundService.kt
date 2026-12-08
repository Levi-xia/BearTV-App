package com.levicy.bear.bear_tv_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.content.ContextCompat

class PlaybackForegroundService : Service() {
    private var mediaSession: MediaSession? = null
    private var title = "熊熊TV"
    private var subtitle = ""
    private var isPlaying = true
    private var positionMs = 0L
    private var durationMs = 0L
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        createChannel()
        mediaSession = MediaSession(this, "BearTVPlayback").also { session ->
            session.setCallback(object : MediaSession.Callback() {
                override fun onPlay() = notifyToggle()
                override fun onPause() = notifyToggle()
                override fun onSkipToNext() {
                    onNext?.invoke()
                    refreshPlaybackState()
                }
                override fun onSkipToPrevious() {
                    onPrevious?.invoke()
                    refreshPlaybackState()
                }
            })
            session.isActive = true
        }
        wakeLock = (getSystemService(POWER_SERVICE) as? PowerManager)
            ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "BearTV:Playback")
            ?.apply { setReferenceCounted(false) }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_TOGGLE -> {
                notifyToggle()
                return START_NOT_STICKY
            }
            ACTION_NEXT -> {
                onNext?.invoke()
                return START_NOT_STICKY
            }
            ACTION_PREVIOUS -> {
                onPrevious?.invoke()
                return START_NOT_STICKY
            }
        }
        title = intent?.getStringExtra(EXTRA_TITLE) ?: title
        subtitle = intent?.getStringExtra(EXTRA_SUBTITLE) ?: subtitle
        isPlaying = intent?.getBooleanExtra(EXTRA_PLAYING, isPlaying) ?: isPlaying
        positionMs = intent?.getLongExtra(EXTRA_POSITION, positionMs) ?: positionMs
        durationMs = intent?.getLongExtra(EXTRA_DURATION, durationMs) ?: durationMs
        val notification = buildNotification()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Exception) {
            stopSelf()
            return START_NOT_STICKY
        }
        updateWakeLock()
        refreshPlaybackState()
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        mediaSession?.isActive = false
        mediaSession?.release()
        mediaSession = null
        if (wakeLock?.isHeld == true) wakeLock?.release()
        wakeLock = null
        instance = null
        super.onDestroy()
    }

    fun update(
        title: String,
        subtitle: String,
        isPlaying: Boolean,
        positionMs: Long,
        durationMs: Long,
    ) {
        this.title = title
        this.subtitle = subtitle
        this.isPlaying = isPlaying
        this.positionMs = positionMs
        this.durationMs = durationMs
        updateWakeLock()
        val manager = getSystemService(NOTIFICATION_SERVICE) as? NotificationManager
        manager?.notify(NOTIFICATION_ID, buildNotification())
        refreshPlaybackState()
    }

    private fun notifyToggle() {
        onTogglePlayback?.invoke()
    }

    private fun refreshPlaybackState() {
        val session = mediaSession ?: return
        session.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, subtitle)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs)
                .build(),
        )
        session.setPlaybackState(
            PlaybackState.Builder()
                .setActions(
                    PlaybackState.ACTION_PLAY or
                        PlaybackState.ACTION_PAUSE or
                        PlaybackState.ACTION_PLAY_PAUSE or
                        PlaybackState.ACTION_SKIP_TO_NEXT or
                        PlaybackState.ACTION_SKIP_TO_PREVIOUS or
                        PlaybackState.ACTION_SEEK_TO,
                )
                .setState(
                    if (isPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                    positionMs,
                    if (isPlaying) 1f else 0f,
                )
                .build(),
        )
    }

    private fun updateWakeLock() {
        val lock = wakeLock ?: return
        if (isPlaying) {
            if (!lock.isHeld) lock.acquire()
        } else if (lock.isHeld) {
            lock.release()
        }
    }

    private fun buildNotification(): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            11,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title)
            .setContentText(subtitle)
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .addAction(
                Notification.Action.Builder(
                    Icon.createWithResource(
                        this,
                        if (isPlaying) {
                            android.R.drawable.ic_media_pause
                        } else {
                            android.R.drawable.ic_media_play
                        },
                    ),
                    if (isPlaying) "暂停" else "播放",
                    actionIntent(ACTION_TOGGLE, 12),
                ).build(),
            )
            .addAction(
                Notification.Action.Builder(
                    Icon.createWithResource(this, android.R.drawable.ic_media_next),
                    "下一集",
                    actionIntent(ACTION_NEXT, 13),
                ).build(),
            )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            builder.setStyle(
                Notification.MediaStyle()
                    .setMediaSession(mediaSession?.sessionToken)
                    .setShowActionsInCompactView(0, 1),
            )
        }
        return builder.build()
    }

    private fun actionIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, PlaybackForegroundService::class.java).setAction(action)
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "视频播放", NotificationManager.IMPORTANCE_LOW).apply {
                setShowBadge(false)
                description = "后台播放与系统画中画控制"
            },
        )
    }

    companion object {
        private const val CHANNEL_ID = "bear_tv_mobile_playback"
        private const val NOTIFICATION_ID = 7422
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_SUBTITLE = "subtitle"
        private const val EXTRA_PLAYING = "playing"
        private const val EXTRA_POSITION = "position"
        private const val EXTRA_DURATION = "duration"
        private const val ACTION_TOGGLE = "com.levicy.bear.bear_tv_mobile.PLAYBACK_TOGGLE"
        private const val ACTION_NEXT = "com.levicy.bear.bear_tv_mobile.PLAYBACK_NEXT"
        private const val ACTION_PREVIOUS = "com.levicy.bear.bear_tv_mobile.PLAYBACK_PREVIOUS"

        @Volatile private var instance: PlaybackForegroundService? = null

        var onTogglePlayback: (() -> Unit)? = null
        var onNext: (() -> Unit)? = null
        var onPrevious: (() -> Unit)? = null

        fun update(
            context: Context,
            title: String,
            subtitle: String,
            isPlaying: Boolean,
            positionMs: Long,
            durationMs: Long,
        ) {
            val current = instance
            if (current != null) {
                current.update(title, subtitle, isPlaying, positionMs, durationMs)
                return
            }
            val intent = Intent(context, PlaybackForegroundService::class.java).apply {
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_SUBTITLE, subtitle)
                putExtra(EXTRA_PLAYING, isPlaying)
                putExtra(EXTRA_POSITION, positionMs)
                putExtra(EXTRA_DURATION, durationMs)
            }
            runCatching { ContextCompat.startForegroundService(context, intent) }
        }

        fun stop(context: Context) {
            runCatching {
                context.stopService(Intent(context, PlaybackForegroundService::class.java))
            }
        }

        fun pipActionIntent(context: Context, action: String, requestCode: Int): PendingIntent {
            val intent = Intent(context, PlaybackForegroundService::class.java).setAction(action)
            return PendingIntent.getService(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        const val PIP_ACTION_TOGGLE = ACTION_TOGGLE
        const val PIP_ACTION_NEXT = ACTION_NEXT
    }
}
