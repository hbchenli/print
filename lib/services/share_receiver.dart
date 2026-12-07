import 'package:flutter/services.dart';

/// 一次分享的结果：成功读到的路径，以及读不出来的数量。
class SharedPayload {
  const SharedPayload({this.paths = const [], this.failed = 0});

  final List<String> paths;

  /// 对方应用没有给读权限，或文件已被删除的数量。
  final int failed;

  bool get isEmpty => paths.isEmpty && failed == 0;
}

/// 接收系统「分享」过来的文件（微信、QQ、文件管理器等）。
///
/// Android 侧把 content:// 复制到缓存后回调 [listen]，这里再交给
/// AppState 导入；iOS 侧目前没有这条通道，调用会静默返回空结果。
class ShareReceiver {
  static const _channel = MethodChannel('com.printgo.wifi_print/share');

  /// 监听新的分享（应用已在前台时）。
  static void listen(void Function(SharedPayload payload) onFiles) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedFiles') {
        final payload = await takePending();
        if (!payload.isEmpty) onFiles(payload);
      }
      return null;
    });
  }

  /// 取走启动时收到、还没处理的分享文件。
  static Future<SharedPayload> takePending() async {
    try {
      final result = await _channel.invokeMethod<Object?>('getSharedFiles');
      if (result is Map) {
        final paths = (result['paths'] as List?)
                ?.whereType<String>()
                .where((path) => path.isNotEmpty)
                .toList() ??
            const <String>[];
        final failed = (result['failed'] as num?)?.toInt() ?? 0;
        return SharedPayload(paths: paths, failed: failed);
      }
      // 旧格式（纯路径数组）兜底。
      if (result is List) {
        return SharedPayload(paths: result.whereType<String>().toList());
      }
      return const SharedPayload();
    } catch (_) {
      // 桌面 / 测试环境 / iOS 没有这条通道。
      return const SharedPayload();
    }
  }
}
