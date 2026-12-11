import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/office_content.dart';
import 'office_image_widget.dart';
import '../models/print_document.dart';
import '../models/print_settings.dart';
import 'office_parser.dart';

/// 文档 -> PDF -> 系统打印栈。
///
/// 打印链路基于 `printing` 插件：
/// - iOS 使用 AirPrint（UIPrintInteractionController）
/// - Android 使用系统 Print Framework（IPP / Mopria 打印服务）
/// 去掉题号分隔符（如「1． 」「2. 」「3、」）后面的空格。
///
/// pdf 的 CJK 断行会把「数字 + 标点 + 空格」当成一个不可断的短行，
/// 导致题号独占一行、正文被挤到下一行。去掉这个空格后题号与正文同行，
/// 且全角标点本身自带间距，视觉上仍然清晰。只处理段落开头，不影响正文空格。
String normalizeNumberPrefix(String text) =>
    text.replaceFirstMapped(RegExp(r'^(\s*\d+\s*[．.、])\s+'), (m) => m.group(1)!);

class PrintService {
  static Future<pw.Font?>? _cjkFontFuture;

  final OfficeParser _office = const OfficeParser();

  Future<PrintingInfo> capabilities() => Printing.info();

  /// 把文档渲染成可打印的 PDF。
  Future<Uint8List> buildPdf(
    PrintDocument document,
    PrintSettings settings,
  ) async {
    switch (document.kind) {
      case DocumentKind.pdf:
        return File(document.path).readAsBytes();
      case DocumentKind.text:
        return _buildTextPdf(document, settings);
      case DocumentKind.word:
        return _buildWordPdf(document, settings);
      case DocumentKind.excel:
        return _buildExcelPdf(document, settings);
      case DocumentKind.image:
      case DocumentKind.other:
        return _buildImagePdf(document, settings);
    }
  }

  /// 文档无法在应用内转换时的原因说明。
  ///
  /// .docx/.xlsx 由内置 OfficeParser 直接渲染，始终可打印；
  /// 旧版二进制 .doc/.xls/.ppt/.pptx 依赖 LibreOffice 离线转换，失败时提示。
  String? unsupportedReason(PrintDocument document) {
    final lower = document.name.toLowerCase();
    if (lower.endsWith('.doc') ||
        lower.endsWith('.xls') ||
        lower.endsWith('.ppt') ||
        lower.endsWith('.pptx')) {
      return '该 Office 文件未能自动转换，请确认文件未加密或已损坏后重试。';
    }
    if (document.kind == DocumentKind.other) {
      return '暂不支持该文件格式，请转换为 PDF 或图片后打印。';
    }
    return null;
  }

  Future<Uint8List> _buildImagePdf(
    PrintDocument document,
    PrintSettings settings,
  ) async {
    final raw = await File(document.path).readAsBytes();
    pw.MemoryImage? image;

    try {
      final decoded = img.decodeImage(raw);
      if (decoded != null) {
        final processed = settings.colorMode == ColorMode.grayscale
            ? img.grayscale(decoded)
            : decoded;
        image = pw.MemoryImage(
          Uint8List.fromList(img.encodeJpg(processed, quality: 92)),
        );
      } else {
        image = pw.MemoryImage(raw);
      }
    } catch (_) {
      image = null;
    }

    final theme = await _cjkTheme();
    final pdf = pw.Document(compress: true);

    pdf.addPage(
      pw.Page(
        pageFormat: settings.pageFormat,
        theme: theme,
        margin: pw.EdgeInsets.only(
          left: settings.marginLeftMm * PdfPageFormat.mm,
          top: settings.marginTopMm * PdfPageFormat.mm,
          right: settings.marginRightMm * PdfPageFormat.mm,
          bottom: settings.marginBottomMm * PdfPageFormat.mm,
        ),
        build: (context) {
          if (image == null) {
            return pw.Center(child: pw.Text('无法解析该文件格式，请尝试转换为 PDF 或图片后再打印。'));
          }
          final fit = switch (settings.scaleMode) {
            ScaleMode.fit => pw.BoxFit.contain,
            ScaleMode.fill => pw.BoxFit.cover,
            ScaleMode.actual => pw.BoxFit.none,
          };
          return pw.Center(child: pw.Image(image, fit: fit));
        },
      ),
    );

    return pdf.save();
  }

