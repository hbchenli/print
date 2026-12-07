import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:wifi_print/models/print_document.dart';
import 'package:wifi_print/models/print_settings.dart';
import 'package:wifi_print/services/print_service.dart';

import 'office_samples.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  final service = PrintService();

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('wifi_print_test');
  });

  tearDownAll(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  Future<PrintDocument> writeFile(String name, List<int> bytes) async {
    final file = File('${tmp.path}/$name');
    await file.writeAsBytes(bytes);
    return PrintDocument(
      id: file.path,
      name: name,
      path: file.path,
      kind: PrintDocument.kindFromName(name),
      sizeBytes: bytes.length,
    );
  }

  test('文本生成 PDF 且包含中文字体', () async {
    final doc = await writeFile(
      'note.txt',
      utf8.encode('打印测试\n第二行，含中文。'),
    );
    final settings = PrintSettings(copies: 2, colorMode: ColorMode.grayscale);
    final bytes = await service.buildPdf(doc, settings);

    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');

    final saved = File('${tmp.path}/note.pdf');
    await saved.writeAsBytes(bytes);
    expect(await saved.length(), bytes.length);
  });

  test('图片灰度处理生成 PDF', () async {
    final source = img.Image(width: 40, height: 30);
    img.fill(source, color: img.ColorRgb8(200, 40, 40));
    final png = Uint8List.fromList(img.encodePng(source));
    final doc = await writeFile('photo.png', png);

    final colorPdf = await service.buildPdf(
      doc,
      PrintSettings(paperSize: PaperSize.photo4x6),
    );
    final grayPdf = await service.buildPdf(
      doc,
      PrintSettings(
        paperSize: PaperSize.photo4x6,
        colorMode: ColorMode.grayscale,
        orientation: PageOrientation.landscape,
      ),
    );

    expect(String.fromCharCodes(colorPdf.take(4)), '%PDF');
    expect(String.fromCharCodes(grayPdf.take(4)), '%PDF');
    expect(grayPdf.length, greaterThan(500));
  });

  test('PDF 原样透传', () async {
    final basePdf = await service.buildTestPdf(PrintSettings());
    final doc = await writeFile('test.pdf', basePdf);
    final bytes = await service.buildPdf(doc, PrintSettings());
    expect(bytes, equals(basePdf));
  });

  test('Word 文档转换为 PDF', () async {
    final docx = buildDocx('''
      <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>季度报告</w:t></w:r></w:p>
      <w:p><w:r><w:t>本季度收入稳步增长。</w:t></w:r></w:p>
      <w:tbl>
        <w:tr>
          <w:tc><w:p><w:r><w:t>项目</w:t></w:r></w:p></w:tc>
          <w:tc><w:p><w:r><w:t>金额</w:t></w:r></w:p></w:tc>
        </w:tr>
        <w:tr>
          <w:tc><w:p><w:r><w:t>收入</w:t></w:r></w:p></w:tc>
          <w:tc><w:p><w:r><w:t>1200</w:t></w:r></w:p></w:tc>
        </w:tr>
      </w:tbl>
    ''');
    final doc = await writeFile('report.docx', docx);
    final bytes = await service.buildPdf(doc, PrintSettings());

    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    expect(bytes.length, greaterThan(3000));
    expect(service.unsupportedReason(doc), isNull);
  });

  test('Excel 文档转换为 PDF', () async {
    final doc = await writeFile('sales.xlsx', buildXlsx());
    final bytes = await service.buildPdf(doc, PrintSettings());

    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    expect(bytes.length, greaterThan(2000));
    expect(service.unsupportedReason(doc), isNull);
  });

  test('旧版 Office 格式给出转换提示', () async {
    final doc = await writeFile('legacy.doc', [0x00]);
    expect(service.unsupportedReason(doc), contains('.docx'));

    final xls = await writeFile('legacy.xls', [0x00]);
    expect(service.unsupportedReason(xls), contains('.xlsx'));

    final ppt = await writeFile('deck.pptx', [0x00]);
    expect(service.unsupportedReason(ppt), contains('PDF'));
  });

  test('Office 扩展名映射到对应类型', () {
    expect(PrintDocument.kindFromName('a.DOCX'), DocumentKind.word);
    expect(PrintDocument.kindFromName('a.xlsx'), DocumentKind.excel);
    expect(PrintDocument.kindFromName('a.doc'), DocumentKind.other);
    expect(PrintDocument.kindFromName('a.xls'), DocumentKind.other);
    expect(PrintDocument.kindFromName('a.pptx'), DocumentKind.other);
  });
}
