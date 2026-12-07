import 'package:flutter/services.dart';
import 'package:network_info_plus/network_info_plus.dart';

/// 当前 Wi-Fi 连接信息。
class WifiInfo {
  const WifiInfo({this.ssid, this.ip, this.gateway, this.subnet});

  final String? ssid;
  final String? ip;
  final String? gateway;
  final String? subnet;

  bool get connected => ip != null && ip!.isNotEmpty;

  String get displayName {
    final value = ssid;
    if (value == null || value.isEmpty || value == '<unknown ssid>') {
      return connected ? '已连接 Wi-Fi' : '未连接 Wi-Fi';
    }
    return value;
  }
}

class NetworkService {
  final NetworkInfo _info = NetworkInfo();

  static const _channel = MethodChannel('com.printgo.wifi_print/wifi');

  /// 系统网络变化时回调，用于在界面打开期间实时更新状态。
  static void listen(void Function() onChanged) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onWifiChanged') onChanged();
      return null;
    });
  }

  Future<WifiInfo> read() async {
    // 先问系统「现在是不是 Wi-Fi」：插件只看活动网络，开着 5G 时会误报。
    final native = await _nativeStatus();
    if (native != null) return native;
    return _readFromPlugin();
  }

  Future<WifiInfo?> _nativeStatus() async {
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'wifiStatus',
      );
      if (result == null) return null;
      if (result['connected'] != true) return const WifiInfo();
      return WifiInfo(
        ssid: result['ssid'] as String?,
        ip: result['ip'] as String?,
      );
    } catch (_) {
      // iOS / 桌面 / 测试环境走插件。
      return null;
    }
  }

  Future<WifiInfo> _readFromPlugin() async {
    try {
      final values = await Future.wait<String?>([
        _info.getWifiName(),
        _info.getWifiIP(),
        _info.getWifiGatewayIP(),
        _info.getWifiSubmask(),
      ]);
      return WifiInfo(
        ssid: values[0],
        ip: values[1],
        gateway: values[2],
        subnet: values[3],
      );
    } catch (_) {
      return const WifiInfo();
    }
  }
}
