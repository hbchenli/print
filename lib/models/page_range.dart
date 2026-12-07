/// 「打印范围」输入的解析。
///
/// 支持这些写法，尽量贴近普通人的习惯：
/// * 留空、`全部`、`全部页面` → 所有页面
/// * `3` → 只打第 3 页
/// * `1-5`、`第1-5页`、`1~5` → 第 1 至 5 页
/// * `3-` → 第 3 页到最后一页；`-5` → 第 1 至 5 页
/// * `1,3,5`、`1-3,8`、`1、3、5` → 多个页码或区间
/// * `奇数页`、`偶数页` → 按奇偶筛选
/// * `5-3` 会按 `3-5` 处理，不报错
class PageRange {
  const PageRange._({
    required this.source,
    required this.pages,
    required this.isAll,
    this.error,
  });

  /// 归一化后的输入，用于界面展示（例如 `1-5、8`）。
  final String source;

  /// 1 基页码，升序去重；`isAll` 为真时是 null。
  ///
  /// 当输入里有「奇数页」「偶数页」但不知道总页数时，这里也是 null，
  /// 此时 [error] 仍为 null，调用方需要带上总页数再解析一次。
  final List<int>? pages;

  final bool isAll;
  final String? error;

  bool get isValid => error == null;

  /// 给界面看的简短描述。
  String get label {
    if (isAll) return '全部页面';
    if (source == '奇数页' || source == '偶数页') return source;
    // 「3 起」这类描述不再补「页」，避免出现「第 3 起 页」。
    if (source.endsWith('起')) {
      return '第 ${source.substring(0, source.length - 1).trim()} 页起';
    }
    return '第 $source 页';
  }

  static const _hint = '页码范围格式不对，可以填 1-5、1,3,7 或 奇数页';

  /// 解析输入。[total] 为总页数；不知道时传 null，此时只做语法检查。
  factory PageRange.parse(String raw, {int? total}) {
    var text = raw.trim();
    if (text.isEmpty) return const PageRange._(source: '', pages: null, isAll: true);

    // 全角标点、各种连接符统一成半角，空白直接去掉。
    // 全角数字（０-９）转半角，粘贴中文输入法的内容时很常见。
    text = text.replaceAllMapped(
      RegExp(r'[\uFF10-\uFF19]'),
      (match) => String.fromCharCode(match.group(0)!.codeUnitAt(0) - 0xFEE0),
    );
    text = text
        .replaceAll(RegExp('[\uFF0D\u2013\u2014\u2212~\uFF5E]'), '-')
        .replaceAll(RegExp('[\uFF0C\u3001\uFF1B;]'), ',')
        .replaceAll(RegExp(r'\s+'), '')
        .toLowerCase();

    const allWords = {'全部', '全部页', '全部页面', '所有', '所有页', 'all', '*'};
    if (allWords.contains(text)) {
      return const PageRange._(source: '', pages: null, isAll: true);
    }

    // 去掉「第」「页」，让「第3页」「3-5页」也能识别。
    text = text.replaceAll('第', '').replaceAll('页', '');
    if (text.isEmpty) {
      return const PageRange._(source: '', pages: null, isAll: true);
    }

    final parts = text.split(',').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty) {
      return const PageRange._(source: '', pages: null, isAll: true);
    }

    final picked = <int>{};
    var needsTotal = false;
    var odd = false;
    var even = false;

    for (final part in parts) {
      if (part == '奇数' || part == '单数' || part == 'odd') {
        odd = true;
        if (total != null) {
          for (var page = 1; page <= total; page += 2) {
            picked.add(page);
          }
        } else {
          needsTotal = true;
        }
        continue;
      }
      if (part == '偶数' || part == '双数' || part == 'even') {
        even = true;
        if (total != null) {
          for (var page = 2; page <= total; page += 2) {
            picked.add(page);
          }
        } else {
          needsTotal = true;
        }
        continue;
      }

      final range = RegExp(r'^(\d*)-(\d*)$').firstMatch(part);
      if (range != null) {
        final left = range.group(1) ?? '';
        final right = range.group(2) ?? '';
        if (left.isEmpty && right.isEmpty) {
          return const PageRange._(source: '', pages: null, isAll: false, error: _hint);
        }
        var start = left.isEmpty ? 1 : int.tryParse(left);
        var end = right.isEmpty ? total : int.tryParse(right);
        if (start == null || (end == null && right.isNotEmpty)) {
          return const PageRange._(source: '', pages: null, isAll: false, error: _hint);
        }
        if (end == null) {
          // `3-` 但还不知道总页数：留到打印时再展开。
          needsTotal = true;
          continue;
        }
        if (start < 1 || end < 1) {
          return const PageRange._(source: '', pages: null, isAll: false, error: '页码要从 1 开始');
        }
        if (start > end) {
          final swap = start;
          start = end;
          end = swap;
        }
        if (total != null && end > total) {
          return PageRange._(
            source: text,
            pages: null,
            isAll: false,
            error: '页码超出范围，这份文件共 $total 页',
          );
        }
        for (var page = start; page <= end; page++) {
          picked.add(page);
        }
        continue;
      }

      final single = int.tryParse(part);
      if (single == null) {
        return const PageRange._(source: '', pages: null, isAll: false, error: _hint);
      }
      if (single < 1) {
        return const PageRange._(source: '', pages: null, isAll: false, error: '页码要从 1 开始');
      }
      if (total != null && single > total) {
        return PageRange._(
          source: text,
          pages: null,
          isAll: false,
          error: '页码超出范围，这份文件共 $total 页',
        );
      }
      picked.add(single);
    }

    if (needsTotal && total == null) {
      return PageRange._(
        source: _display(odd: odd, even: even, text: text),
        pages: null,
        isAll: false,
      );
    }

    final pages = picked.toList()..sort();
    return PageRange._(
      source: _display(odd: odd, even: even, text: text),
      pages: pages,
      isAll: false,
    );
  }

  /// 展示文本：`1,3,5` → `1、3、5`，`-4` → `1-4`，`3-` → `3 起`。
  static String _display({
    required bool odd,
    required bool even,
    required String text,
  }) {
    final parts = <String>[
      if (odd) '奇数页',
      if (even) '偶数页',
      if (!odd && !even)
        text.split(',').map(_displayPart).where((part) => part.isNotEmpty).join('、'),
    ];
    return parts.join('、');
  }

  static String _displayPart(String part) {
    final open = RegExp(r'^(\d*)-(\d*)$').firstMatch(part);
    if (open == null) return part;
    final left = open.group(1) ?? '';
    final right = open.group(2) ?? '';
    if (left.isEmpty && right.isNotEmpty) return '1-$right';
    if (left.isNotEmpty && right.isEmpty) return '$left 起';
    return part;
  }
}
