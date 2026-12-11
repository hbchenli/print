/// 已加入打印列表的文件类型。
///
/// [word] 与 [excel] 指 Office Open XML（.docx / .xlsx）；
/// 旧版二进制 .doc / .xls / .ppt / .pptx 会在导入时自动转成 PDF。
enum DocumentKind { image, pdf, text, word, excel, other }

/// 已加入打印列表的文件。
class PrintDocument {
  const PrintDocument({
    required this.id,
    required this.name,
    required this.path,
    required this.kind,
    required this.sizeBytes,
  });

  final String id;
  final String name;
  final String path;
  final DocumentKind kind;
  final int sizeBytes;

  String get sizeLabel {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  String get kindLabel => switch (kind) {
        DocumentKind.image => '图片',
        DocumentKind.pdf => 'PDF',
        DocumentKind.text => '文本',
        DocumentKind.word => 'Word',
        DocumentKind.excel => 'Excel',
        DocumentKind.other => '文件',
      };

  /// 该类型是否支持在应用内转换后打印。
  bool get isPrintable => kind != DocumentKind.other;

  static DocumentKind kindFromName(String name) {
    final lower = name.toLowerCase();
    final dot = lower.lastIndexOf('.');
    final ext = dot == -1 ? '' : lower.substring(dot + 1);
    return switch (ext) {
      'png' ||
      'jpg' ||
      'jpeg' ||
      'webp' ||
      'heic' ||
      'heif' ||
      'bmp' ||
      'gif' ||
      'tif' ||
      'tiff' =>
        DocumentKind.image,
      'pdf' => DocumentKind.pdf,
      'txt' || 'md' || 'csv' || 'log' => DocumentKind.text,
      'docx' => DocumentKind.word,
      'xlsx' => DocumentKind.excel,
      _ => DocumentKind.other,
    };
  }
}
