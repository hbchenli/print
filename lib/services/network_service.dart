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

  Future<WifiInfo> read() async {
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
