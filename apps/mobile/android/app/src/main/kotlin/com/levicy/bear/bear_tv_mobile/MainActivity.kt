package com.levicy.bear.bear_tv_mobile

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var storageChannel: MethodChannel? = null
    private var downloadsChannel: MethodChannel? = null
    private var secureSessionChannel: MethodChannel? = null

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

    override fun onDestroy() {
        storageChannel?.setMethodCallHandler(null)
        downloadsChannel?.setMethodCallHandler(null)
        secureSessionChannel?.setMethodCallHandler(null)
        super.onDestroy()
    }
}
