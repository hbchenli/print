package com.printgo.wifi_print

import android.app.Activity
import android.util.Log
import org.libreoffice.kit.LibreOfficeKit
import org.libreoffice.kit.Office
import java.io.File

/**
 * 应用内离线 Office 转换（LibreOfficeKit，MPL-2.0）。
 *
 * 只加载一次 LibreOffice 运行时；每个文档转换结束后销毁 Document，
 * Office 实例保持到进程结束，避免反复初始化导致 native 崩溃。
 */
class OfficeConverter private constructor() {
    private val lock = Any()
    private var office: Office? = null
    private var nativeInitialized = false
    private var lastError: String? = null

    companion object {
        private const val TAG = "OfficeConverter"

        @Volatile
        private var instance: OfficeConverter? = null

        fun getInstance(): OfficeConverter =
            instance ?: synchronized(this) {
                instance ?: OfficeConverter().also { instance = it }
            }
    }

    fun getLastError(): String? = lastError

    fun init(activity: Activity): Boolean = synchronized(lock) {
        if (office != null) return true
        lastError = null
        try {
            if (!nativeInitialized) {
                setupRuntime(activity)
                LibreOfficeKit.putenv("SAL_LOG=+WARN+INFO")
                LibreOfficeKit.putenv("SAL_LOK_OPTIONS=compact_fonts")
                LibreOfficeKit.init(activity)
                nativeInitialized = true
            }
            val handle = LibreOfficeKit.getLibreOfficeKitHandle()
            if (handle == null) {
                lastError = "LibreOffice 运行时未能启动"
                Log.e(TAG, lastError ?: "")
                return false
            }
            office = Office(handle)
            Log.i(TAG, "LibreOfficeKit ready")
            true
        } catch (t: Throwable) {
            lastError = t.message ?: "LibreOffice 运行时初始化失败"
            Log.e(TAG, "init failed", t)
            false
        }
    }

    /**
     * 复制 LibreOffice 官方运行时配置到 dataDir。
     *
     * 官方 LibreOffice Viewer 启动时会把 assets/unpack/{etc,program,user} 复制到
     * dataDir，native 代码用 dataDir 作为 $APP_DATA_DIR，从中读取 sofficerc 等。
     * 之前手写 sofficerc 缺少 HOME/OSL_SOCKET_PATH，会导致 DeploymentException。
     */
    private fun setupRuntime(activity: Activity) {
        val dataDir = activity.applicationInfo.dataDir
        copyAssets(activity, "unpack", File(dataDir))
        // sofficerc 指向 $APP_DATA_DIR/cache，确保存在。
        File(dataDir, "cache").mkdirs()
    }

    private fun copyAssets(activity: Activity, fromAssetPath: String, target: File) {
        val assets = activity.assets.list(fromAssetPath) ?: return
        if (assets.isEmpty()) {
            // 是文件：复制它（只在目标不存在或版本变化时覆盖）。
            activity.assets.open(fromAssetPath).use { input ->
                target.outputStream().use { output -> input.copyTo(output) }
            }
            return
        }
        if (!target.exists()) target.mkdirs()
        for (name in assets) {
            val child = "$fromAssetPath/$name"
            copyAssets(activity, child, File(target, name))
        }
    }

    /**
     * 把 doc/xls/ppt/pptx 转成 PDF，返回输出文件路径。
     * 失败返回 null，可通过 [getLastError] 取原因。
     */
    fun convertToPdf(sourcePath: String, outputPath: String): String? = synchronized(lock) {
        lastError = null
        val currentOffice = office
        if (currentOffice == null) {
            lastError = "LibreOffice 运行时尚未就绪"
            return null
        }
        val source = File(sourcePath)
        if (!source.exists()) {
            lastError = "源文件不存在"
            return null
        }
        var document: org.libreoffice.kit.Document? = null
        try {
            document = currentOffice.documentLoad(source.absolutePath)
            if (document == null) {
                // 某些 LOKit 版本要求 file:// URL 才能打开。
                document = currentOffice.documentLoad("file://${source.absolutePath}")
            }
            if (document == null) {
                lastError = currentOffice.error.ifEmpty { "无法打开该文件" }
                Log.e(TAG, "documentLoad failed: $lastError")
                return null
            }
            document.initializeForRendering()
            val output = File(outputPath)
            output.parentFile?.mkdirs()
            // 不同 LOKit 版本对 saveAs 的目标 URL 格式要求不同：
            // 先试纯路径，再试 file:// URL，取第一个真正产出 PDF 的。
            document.saveAs(output.absolutePath, "pdf", "")
            if (!output.exists() || output.length() == 0L) {
                if (output.exists()) output.delete()
                document.saveAs("file://${output.absolutePath}", "pdf", "")
            }
            val error = currentOffice.error
            if (error.isNotEmpty()) {
                lastError = error
                Log.e(TAG, "saveAs error: $error")
                return null
            }
            if (!output.exists() || output.length() == 0L) {
                lastError = "转换结果为空"
                return null
            }
            Log.i(TAG, "converted ${source.name} -> ${output.length()} bytes")
            return output.absolutePath
        } catch (t: Throwable) {
            lastError = t.message ?: "转换失败"
            Log.e(TAG, "convert failed", t)
            return null
        } finally {
            try {
                document?.destroy()
            } catch (t: Throwable) {
                Log.w(TAG, "document destroy failed", t)
            }
        }
    }
}
