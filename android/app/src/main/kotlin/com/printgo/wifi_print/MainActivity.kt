package com.printgo.wifi_print

import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 接收微信 / QQ / 系统文件管理器「分享」过来的文件。
 *
 * 收到的 content:// 先复制到应用缓存目录，再把路径交给 Flutter；
 * Flutter 侧再导入到私有目录，和从文件选择器进来的文件走同一条链路。
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    /** Flutter 还没准备好时收到的文件，等它来取。 */
    private val pending = mutableListOf<String>()

    /** 上次分享里有几个文件读不出来（对方没给权限 / 文件已删除）。 */
    private var pendingFailed = 0

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 网络状态单独一个通道：判断「当前活动网络是不是 Wi-Fi」。
        WifiStatus.register(
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                WIFI_CHANNEL,
            ),
            this,
        )
        channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL,
        ).also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSharedFiles" -> {
                        result.success(
                            mapOf(
                                "paths" to pending.toList(),
                                "failed" to pendingFailed,
                            ),
                        )
                        pending.clear()
                        pendingFailed = 0
                    }
                    else -> result.notImplemented()
                }
            }
        }
        collectSharedFiles(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        collectSharedFiles(intent)
    }

    private fun collectSharedFiles(intent: Intent?) {
        if (intent == null) return
        if (intent.action != Intent.ACTION_SEND &&
            intent.action != Intent.ACTION_SEND_MULTIPLE
        ) {
            return
        }

        val uris = mutableListOf<Uri>()
        if (intent.action == Intent.ACTION_SEND) {
            @Suppress("DEPRECATION")
            (intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)?.let {
                uris.add(it)
            }
            intent.data?.let { uris.add(it) }
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                ?.let { uris.addAll(it) }
        }
        // 有些应用只把文件放在 ClipData 里。
        val clip = intent.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) {
                clip.getItemAt(i).uri?.let { uris.add(it) }
            }
        }
        val unique = uris.distinct()
        if (unique.isEmpty()) return

        // 消费掉这次分享，避免界面重建时重复导入。
        intent.action = null
        intent.removeExtra(Intent.EXTRA_STREAM)

        val paths = unique.mapNotNull { copyToCache(it) }
        pending.addAll(paths)
        pendingFailed += unique.size - paths.size

        // 只是通知一声，真正的结果由 Flutter 调 getSharedFiles 取走，
        // 这样冷启动和热启动走同一条逻辑，不会重复导入。
        channel?.invokeMethod("onSharedFiles", null)
    }

    /** 把 content:// 复制到缓存目录，返回真实路径。 */
    private fun copyToCache(uri: Uri): String? {
        return try {
            val name = displayName(uri) ?: "shared_${System.currentTimeMillis()}"
            val dir = File(cacheDir, "shared").apply { mkdirs() }
            val target = File(dir, "${System.currentTimeMillis()}_$name")
            contentResolver.openInputStream(uri)?.use { input ->
                target.outputStream().use { output -> input.copyTo(output) }
            } ?: return null
            if (target.length() == 0L) {
                target.delete()
                null
            } else {
                target.absolutePath
            }
        } catch (_: Exception) {
            // 对方应用没给读权限，或文件已被删除。
            null
        }
    }

    private fun displayName(uri: Uri): String? {
        if (uri.scheme == "file") return uri.lastPathSegment
        return try {
            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0 && cursor.moveToFirst()) cursor.getString(index)
                else null
            }
        } catch (_: Exception) {
            // 读不到名字就用时间戳兜底，别因此丢掉文件本身。
            null
        }
    }

    companion object {
        private const val CHANNEL = "com.printgo.wifi_print/share"
        private const val WIFI_CHANNEL = "com.printgo.wifi_print/wifi"
    }
}
