package com.levicy.bear.bear_tv_mobile

import android.Manifest
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.util.Rational
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    private var storageChannel: MethodChannel? = null
    private var downloadsChannel: MethodChannel? = null
    private var secureSessionChannel: MethodChannel? = null
    private var updaterChannel: MethodChannel? = null
    private var playbackChannel: MethodChannel? = null
    private var networkChannel: MethodChannel? = null
    private var networkEvents: EventChannel? = null
    private var networkEventSink: EventChannel.EventSink? = null
    private var connectivityManager: ConnectivityManager? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var lastNetworkType: String? = null
    private var playbackActive = false
    private var playbackTitle = "熊熊TV"
    private var playbackSubtitle = ""
    private var playbackAspectRatio = 16.0 / 9.0
    private var playbackPlaying = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        downloadsChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bear_tv/downloads")
        downloadsChannel?.setMethodCallHandler { call, result ->
            val title = call.argument<String>("title") ?: "熊熊TV"
            val text = call.argument<String>("text") ?: ""
            val progress = call.argument<Int>("progress") ?: -1
            val max = call.argument<Int>("max") ?: 0
            when (call.method) {
                "start" -> result.success(
                    run {
                        requestNotificationPermission()
                        if (DownloadForegroundService.isRunning()) {
                            DownloadForegroundService.update(title, text, progress, max)
                        } else {
                            DownloadForegroundService.start(this, title, text, progress, max)
                        }
                    },
                )
                "update" -> result.success(
                    DownloadForegroundService.update(title, text, progress, max),
                )
                "stop" -> {
                    DownloadForegroundService.stop(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        storageChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bear_tv/storage")
        storageChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "freeBytes" -> {
                    val path = call.argument<String>("path")
                    result.success(if (path.isNullOrEmpty()) null else freeBytes(path))
                }
                else -> result.notImplemented()
            }
        }

        val secure = SecureSessionStore(this)
        secureSessionChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bear_tv/secure_session")
        secureSessionChannel?.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "read" -> result.success(secure.read())
                    "write" -> {
                        secure.write(call.argument<String>("token").orEmpty())
                        result.success(null)
                    }
                    "delete" -> {
                        secure.delete()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("secure_session", error.message, null)
            }
        }

        updaterChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATER_CHANNEL)
        updaterChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppInfo" -> result.success(appInfo())
                "getDownloadDir" -> result.success(downloadDir().absolutePath)
                "openReleasePage" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrEmpty()) {
                        result.error("bad_url", "missing release url", null)
                    } else {
                        try {
                            openReleasePage(url)
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("open_failed", error.message, null)
                        }
                    }
                }
                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrEmpty()) {
                        result.error("bad_path", "missing apk path", null)
                    } else {
                        try {
                            verifyInPlaceUpdate(File(path))
                            installApk(File(path))
                            result.success(null)
                        } catch (error: InstallBlocked) {
                            result.error("install_blocked", error.message, null)
                        } catch (error: Exception) {
                            result.error("install_failed", error.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        playbackChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bear_tv/playback")
        PlaybackForegroundService.onTogglePlayback = {
            runOnUiThread {
                playbackChannel?.invokeMethod("onTogglePlayback", null)
            }
        }
        PlaybackForegroundService.onNext = {
            runOnUiThread {
                playbackChannel?.invokeMethod("onNextEpisode", null)
            }
        }
        PlaybackForegroundService.onPrevious = {
            runOnUiThread {
                playbackChannel?.invokeMethod("onPreviousEpisode", null)
            }
        }
        playbackChannel?.setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
            when (call.method) {
                "prepare" -> {
                    playbackActive = true
                    playbackTitle = args["title"] as? String ?: "熊熊TV"
                    playbackSubtitle = args["subtitle"] as? String ?: ""
                    playbackAspectRatio =
                        (args["aspectRatio"] as? Number)?.toDouble()
                            ?.coerceIn(0.42, 2.39) ?: (16.0 / 9.0)
                    updatePictureInPictureParams()
                    result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                }
                "updateSession" -> {
                    playbackActive = true
                    playbackSubtitle =
                        args["subtitle"] as? String ?: playbackSubtitle
                    playbackAspectRatio =
                        (args["aspectRatio"] as? Number)?.toDouble()
                            ?.coerceIn(0.42, 2.39) ?: playbackAspectRatio
                    val playing = args["isPlaying"] as? Boolean ?: false
                    playbackPlaying = playing
                    if (playing) requestNotificationPermission()
                    PlaybackForegroundService.update(
                        context = this,
                        title = playbackTitle,
                        subtitle = playbackSubtitle,
                        isPlaying = playing,
                        positionMs = (args["positionMs"] as? Number)?.toLong() ?: 0L,
                        durationMs = (args["durationMs"] as? Number)?.toLong() ?: 0L,
                    )
                    updatePictureInPictureParams()
                    result.success(null)
                }
                "enterPictureInPicture" -> result.success(enterPlaybackPip())
                "stop" -> {
                    playbackActive = false
                    PlaybackForegroundService.stop(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        connectivityManager = getSystemService(ConnectivityManager::class.java)
        networkChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NETWORK_CHANNEL)
        networkChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "current" -> result.success(networkType())
                else -> result.notImplemented()
            }
        }
        networkEvents =
            EventChannel(flutterEngine.dartExecutor.binaryMessenger, NETWORK_EVENTS)
        networkEvents?.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                networkEventSink = events
                emitNetworkType()
            }

            override fun onCancel(arguments: Any?) {
                networkEventSink = null
            }
        })
        startNetworkMonitoring()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (
            playbackActive &&
            playbackPlaying &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
        ) {
            enterPlaybackPip()
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        playbackChannel?.invokeMethod(
            "onPipStateChanged",
            mapOf("active" to isInPictureInPictureMode),
        )
    }

    private fun enterPlaybackPip(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !playbackActive) return false
        return runCatching {
            enterPictureInPictureMode(buildPictureInPictureParams())
        }.getOrDefault(false)
    }

    private fun updatePictureInPictureParams() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !playbackActive) return
        runCatching { setPictureInPictureParams(buildPictureInPictureParams()) }
    }

    private fun buildPictureInPictureParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(
                Rational(
                    (playbackAspectRatio * 1000).roundToInt().coerceAtLeast(1),
                    1000,
                ),
            )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder
                .setAutoEnterEnabled(playbackPlaying)
                .setSeamlessResizeEnabled(true)
        }
        builder.setActions(
            listOf(
                RemoteAction(
                    Icon.createWithResource(
                        this,
                        if (playbackPlaying) {
                            android.R.drawable.ic_media_pause
                        } else {
                            android.R.drawable.ic_media_play
                        },
                    ),
                    if (playbackPlaying) "暂停" else "播放",
                    if (playbackPlaying) "暂停" else "播放",
                    PlaybackForegroundService.pipActionIntent(
                        this,
                        PlaybackForegroundService.PIP_ACTION_TOGGLE,
                        21,
                    ),
                ),
                RemoteAction(
                    Icon.createWithResource(this, android.R.drawable.ic_media_next),
                    "下一集",
                    "播放下一集",
                    PlaybackForegroundService.pipActionIntent(
                        this,
                        PlaybackForegroundService.PIP_ACTION_NEXT,
                        22,
                    ),
                ),
            ),
        )
        return builder.build()
    }

    private fun requestNotificationPermission() {
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                PLAYBACK_NOTIFICATION_PERMISSION,
            )
        }
    }

    private fun freeBytes(path: String): Long? = try {
        var file = File(path)
        while (!file.exists() && file.parentFile != null) {
            file = file.parentFile!!
        }
        file.usableSpace.takeIf { it > 0 }
    } catch (_: Exception) {
        null
    }

    private fun startNetworkMonitoring() {
        if (networkCallback != null) return
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = emitNetworkType()
            override fun onLost(network: Network) = emitNetworkType()
            override fun onUnavailable() = emitNetworkType()
            override fun onCapabilitiesChanged(
                network: Network,
                networkCapabilities: NetworkCapabilities,
            ) = emitNetworkType()
        }
        networkCallback = callback
        try {
            connectivityManager?.registerDefaultNetworkCallback(callback)
        } catch (_: Exception) {
            networkCallback = null
        }
    }

    private fun emitNetworkType() {
        runOnUiThread {
            val value = networkType()
            if (value == lastNetworkType) return@runOnUiThread
            lastNetworkType = value
            networkEventSink?.success(value)
        }
    }

    private fun networkType(): String {
        val capabilities =
            connectivityManager?.activeNetwork?.let {
                connectivityManager?.getNetworkCapabilities(it)
            } ?: return "none"
        return when {
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            connectivityManager?.isActiveNetworkMetered == true -> "cellular"
            else -> "other"
        }
    }

    private fun appInfo(): Map<String, Any> {
        val info = packageInfo()
        return mapOf(
            "versionName" to (info.versionName ?: ""),
            "versionCode" to versionCodeOf(info),
            "supportedAbis" to (Build.SUPPORTED_ABIS ?: emptyArray<String>()).toList(),
        )
    }

    @Suppress("DEPRECATION")
    private fun packageInfo(): PackageInfo =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
        } else {
            packageManager.getPackageInfo(packageName, 0)
        }

    private fun downloadDir(): File {
        val base = getExternalFilesDir(null) ?: filesDir
        val directory = File(base, "updates")
        if (!directory.exists()) directory.mkdirs()
        return directory
    }

    private fun openReleasePage(rawUrl: String) {
        val uri = Uri.parse(rawUrl)
        require(uri.scheme == "http" || uri.scheme == "https") {
            "invalid release url"
        }
        startActivity(Intent(Intent.ACTION_VIEW, uri))
    }

    private fun installApk(apk: File) {
        val uri =
            FileProvider.getUriForFile(this, "$packageName.fileprovider", apk)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(intent)
    }

    private fun verifyInPlaceUpdate(apk: File) {
        if (!apk.exists()) throw InstallBlocked("安装包不存在，请重新下载")
        val flags =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                PackageManager.GET_SIGNING_CERTIFICATES
            } else {
                @Suppress("DEPRECATION")
                PackageManager.GET_SIGNATURES
            }
        val archive =
            packageManager.getPackageArchiveInfo(apk.absolutePath, flags)
                ?: throw InstallBlocked("安装包解析失败，请重新下载")
        if (archive.packageName != packageName) {
            throw InstallBlocked(
                "安装包与当前应用不一致（${archive.packageName}），已取消安装",
            )
        }
        val installed = packageInfo()
        val newCode = versionCodeOf(archive)
        val oldCode = versionCodeOf(installed)
        if (newCode < oldCode) {
            throw InstallBlocked(
                "安装包版本 ${archive.versionName}（$newCode）低于当前版本 " +
                    "${installed.versionName}（$oldCode），系统只能先卸载再安装，" +
                    "设置、播放记录和下载会一起清空。请使用更高的版本号重新构建",
            )
        }
        if (signerDigests(installed) != signerDigests(archive)) {
            throw InstallBlocked(
                "安装包签名与当前版本不一致，系统只能先卸载再安装，" +
                    "设置、播放记录和下载会一起清空。请改用同一 keystore 构建",
            )
        }
    }

    private fun versionCodeOf(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }

    @Suppress("DEPRECATION")
    private fun signerDigests(info: PackageInfo): Set<String> {
        val signatures =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.signingInfo?.apkContentsSigners
            } else {
                info.signatures
            }
        return signatures?.map { sha256(it.toByteArray()) }?.toSet() ?: emptySet()
    }

    private fun sha256(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes)
            .joinToString("") { "%02x".format(it) }

    private class InstallBlocked(message: String) : Exception(message)

    override fun onDestroy() {
        storageChannel?.setMethodCallHandler(null)
        downloadsChannel?.setMethodCallHandler(null)
        secureSessionChannel?.setMethodCallHandler(null)
        updaterChannel?.setMethodCallHandler(null)
        playbackChannel?.setMethodCallHandler(null)
        PlaybackForegroundService.onTogglePlayback = null
        PlaybackForegroundService.onNext = null
        PlaybackForegroundService.onPrevious = null
        PlaybackForegroundService.stop(this)
        networkChannel?.setMethodCallHandler(null)
        networkEvents?.setStreamHandler(null)
        networkCallback?.let {
            try {
                connectivityManager?.unregisterNetworkCallback(it)
            } catch (_: Exception) {
                // The callback may already have been removed with the process.
            }
        }
        networkCallback = null
        networkEventSink = null
        super.onDestroy()
    }

    private companion object {
        const val UPDATER_CHANNEL = "bear_tv/mobile_updater"
        const val NETWORK_CHANNEL = "bear_tv/network"
        const val NETWORK_EVENTS = "bear_tv/network_events"
        const val PLAYBACK_NOTIFICATION_PERMISSION = 7402
    }
}
