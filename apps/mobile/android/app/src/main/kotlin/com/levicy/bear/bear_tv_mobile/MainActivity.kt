package com.levicy.bear.bear_tv_mobile

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private var storageChannel: MethodChannel? = null
    private var downloadsChannel: MethodChannel? = null
    private var secureSessionChannel: MethodChannel? = null
    private var updaterChannel: MethodChannel? = null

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
                    if (DownloadForegroundService.isRunning()) {
                        DownloadForegroundService.update(title, text, progress, max)
                    } else {
                        DownloadForegroundService.start(this, title, text, progress, max)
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
        super.onDestroy()
    }

    private companion object {
        const val UPDATER_CHANNEL = "bear_tv/mobile_updater"
    }
}