  Future<Uint8List> _buildTextPdf(
    PrintDocument document,
    PrintSettings settings,
  ) async {
    final content = await File(document.path).readAsString();
    return _renderBlocks(
      settings: settings,
      blocks: [
        for (final line in content.split('\n'))
          OfficeParagraphBlock(OfficeParagraph(spans: [OfficeSpan(line)])),
      ],
      title: document.name,
    );
  }

  // ------------------------------------------------------------------ Word

  Future<Uint8List> _buildWordPdf(
    PrintDocument document,
    PrintSettings settings,
  ) async {
    final bytes = await File(document.path).readAsBytes();
    final content = _office.parseWord(bytes);
    if (content.isEmpty) {
      throw const FormatException('Word 文档中没有可打印的文本内容');
    }
    return _renderBlocks(
      settings: settings,
      blocks: content.blocks,
      title: content.title ?? document.name,
      showPageNumber: true,
    );
  }

  // ----------------------------------------------------------------- Excel

  Future<Uint8List> _buildExcelPdf(
    PrintDocument document,
    PrintSettings settings,
  ) async {
    final bytes = await File(document.path).readAsBytes();
    final workbook = _office.parseWorkbook(bytes);
    if (workbook.isEmpty) {
      throw const FormatException('Excel 文件中没有可打印的单元格内容');
    }

    // 表格通常更宽：列数较多时默认按横向输出，列数少时尊重用户设置。
    final columns = workbook.sheets.fold<int>(
      0,
      (max, sheet) => sheet.columnCount > max ? sheet.columnCount : max,
    );
    final effective =
        settings.orientation == PageOrientation.portrait && columns > 6
        ? settings.copyWith(orientation: PageOrientation.landscape)
        : settings;

    final theme = await _cjkTheme();
    final pdf = pw.Document(compress: true);
    final margin = pw.EdgeInsets.fromLTRB(
      (effective.marginLeftMm + 2) * PdfPageFormat.mm,
      effective.marginTopMm * PdfPageFormat.mm,
      (effective.marginRightMm + 2) * PdfPageFormat.mm,
      effective.marginBottomMm * PdfPageFormat.mm,
    );

    for (final sheet in workbook.sheets) {
      if (sheet.isEmpty) continue;
      pdf.addPage(
        pw.MultiPage(
          pageFormat: effective.pageFormat,
          theme: theme,
          margin: margin,
          header: (context) => pw.Container(
            alignment: pw.Alignment.centerRight,
            margin: const pw.EdgeInsets.only(bottom: 6),
            child: pw.Text(
              '工作表：${sheet.name}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
          ),
          build: (context) => [
            pw.Text(
              sheet.name,
              style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 8),
            _sheetTable(sheet),
            if (sheet.truncated)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 8),
                child: pw.Text(
                  '内容较多，已截断显示；完整数据请使用原始 Excel 文件。',
                  style: const pw.TextStyle(
                    fontSize: 8,
                    color: PdfColors.grey700,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return pdf.save();
  }

  pw.Widget _sheetTable(SheetContent sheet) {
    final columnCount = sheet.columnCount;
    final fontSize = columnCount > 12
        ? 6.0
        : columnCount > 8
        ? 7.0
        : 8.0;

    List<String> normalize(List<String> row) => [
      for (var i = 0; i < columnCount; i++)
        i < row.length && row[i].isNotEmpty ? row[i] : ' ',
    ];

    final usesHeader = sheet.rows.length > 1;
    final header = usesHeader ? normalize(sheet.rows.first) : null;
    final body = usesHeader ? sheet.rows.skip(1) : sheet.rows;

    return pw.TableHelper.fromTextArray(
      headers: header,
      data: [for (final row in body) normalize(row)],
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
      headerDecoration: usesHeader
          ? const pw.BoxDecoration(color: PdfColors.grey300)
          : null,
      headerStyle: pw.TextStyle(
        fontSize: fontSize,
        fontWeight: pw.FontWeight.bold,
      ),
      cellStyle: pw.TextStyle(fontSize: fontSize),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2.5),
      headerPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
      cellAlignment: pw.Alignment.centerLeft,
      headerAlignment: pw.Alignment.centerLeft,
      columnWidths: _columnWidths(sheet, columnCount),
    );
  }

  /// 按各列内容长度分配宽度，避免长文本把短列挤成一条线。
  Map<int, pw.TableColumnWidth> _columnWidths(
    SheetContent sheet,
    int columnCount,
  ) {
    final weights = List<double>.filled(columnCount, 0);
    for (final row in sheet.rows) {
      for (var i = 0; i < columnCount && i < row.length; i++) {
        // 中文字符按 2 个宽度估算。
        final length = row[i].runes.fold<int>(
          0,
          (sum, rune) => sum + (rune > 0x2E80 ? 2 : 1),
        );
        if (length > weights[i]) weights[i] = length.toDouble();
      }
    }

    // 限制单列权重，保证窄列不会被压到不可读。
    final clamped = [for (final weight in weights) weight.clamp(3.0, 24.0)];
    final total = clamped.fold<double>(0, (sum, value) => sum + value);

    return {
      for (var i = 0; i < columnCount; i++)
        i: pw.FlexColumnWidth(
          total == 0 ? 1 : (clamped[i] / total) * columnCount,
        ),
    };
  }

  // ------------------------------------------------------------ 通用渲染

  Future<Uint8List> _renderBlocks({
    required PrintSettings settings,
    required List<OfficeBlock> blocks,
    String? title,
    bool showPageNumber = false,
  }) async {
    final theme = await _cjkTheme();
    final pdf = pw.Document(compress: true, title: title);
    final mathFont = pw.Font.ttf(
      await rootBundle.load('assets/fonts/DejaVuMathTeXGyre.ttf'),
    );
    final margin = pw.EdgeInsets.fromLTRB(
      settings.marginLeftMm * PdfPageFormat.mm,
      settings.marginTopMm * PdfPageFormat.mm,
      settings.marginRightMm * PdfPageFormat.mm,
      settings.marginBottomMm * PdfPageFormat.mm,
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: settings.pageFormat,
        theme: theme,
        margin: margin,
        footer: showPageNumber
            ? (context) => pw.Container(
                alignment: pw.Alignment.center,
                padding: const pw.EdgeInsets.only(top: 4),
                child: pw.Text(
                  '第 ${context.pageNumber} 页',
                  style: const pw.TextStyle(fontSize: 10.5, color: PdfColors.grey700),
                ),
              )
            : null,
        build: (context) {
          final widgets = <pw.Widget>[];
          var number = 0;
          for (final block in blocks) {
            switch (block) {
              case OfficeParagraphBlock(:final paragraph):
                number = paragraph.numbered ? number + 1 : 0;
                final widget = _paragraphWidget(
                  paragraph,
                  mathFont: mathFont,
                  number: paragraph.numbered ? number : null,
                );
                if (widget != null) widgets.add(widget);
              case OfficeTableBlock(:final table):
                widgets.add(_wordTable(table, mathFont));
                widgets.add(pw.SizedBox(height: 10));
            }
          }
          if (widgets.isEmpty) {
            widgets.add(pw.Text('文档中没有可打印的内容。'));
          }
          return widgets;
        },
      ),
    );

    return pdf.save();
  }

  pw.Widget? _paragraphWidget(
    OfficeParagraph paragraph, {
    int? number,
    required pw.Font mathFont,
  }) {
    if (paragraph.isBlank) return pw.SizedBox(height: 6);

    final baseSize = switch (paragraph.style) {
      OfficeParagraphStyle.title => 24.0,
      OfficeParagraphStyle.heading1 => 18.0,
      OfficeParagraphStyle.heading2 => 15.0,
      OfficeParagraphStyle.heading3 => 13.0,
      OfficeParagraphStyle.normal => 11.0,
    };
    final bold = paragraph.style != OfficeParagraphStyle.normal;

    final spans = <pw.InlineSpan>[];
    if (paragraph.bullet) {
      spans.add(
        pw.TextSpan(
          text: '•\u00A0\u00A0',
          style: pw.TextStyle(fontSize: baseSize),
        ),
      );
    } else if (paragraph.numbered) {
      // 编号列表按连续段落递增，和 Word 中看到的序号一致。
      // 用不换行空格，确保序号和标题文字始终在同一行。
      spans.add(
        pw.TextSpan(
          text: '${number ?? 1}.\u00A0\u00A0',
          style: pw.TextStyle(fontSize: baseSize),
        ),
      );
    }

    // 将样式相同的连续文本 span 合并成一个 TextSpan。
    // pdf 的断行器会在 TextSpan 边界处应用 CJK 标点规则：例如题号「1」和正文
    // 「． 印尼…」是两个 span，正文以全角句号开头，断行器会把整段推到下一行，
    // 导致题号独占一行。合并后它们成为连续文本，排版恢复正常。
    String? pendingText;
    double? pendingSize;
    bool? pendingBold;
    pw.FontStyle? pendingFontStyle;
    pw.TextDecoration? pendingDecoration;
    void flushPending() {
      if (pendingText == null) return;
      spans.add(
        pw.TextSpan(
          text: normalizeNumberPrefix(pendingText!),
          style: pw.TextStyle(
            fontSize: pendingSize,
            fontWeight: pendingBold == true ? pw.FontWeight.bold : null,
            fontStyle: pendingFontStyle,
            decoration: pendingDecoration,
          ),
        ),
      );
      pendingText = null;
      pendingSize = null;
      pendingBold = null;
      pendingFontStyle = null;
      pendingDecoration = null;
    }

    for (final span in paragraph.spans) {
      if (span.image case final image?) {
        flushPending();
        spans.add(
          pw.WidgetSpan(
            child: pw.Builder(
              builder: (context) => officeImageWidget(
                image,
                mathFont,
                pw.Theme.of(context).defaultTextStyle.font!,
              ),
            ),
            baseline: image.baseline,
          ),
        );
        continue;
      }
      final size = span.fontSize ?? baseSize;
      final isBold = bold || span.bold;
      final fontStyle = span.italic ? pw.FontStyle.italic : null;
      final decoration = span.underline ? pw.TextDecoration.underline : null;
      if (pendingText != null &&
          size == pendingSize &&
          isBold == pendingBold &&
          fontStyle == pendingFontStyle &&
          decoration == pendingDecoration) {
        pendingText = '$pendingText${span.text}';
      } else {
        flushPending();
        pendingText = span.text;
        pendingSize = size;
        pendingBold = isBold;
        pendingFontStyle = fontStyle;
        pendingDecoration = decoration;
      }
    }
    flushPending();

    final alignment = switch (paragraph.alignment) {
      OfficeAlignment.center => pw.TextAlign.center,
      OfficeAlignment.right => pw.TextAlign.right,
      OfficeAlignment.justify => pw.TextAlign.justify,
      OfficeAlignment.left => pw.TextAlign.left,
    };

    // 左缩进取「首行位置」= left - hanging：
    // 题干（left=18, hanging=18）→ 0，序号顶格；
    // 选项（left=18, hanging=0）→ 18pt，整体缩进。这与原文视觉一致。
    final firstLineIndent =
        (paragraph.leftIndentPt - paragraph.hangingIndentPt).clamp(0, 200).toDouble();

    return pw.Padding(
      padding: pw.EdgeInsets.only(
        left: firstLineIndent + (paragraph.bullet || paragraph.numbered ? 14 : 0),
        bottom: paragraph.style == OfficeParagraphStyle.normal ? 4 : 8,
        top: paragraph.style == OfficeParagraphStyle.normal ? 0 : 6,
      ),
      // RichText 默认按内容宽度布局，textAlign 不会生效；撑满宽度后
      // 居中/右对齐才会真正起作用（例如文档的主标题是居中的）。
      child: pw.SizedBox(
        width: double.infinity,
        child: pw.RichText(
          textAlign: alignment,
          text: pw.TextSpan(children: spans),
        ),
      ),
    );
  }

  pw.Widget _wordTable(OfficeTable table, pw.Font mathFont) {
    final columnCount = table.columnCount;
    if (columnCount == 0) return pw.SizedBox();

    final rows = table.paragraphs;
    if (rows != null &&
        rows.any(
          (row) => row.any(
            (cell) => cell.any((p) => p.spans.any((s) => s.image != null)),
          ),
        )) {
      return pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
        children: [
          for (final row in rows)
            pw.TableRow(
              children: [
                for (var i = 0; i < columnCount; i++)
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        if (i < row.length)
                          for (final paragraph in row[i])
                            _paragraphWidget(paragraph, mathFont: mathFont) ??
                                pw.SizedBox(),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      );
    }

    final fontSize = columnCount > 8 ? 7.0 : 8.5;
    final header = table.rows.first;
    final body = table.rows.skip(1).toList();

    List<String> normalize(List<String?> row) => [
      for (var i = 0; i < columnCount; i++)
        i < row.length && (row[i] ?? '').isNotEmpty ? row[i]! : ' ',
    ];

    final weights = List<double>.filled(columnCount, 0);
    for (final row in table.rows) {
      for (var i = 0; i < columnCount && i < row.length; i++) {
        final length = (row[i] ?? '').runes.fold<int>(
          0,
          (sum, rune) => sum + (rune > 0x2E80 ? 2 : 1),
        );
        if (length > weights[i]) weights[i] = length.toDouble();
      }
    }
    final clamped = [for (final weight in weights) weight.clamp(3.0, 30.0)];
    final total = clamped.fold<double>(0, (sum, value) => sum + value);

    return pw.TableHelper.fromTextArray(
      headers: table.headerRow ? normalize(header) : null,
      data: [
        if (!table.headerRow) normalize(header),
        for (final row in body) normalize(row),
      ],
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
      headerDecoration: table.headerRow
          ? const pw.BoxDecoration(color: PdfColors.grey300)
          : null,
      headerStyle: pw.TextStyle(
        fontSize: fontSize,
        fontWeight: pw.FontWeight.bold,
      ),
      cellStyle: pw.TextStyle(fontSize: fontSize),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2.5),
      headerPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
      cellAlignment: pw.Alignment.centerLeft,
      headerAlignment: pw.Alignment.centerLeft,
      columnWidths: {
        for (var i = 0; i < columnCount; i++)
          i: pw.FlexColumnWidth(
            total == 0 ? 1 : (clamped[i] / total) * columnCount,
          ),
      },
    );
  }

  /// 生成一张测试页，用于验证打印机是否可用。
  Future<Uint8List> buildTestPdf(PrintSettings settings) async {
    final theme = await _cjkTheme();
    final pdf = pw.Document(compress: true);
    final now = DateTime.now();

    pdf.addPage(
      pw.Page(
        pageFormat: settings.pageFormat,
        theme: theme,
        margin: pw.EdgeInsets.all(16 * PdfPageFormat.mm),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              '打印测试页',
              style: pw.TextStyle(fontSize: 26, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 8),
            pw.Text('如果你能看到这一页，说明打印机连接正常。'),
            pw.Divider(height: 24),
            pw.Text('时间：$now'),
            pw.Text('纸张：${settings.paperLabel}'),
            pw.Text('方向：${settings.orientationLabel}'),
            pw.Text('颜色：${settings.colorLabel}'),
            pw.SizedBox(height: 16),
            pw.Text('由「三色打印」生成'),
          ],
        ),
      ),
    );

    return pdf.save();
  }

  /// 打开系统打印对话框并发送任务。
  ///
  /// 传入 [printer] 且 [direct] 为 true 时，在支持直连打印的平台
  /// （目前主要是 iOS）上跳过系统对话框直接打印。
  ///
  /// [onlyPages] 为 1 基页码白名单（手动双面时只打奇数页或偶数页），
  /// 传 null 表示按完整设置打印。
  Future<bool> print({
    required PrintDocument document,
    required PrintSettings settings,
    Printer? printer,
    bool direct = false,
    List<int>? onlyPages,
  }) async {
    var bytes = await buildPdf(document, settings);
    if (onlyPages != null) {
      bytes = await selectPages(bytes, onlyPages);
    }

    final name = onlyPages == null
        ? document.name
        : '${document.name}（第 ${onlyPages.join('、')} 页）';

    if (direct && printer != null) {
      return await Printing.directPrintPdf(
        printer: printer,
        name: name,
        format: settings.pageFormat,
        dynamicLayout: false,
        onLayout: (_) => bytes,
      );
    }

    return Printing.layoutPdf(
      name: name,
      format: settings.pageFormat,
      dynamicLayout: false,
      onLayout: (_) => bytes,
    );
  }

  /// 从 PDF 中挑出指定页（1 基）重新合成一份 PDF。
  ///
  /// 用原生栅格化成图片再排版，避免自己改 PDF 页面树；中文由原生渲染，不会缺字。
  /// 输出页尺寸沿用原始纸张，手动双面翻面后能对齐。
  Future<Uint8List> selectPages(Uint8List pdf, List<int> pages) async {
    final zeroBased = pages.map((page) => page - 1).where((page) => page >= 0).toList();
    if (zeroBased.isEmpty) return pdf;
    final theme = await _cjkTheme();
    final output = pw.Document(compress: true);
    await for (final raster in Printing.raster(pdf, pages: zeroBased, dpi: 200)) {
      final image = pw.MemoryImage(await raster.toPng());
      final width = raster.width / 200 * 72.0;
      final height = raster.height / 200 * 72.0;
      output.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(width, height),
          theme: theme,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(image, width: width, height: height),
        ),
      );
    }
    return output.save();
  }

  Future<bool> printTest({
    required PrintSettings settings,
    Printer? printer,
    bool direct = false,
  }) async {
    final bytes = await buildTestPdf(settings);

    if (direct && printer != null) {
      return await Printing.directPrintPdf(
        printer: printer,
        name: '打印测试页',
        format: settings.pageFormat,
        dynamicLayout: false,
        onLayout: (_) => bytes,
      );
    }

    return Printing.layoutPdf(
      name: '打印测试页',
      format: settings.pageFormat,
      dynamicLayout: false,
      onLayout: (_) => bytes,
    );
  }

  Future<bool> share({
    required PrintDocument document,
    required PrintSettings settings,
  }) async {
    final bytes = await buildPdf(document, settings);
    final dot = document.name.lastIndexOf('.');
    final base = dot > 0 ? document.name.substring(0, dot) : document.name;
    return Printing.sharePdf(bytes: bytes, filename: '$base.pdf');
  }

  Future<pw.ThemeData?> _cjkTheme() async {
    final font = await _cjkFont();
    if (font == null) return null;
    return pw.ThemeData.withFont(
      base: font,
      bold: font,
      italic: font,
      boldItalic: font,
    );
  }

  Future<pw.Font?> _cjkFont() {
    final cached = _cjkFontFuture;
    if (cached != null) return cached;
    final future = _loadFont();
    _cjkFontFuture = future;
    return future;
  }

  Future<pw.Font?> _loadFont() async {
    try {
      final data = await rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf');
      return pw.TtfFont(data);
    } catch (_) {
      // 内置字体加载失败时退回在线字体，仍不可用则使用默认字体。
      try {
        return await PdfGoogleFonts.notoSansSCRegular();
      } catch (_) {
        return null;
      }
    }
  }
}
