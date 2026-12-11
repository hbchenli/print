/// 从 Word / Excel 解析出的、与渲染无关的中间结构。
library;

import 'dart:typed_data';

/// 一段行内文本及其样式。
class OfficeSpan {
  const OfficeSpan(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.fontSize,
    this.image,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool underline;

  /// 字号（磅）。为 null 时使用默认字号。
  final double? fontSize;

  final OfficeImage? image;
}

/// Word 中的行内图片（包括 MathType 的公式预览图）。尺寸单位为磅。
class OfficeImage {
  const OfficeImage(
    this.bytes, {
    required this.width,
    required this.height,
    required this.isWmf,
    this.baseline = 0,
  });

  final Uint8List bytes;
  final double width, height, baseline;
  final bool isWmf;
}

/// 段落级别。
enum OfficeParagraphStyle { normal, heading1, heading2, heading3, title }

/// 段落对齐方式。
enum OfficeAlignment { left, center, right, justify }

/// 一个段落。
class OfficeParagraph {
  OfficeParagraph({
    required this.spans,
    this.style = OfficeParagraphStyle.normal,
    this.bullet = false,
    this.numbered = false,
    this.alignment = OfficeAlignment.left,
    this.leftIndentPt = 0,
    this.hangingIndentPt = 0,
  });

  final List<OfficeSpan> spans;
  final OfficeParagraphStyle style;
  final bool bullet;
  final bool numbered;
  final OfficeAlignment alignment;

  /// 段落左缩进（磅），来自 w:ind 的 w:left（twips，1/1440 英寸）。
  final double leftIndentPt;

  /// 首行悬挂缩进（磅），来自 w:ind 的 w:hanging；首行比后续行靠左这个量。
  final double hangingIndentPt;

  String get plainText => spans.map((span) => span.text).join();

  bool get isBlank =>
      plainText.trim().isEmpty && spans.every((s) => s.image == null);
}

/// 一张表。
class OfficeTable {
  OfficeTable({required this.rows, this.headerRow = true, this.paragraphs});

  /// Word 单元格的富文本，保留行内公式；rows 继续用于纯文本/Excel。
  final List<List<List<OfficeParagraph>>>? paragraphs;

  /// 行 × 列，空单元格为 null 或空串。
  final List<List<String?>> rows;
  final bool headerRow;

  int get columnCount =>
      rows.fold(0, (max, row) => row.length > max ? row.length : max);
}

/// 文档的一个内容块。
sealed class OfficeBlock {
  const OfficeBlock();
}

class OfficeParagraphBlock extends OfficeBlock {
  const OfficeParagraphBlock(this.paragraph);

  final OfficeParagraph paragraph;
}

class OfficeTableBlock extends OfficeBlock {
  const OfficeTableBlock(this.table);

  final OfficeTable table;
}

/// Word 文档解析结果。
class WordContent {
  const WordContent({required this.blocks, this.title});

  final List<OfficeBlock> blocks;
  final String? title;

  bool get isEmpty => blocks.isEmpty;
}

/// 一个工作表。
class SheetContent {
  const SheetContent({
    required this.name,
    required this.rows,
    this.truncated = false,
  });

  final String name;
  final List<List<String>> rows;

  /// 是否因为行列过多而被截断。
  final bool truncated;

  int get columnCount =>
      rows.fold(0, (max, row) => row.length > max ? row.length : max);

  bool get isEmpty => rows.isEmpty || columnCount == 0;
}

/// Excel 工作簿解析结果。
class WorkbookContent {
  const WorkbookContent({required this.sheets});

  final List<SheetContent> sheets;

  bool get isEmpty => sheets.every((sheet) => sheet.isEmpty);
}
