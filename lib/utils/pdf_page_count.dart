import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// 从 PDF 字节里读取总页数。
///
/// 只做只读解析：先直接找页面树节点 `/Type /Pages`，再对每个
/// `stream … endstream` 尝试 Flate 解压后重找一遍（有些生成器会把
/// 页面树放进压缩的对象流里）。有多处 `/Count` 时取最大值。
///
/// 解析不出来时返回 null，界面就不显示页数，绝不影响打印本身。
class PdfPageCount {
  const PdfPageCount._();

  static final RegExp _pagesNode = RegExp(
    r'/Type\s*/Pages',
    caseSensitive: false,
  );
  static final RegExp _count = RegExp(r'/Count\s+(\d+)');
  static final RegExp _stream = RegExp(
    r'stream\r?\n',
    caseSensitive: false,
  );
  static final RegExp _pageObject = RegExp(
    r'/Type\s*/Page[^s]',
    caseSensitive: false,
  );

  static int? fromBytes(Uint8List bytes) {
    try {
      final text = latin1.decode(bytes, allowInvalid: true);
      final found = _scan(text);
      if (found != null) return found;

      // 页面树可能在压缩流里：逐个解开再找。
      var best = 0;
      for (final match in _stream.allMatches(text)) {
        final end = text.indexOf('endstream', match.end);
        if (end <= match.start) continue;
        final chunk = Uint8List.sublistView(
          bytes,
          match.end,
          end > bytes.length ? bytes.length : end,
        );
        final decoded = _inflate(chunk);
        if (decoded == null) continue;
        final value = _scan(decoded);
        if (value != null && value > best) best = value;
      }
      return best > 0 ? best : null;
    } catch (_) {
      return null;
    }
  }

  /// 直接在一段 PDF 文本里找页数。
  static int? _scan(String text) {
    var max = 0;
    for (final match in _pagesNode.allMatches(text)) {
      final window = text.substring(
        match.end,
        match.end + 400 > text.length ? text.length : match.end + 400,
      );
      final count = _count.firstMatch(window);
      if (count == null) continue;
      final value = int.tryParse(count.group(1) ?? '');
      if (value != null && value > max) max = value;
    }
    if (max > 0) return max;

    // 没有 Pages 节点时，退化统计单独的 /Type /Page 对象。
    final pages = _pageObject.allMatches(text).length;
    return pages > 0 ? pages : null;
  }

  static String? _inflate(Uint8List data) {
    try {
      final out = const ZLibDecoder().decodeBytes(data);
      if (out.isEmpty) return null;
      return latin1.decode(out, allowInvalid: true);
    } catch (_) {
      return null;
    }
  }
}
