import 'package:flutter/services.dart';

/// 应用内离线 Office 转换：通过原生 LibreOfficeKit 把旧版 Office 文档转成 PDF。
///
/// 只有 Android 实现了该通道；iOS / 测试环境调用会抛 [MissingPluginException]，
/// 调用方据此给出「当前设备暂不支持自动转换」的明确提示。
class OfficeConversionService {
  const OfficeConversionService();

  static const MethodChannel _channel = MethodChannel(
    'com.printgo.wifi_print/office',
  );

  /// 可以在设备内离线转成 PDF 的格式。
  ///
  /// 仅覆盖旧版二进制 Office（.doc/.xls/.ppt/.pptx）——这些格式没有
  /// 内置解析器，必须交给 LibreOfficeKit。OOXML（.docx/.xlsx）由
  /// OfficeParser 直接渲染，这样纸张方向、边距、打印范围等用户设置
  /// 才能生效，页数也与文档一致，不会被 LibreOffice 的默认纸张覆盖。
  static const Set<String> convertibleExtensions = {
    'doc',
    'dot',
    'xls',
    'xlt',
    'ppt',
    'pptx',
  };

  static bool isConvertible(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0) return false;
    return convertibleExtensions.contains(
      name.substring(dot + 1).toLowerCase(),
    );
  }

  /// 返回生成的 PDF 路径。失败时抛出 [PlatformException] 或 [MissingPluginException]。
  Future<String> convertToPdf(String sourcePath, String outputPath) async {
    final result = await _channel.invokeMethod<String>('convertToPdf', {
      'sourcePath': sourcePath,
      'outputPath': outputPath,
    });
    if (result == null || result.isEmpty) {
      throw const FormatException('转换结果为空');
    }
    return result;
  }
}
