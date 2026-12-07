package com.printgo.wifi_print

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel

/**
 * 判断「现在是不是真的在 Wi-Fi 上」，并在网络变化时主动通知 Flutter。
 *
 * network_info_plus 取的是当前活动网络的 IP：Wi-Fi 关掉、改用 5G 时，
 * 它照样会返回 5G 的地址，界面就会误报「已连 Wi-Fi」。
 * 这里直接问 ConnectivityManager，确认活动网络带 TRANSPORT_WIFI。
 */
object WifiStatus {

    private val main = Handler(Looper.getMainLooper())
    private var callback: ConnectivityManager.NetworkCallback? = null

    fun read(context: Context): Map<String, Any?> {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE)
                as? ConnectivityManager
                ?: return mapOf("connected" to false)

        val network = cm.activeNetwork
        val capabilities = network?.let { cm.getNetworkCapabilities(it) }
        val onWifi = capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
        if (!onWifi) return mapOf("connected" to false)

        var ip: String? = null
        val link = network?.let { cm.getLinkProperties(it) }
        link?.linkAddresses?.firstOrNull { address ->
            address.address.hostAddress?.contains('.') == true
        }?.let { ip = it.address.hostAddress }

        return mapOf(
            "connected" to true,
            "ip" to ip,
            "ssid" to ssid(context),
        )
    }

    @Suppress("DEPRECATION")
    private fun ssid(context: Context): String? {
        return try {
            val wm = context.applicationContext
                .getSystemService(Context.WIFI_SERVICE) as? WifiManager
            // Android 13+ 没给定位权限时这里会返回 <unknown ssid>，属正常。
            wm?.connectionInfo?.ssid?.trim('"')
        } catch (_: Exception) {
            null
        }
    }

    /** 注册通道，并开始监听 Wi-Fi / 移动数据的切换。 */
    fun register(channel: MethodChannel, context: Context) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "wifiStatus" -> result.success(read(context))
                else -> result.notImplemented()
            }
        }

        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE)
                as? ConnectivityManager
                ?: return
        if (callback != null) return

        val cb = object : ConnectivityManager.NetworkCallback() {
            // 默认网络切换（含 Wi-Fi 开关）都会走到这里。
            override fun onAvailable(network: Network) = notify(channel)
            override fun onLost(network: Network) = notify(channel)
            override fun onCapabilitiesChanged(
                network: Network,
                capabilities: NetworkCapabilities,
            ) = notify(channel)
        }
        callback = cb
        runCatching { cm.registerDefaultNetworkCallback(cb) }
    }

    private fun notify(channel: MethodChannel) {
        main.post { channel.invokeMethod("onWifiChanged", null) }
    }
}
