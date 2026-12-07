import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models/office_content.dart';

/// 解析 Office Open XML（.docx / .xlsx）。
///
/// 只读取排版所需的文字、表格、单元格，不追求完全还原 Office 版式；
/// 目标是让文档内容可以稳定地打印出来。
class OfficeParser {
  const OfficeParser();

  // ---------------------------------------------------------------- Word

  /// 解析 .docx。
  WordContent parseWord(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes, verify: false);
    final documentXml = _readText(archive, 'word/document.xml');
    if (documentXml == null) {
      throw const FormatException('不是有效的 Word 文档（缺少 word/document.xml）');
    }

    final document = XmlDocument.parse(documentXml);
    final body = document.findAllElements('w:body').firstOrNull ??
        document.rootElement;
    final blocks = <OfficeBlock>[];

    for (final node in body.childElements) {
      if (node.localName == 'p') {
        final paragraph = _parseParagraph(node);
        if (!paragraph.isBlank) {
          blocks.add(OfficeParagraphBlock(paragraph));
        }
      } else if (node.localName == 'tbl') {
        final table = _parseTable(node);
        if (table.rows.isNotEmpty) blocks.add(OfficeTableBlock(table));
      }
    }

    return WordContent(blocks: blocks, title: _readCoreTitle(archive));
  }

  OfficeParagraph _parseParagraph(XmlElement element) {
    final styleId = _paragraphStyleId(element);
    final style = _styleFromId(styleId);
    final isList = element.findAllElements('w:numPr').isNotEmpty;
    final numId =
        element.findAllElements('w:numId').firstOrNull?.getAttribute('w:val');
    final numbered = isList && numId != '0';

    final spans = <OfficeSpan>[];

    void addSpan(String text) {
      if (text.isEmpty) return;
      spans.add(OfficeSpan(text));
    }

    /// 处理一个 w:r（run），其样式只作用于自身。
    void visitRun(XmlElement run) {
      final props = run.getElement('w:rPr');
      final bold = props?.getElement('w:b') != null &&
          props?.getElement('w:b')?.getAttribute('w:val') != '0';
      final italic = props?.getElement('w:i') != null &&
          props?.getElement('w:i')?.getAttribute('w:val') != '0';
      final underlineElement = props?.getElement('w:u');
      final underline = underlineElement != null &&
          (underlineElement.getAttribute('w:val') ?? 'single') != 'none';
      final sizeRaw = props?.getElement('w:sz')?.getAttribute('w:val');
      final fontSize = sizeRaw == null ? null : double.tryParse(sizeRaw)?.div(2);

      final buffer = StringBuffer();
      void flush() {
        if (buffer.isEmpty) return;
        spans.add(
          OfficeSpan(
            buffer.toString(),
            bold: bold,
            italic: italic,
            underline: underline,
            fontSize: fontSize,
          ),
        );
        buffer.clear();
      }

      for (final child in run.children) {
        if (child is! XmlElement) continue;
        switch (child.localName) {
          case 't':
            buffer.write(child.innerText);
          case 'tab':
            buffer.write('    ');
          case 'br':
          case 'cr':
            buffer.write('\n');
          case 'noBreakHyphen':
            buffer.write('-');
          default:
            break;
        }
      }
      flush();
    }

    /// 遍历段落，展开超链接、域等容器。
    void visit(XmlNode node) {
      for (final child in node.children) {
        if (child is! XmlElement) continue;
        switch (child.localName) {
          case 'r':
            visitRun(child);
          case 'hyperlink':
          case 'smartTag':
          case 'ins':
          case 'sdt':
          case 'sdtContent':
          case 'fldSimple':
            visit(child);
          case 'del':
            break;
          default:
            break;
        }
      }
    }

    visit(element);
    if (spans.isEmpty) addSpan(element.findAllElements('w:t').map((e) => e.innerText).join());

    return OfficeParagraph(
      spans: spans,
      style: style,
      bullet: isList && !numbered,
      numbered: numbered,
    );
  }

  OfficeParagraphStyle _styleFromId(String? styleId) {
    final id = styleId?.toLowerCase() ?? '';
    if (id.contains('title') && !id.contains('subtitle')) {
      return OfficeParagraphStyle.title;
    }
    if (id.contains('heading1') || id == '1') {
      return OfficeParagraphStyle.heading1;
    }
    if (id.contains('heading2') || id == '2') {
      return OfficeParagraphStyle.heading2;
    }
    if (id.contains('heading3') || id == '3') {
      return OfficeParagraphStyle.heading3;
    }
    if (id.startsWith('heading') || id.startsWith('berschrift')) {
      return OfficeParagraphStyle.heading2;
    }
    return OfficeParagraphStyle.normal;
  }

  String? _paragraphStyleId(XmlElement paragraph) {
    final props = paragraph.getElement('w:pPr');
    final style = props?.getElement('w:pStyle');
    return style?.getAttribute('w:val');
  }

  OfficeTable _parseTable(XmlElement element) {
    final rows = <List<String?>>[];
    for (final row in element.findAllElements('w:tr')) {
      final cells = <String?>[];
      for (final cell in row.childElements.where((e) => e.localName == 'tc')) {
        final buffer = StringBuffer();
        for (final p in cell.findAllElements('w:p')) {
          if (buffer.isNotEmpty) buffer.write('\n');
          for (final t in p.findAllElements('w:t')) {
            buffer.write(t.innerText);
          }
        }
        cells.add(buffer.toString().trim());
      }
      if (cells.isNotEmpty) rows.add(cells);
    }
    return OfficeTable(rows: rows);
  }

  String? _readCoreTitle(Archive archive) {
    final core = _readText(archive, 'docProps/core.xml');
    if (core == null) return null;
    try {
      final doc = XmlDocument.parse(core);
      final title = doc
          .findAllElements('dc:title')
          .firstOrNull
          ?.innerText
          .trim();
      return (title == null || title.isEmpty) ? null : title;
    } catch (_) {
      return null;
    }
  }

  // --------------------------------------------------------------- Excel

  /// 解析 .xlsx。
  WorkbookContent parseWorkbook(
    Uint8List bytes, {
    int maxRows = 400,
    int maxColumns = 26,
  }) {
    final archive = ZipDecoder().decodeBytes(bytes, verify: false);
    final sharedStrings = _readSharedStrings(archive);
    final dateStyles = _readDateStyles(archive);
    final workbookXml = _readText(archive, 'xl/workbook.xml');
    if (workbookXml == null) {
      throw const FormatException('不是有效的 Excel 文件（缺少 xl/workbook.xml）');
    }

    final workbook = XmlDocument.parse(workbookXml);
    final relationships = _readRelationships(archive);
    final sheets = <SheetContent>[];

    for (final sheet in workbook.findAllElements('sheet')) {
      final name = sheet.getAttribute('name') ?? '工作表';
      final relationId =
          sheet.getAttribute('r:id') ?? sheet.getAttribute('id');
      final target = relationships[relationId];
      if (target == null) continue;

      final path = target.startsWith('/')
          ? target.substring(1)
          : 'xl/$target';
      final xml = _readText(archive, path);
      if (xml == null) continue;

      final parsed = _parseSheet(
        xml,
        sharedStrings,
        dateStyles,
        maxRows: maxRows,
        maxColumns: maxColumns,
      );
      if (parsed.rows.isEmpty) continue;
      sheets.add(
        SheetContent(
          name: name,
          rows: parsed.rows,
          truncated: parsed.truncated,
        ),
      );
    }

    return WorkbookContent(sheets: sheets);
  }

  ({List<List<String>> rows, bool truncated}) _parseSheet(
    String xml,
    List<String> sharedStrings,
    Set<int> dateStyles, {
    required int maxRows,
    required int maxColumns,
  }) {
    final document = XmlDocument.parse(xml);
    final rows = <List<String>>[];
    var truncated = false;

    for (final row in document.findAllElements('row')) {
      if (rows.length >= maxRows) {
        truncated = true;
        break;
      }
      final values = <String>[];
      var nextColumn = 0;
      for (final cell in row.childElements.where((e) => e.localName == 'c')) {
        final reference = cell.getAttribute('r');
        final columnIndex =
            reference == null ? nextColumn : _columnIndex(reference);
        if (columnIndex >= maxColumns) {
          truncated = true;
          continue;
        }
        while (values.length < columnIndex) {
          values.add('');
        }
        values.add(_cellValue(cell, sharedStrings, dateStyles));
        nextColumn = columnIndex + 1;
      }
      while (values.isNotEmpty && values.last.trim().isEmpty) {
        values.removeLast();
      }
      rows.add(values);
    }

    while (rows.isNotEmpty && rows.last.every((value) => value.trim().isEmpty)) {
      rows.removeLast();
    }

    return (rows: rows, truncated: truncated);
  }

  String _cellValue(
    XmlElement cell,
    List<String> sharedStrings,
    Set<int> dateStyles,
  ) {
    final type = cell.getAttribute('t');
    if (type == 'inlineStr') {
      return _textOf(cell);
    }

    final raw = cell.getElement('v')?.innerText.trim() ?? '';
    if (type == 's') {
      final index = int.tryParse(raw);
      if (index != null && index >= 0 && index < sharedStrings.length) {
        return sharedStrings[index];
      }
      return '';
    }
    if (type == 'b') return raw == '1' ? 'TRUE' : 'FALSE';
    if (raw.isEmpty) return '';

    final number = double.tryParse(raw);
    if (number == null) return raw;

    final styleIndex = int.tryParse(cell.getAttribute('s') ?? '') ?? 0;
    if (dateStyles.contains(styleIndex)) {
      final formatted = _formatSerialDate(number);
      if (formatted != null) return formatted;
    }

    if (number == number.roundToDouble() && number.abs() < 1e15) {
      return number.toInt().toString();
    }
    return raw;
  }

  /// 把 Excel 序列号（1899-12-30 起算）转成日期文本。
  String? _formatSerialDate(double serial) {
    if (serial <= 0 || serial > 2958465) return null; // 9999-12-31
    // 小于 1 的序列号只是时间，Excel 也只显示时分。
    if (serial < 1) {
      final seconds = (serial * 86400).round();
      final hh = (seconds ~/ 3600).toString().padLeft(2, '0');
      final mm = ((seconds % 3600) ~/ 60).toString().padLeft(2, '0');
      return '$hh:$mm';
    }
    // Excel 的 1900 闰年 bug：序列号 <60 时基准日要比 61+ 早一天。
    final base = serial < 60 ? DateTime(1899, 12, 31) : DateTime(1899, 12, 30);
    final days = serial.floor();
    final seconds = ((serial - days) * 86400).round();
    final date = base.add(Duration(days: days, seconds: seconds));
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    if (seconds == 0) return '$y-$m-$d';
    final hh = date.hour.toString().padLeft(2, '0');
    final mm = date.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  /// 找出使用了日期/时间格式的单元格样式索引。
  Set<int> _readDateStyles(Archive archive) {
    final xml = _readText(archive, 'xl/styles.xml');
    if (xml == null) return const {};
    try {
      final document = XmlDocument.parse(xml);

      final custom = <int, String>{};
      for (final node in document.findAllElements('numFmt')) {
        final id = int.tryParse(node.getAttribute('numFmtId') ?? '');
        final code = node.getAttribute('formatCode');
        if (id != null && code != null) custom[id] = code;
      }

      final result = <int>{};
      final cellXfs = document
          .findAllElements('cellXfs')
          .firstOrNull
          ?.findAllElements('xf');
      if (cellXfs == null) return result;

      var index = 0;
      for (final xf in cellXfs) {
        final numFmtId = int.tryParse(xf.getAttribute('numFmtId') ?? '') ?? 0;
        final code = custom[numFmtId];
        final isDate = code == null
            ? _builtinDateFormats.contains(numFmtId)
            : _looksLikeDateFormat(code);
        if (isDate) result.add(index);
        index++;
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  /// Excel 内置的日期 / 时间格式编号。
  static const Set<int> _builtinDateFormats = {
    14, 15, 16, 17, 18, 19, 20, 21, 22,
    27, 28, 29, 30, 31, 32, 33, 34, 35, 36,
    45, 46, 47,
    50, 51, 52, 53, 54, 55, 56, 57, 58,
  };

  /// 粗略判断自定义格式是否是日期/时间：
  /// 去掉引号字面量、`\x` 转义、`_x`/`*x` 占位和 `[...]` 区域标记后，
  /// 只要还含有 y/d/h/s 就当作日期时间格式。
  bool _looksLikeDateFormat(String code) {
    final buffer = StringBuffer();
    var inQuote = false;
    for (var i = 0; i < code.length; i++) {
      final char = code[i];
      if (char == '"') {
        inQuote = !inQuote;
        continue;
      }
      if (inQuote) continue;
      if (char == '\\' || char == '_' || char == '*') {
        i++; // 跳过被转义/占位的下一个字符
        continue;
      }
      if (char == '[') {
        final end = code.indexOf(']', i);
        if (end > i) {
          // [h]、[m]、[s] 表示累计时间，本身即为时间格式。
          final inner = code.substring(i + 1, end).toLowerCase();
          if (inner == 'h' || inner == 'm' || inner == 's') {
            buffer.write(inner);
          }
          i = end;
          continue;
        }
      }
      buffer.write(char.toLowerCase());
    }
    return RegExp('[ydhs]').hasMatch(buffer.toString());
  }

  /// 拼接单元格内所有文本，跳过日文注音（rPh）等非正文节点。
  String _textOf(XmlElement element) {
    final buffer = StringBuffer();
    void visit(XmlElement node) {
      for (final child in node.children) {
        if (child is! XmlElement) continue;
        if (child.localName == 'rPh') continue;
        if (child.localName == 't') {
          buffer.write(child.innerText);
        } else {
          visit(child);
        }
      }
    }

    visit(element);
    return buffer.toString();
  }

  List<String> _readSharedStrings(Archive archive) {
    final xml = _readText(archive, 'xl/sharedStrings.xml');
    if (xml == null) return const [];
    try {
      final document = XmlDocument.parse(xml);
      return [
        for (final si in document.findAllElements('si')) _textOf(si),
      ];
    } catch (_) {
      return const [];
    }
  }

  Map<String, String> _readRelationships(Archive archive) {
    final xml = _readText(archive, 'xl/_rels/workbook.xml.rels');
    if (xml == null) return const {};
    try {
      final document = XmlDocument.parse(xml);
      final result = <String, String>{};
      for (final rel in document.findAllElements('Relationship')) {
        final id = rel.getAttribute('Id');
        final target = rel.getAttribute('Target');
        if (id != null && target != null) result[id] = target;
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  /// A → 0，B → 1，…，AA → 26。
  int _columnIndex(String reference) {
    var index = 0;
    for (final code in reference.codeUnits) {
      if (code < 65 || code > 90) break;
      index = index * 26 + (code - 64);
    }
    return index - 1;
  }

  String? _readText(Archive archive, String path) {
    final file = archive.findFile(path);
    if (file == null) return null;
    final content = file.readBytes();
    if (content == null) return null;
    try {
      return utf8.decode(content);
    } catch (_) {
      return latin1.decode(content, allowInvalid: true);
    }
  }
}

extension _Divide on double {
  double div(num other) => this / other;
}
