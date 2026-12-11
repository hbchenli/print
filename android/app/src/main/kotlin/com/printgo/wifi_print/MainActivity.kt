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

    /** Office 离线转换器，只在真正需要转换时初始化。 */
    private val officeConverter by lazy { OfficeConverter.getInstance() }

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
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OFFICE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "convertToPdf" -> {
                    val source = call.argument<String>("sourcePath")
                    val output = call.argument<String>("outputPath")
                    if (source == null || output == null) {
                        result.error("INVALID_ARGS", "缺少源文件 or 输出路径", null)
                        return@setMethodCallHandler
                    }
                    if (!officeConverter.init(this)) {
                        result.error(
                            "INIT_FAILED",
                            officeConverter.getLastError() ?: "Office 转换不可用",
                            null,
                        )
                        return@setMethodCallHandler
                    }
                    val converted = officeConverter.convertToPdf(source, output)
                    if (converted != null) {
                        result.success(converted)
                    } else {
                        result.error(
                            "CONVERT_FAILED",
                            officeConverter.getLastError() ?: "转换失败",
                            null,
                        )
                    }
                }
                else -> result.notImplemented()
            }
        }
        collectSharedFiles(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        collectSharedFiles(intent)
    }

    override fun onResume() {
        super.onResume()
        // 部分定制系统（如荣耀）从后台用 ACTION_SEND 唤起 singleTop activity 时，
        // 只把原任务带到前台而不调用 onNewIntent，导致分享丢失。
        // 这里再兜一次：collectSharedFiles 内部会把 intent.action 置空，重复调用是安全的。
        collectSharedFiles(intent)
    }

    private fun collectSharedFiles(intent: Intent?) {
        if (intent == null) return
        val action = intent.action
        if (action != Intent.ACTION_SEND &&
            action != Intent.ACTION_SEND_MULTIPLE &&
            action != Intent.ACTION_VIEW
        ) {
            return
        }

        val uris = mutableListOf<Uri>()
        if (action == Intent.ACTION_SEND) {
            @Suppress("DEPRECATION")
            (intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)?.let {
                uris.add(it)
            }
            intent.data?.let { uris.add(it) }
        } else if (action == Intent.ACTION_SEND_MULTIPLE) {
            @Suppress("DEPRECATION")
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                ?.let { uris.addAll(it) }
        } else {
            // 「用其他应用打开」：文件在 intent.data 里。
            intent.data?.let { uris.add(it) }
            @Suppress("DEPRECATION")
            (intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)?.let {
                uris.add(it)
            }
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
        private const val OFFICE_CHANNEL = "com.printgo.wifi_print/office"
        private const val WIFI_CHANNEL = "com.printgo.wifi_print/wifi"
    }
}
