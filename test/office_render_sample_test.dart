import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_print/models/print_document.dart';
import 'package:wifi_print/models/print_settings.dart';
import 'package:wifi_print/services/print_service.dart';

import 'office_samples.dart';

/// 把 Word / Excel 生成的 PDF 写到 build/office_samples/，方便人工检查排版。
///
/// 运行：flutter test test/office_render_sample_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('渲染 Word 与 Excel 样例 PDF', () async {
    final dir = Directory('build/office_samples');
    await dir.create(recursive: true);
    final service = PrintService();

    final docx = buildDocx('''
      <w:p><w:pPr><w:pStyle w:val="Title"/></w:pPr><w:r><w:t>2026 年第三季度经营报告</w:t></w:r></w:p>
      <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>一、整体情况</w:t></w:r></w:p>
      <w:p>
        <w:r><w:t>本季度营业收入 </w:t></w:r>
        <w:r><w:rPr><w:b/></w:rPr><w:t>1,280 万元</w:t></w:r>
        <w:r><w:t>，同比增长 18%，主要来自华东与华南区域。</w:t></w:r>
      </w:p>
      <w:p><w:pPr><w:numPr><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>新增企业客户 216 家</w:t></w:r></w:p>
      <w:p><w:pPr><w:numPr><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>续约率保持 92%</w:t></w:r></w:p>
      <w:p><w:pPr><w:pStyle w:val="Heading2"/></w:pPr><w:r><w:t>二、分区数据</w:t></w:r></w:p>
      <w:tbl>
        <w:tr>
          <w:tc><w:p><w:r><w:t>区域</w:t></w:r></w:p></w:tc>
          <w:tc><w:p><w:r><w:t>收入（万元）</w:t></w:r></w:p></w:tc>
          <w:tc><w:p><w:r><w:t>同比</w:t></w:r></w:p></w:tc>
        </w:tr>
        <w:tr>
          <w:tc><w:p><w:r><w:t>华东</w:t></w:r></w:p></w:tc>
          <w:tc><w:p><w:r><w:t>620</w:t></w:r></w:p></w:tc>
          <w:tc><w:p><w:r><w:t>+21%</w:t></w:r></w:p></w:tc>
        </w:tr>
        <w:tr>
          <w:tc><w:p><w:r><w:t>华南</w:t></w:r></w:p></w:tc>
          <w:tc><w:p><w:r><w:t>410</w:t></w:r></w:p></w:tc>
          <w:tc><w:p><w:r><w:t>+16%</w:t></w:r></w:p></w:tc>
        </w:tr>
        <w:tr>
          <w:tc><w:p><w:r><w:t>华北</w:t></w:r></w:p></w:tc>
          <w:tc><w:p><w:r><w:t>250</w:t></w:r></w:p></w:tc>
          <w:tc><w:p><w:r><w:t>+9%</w:t></w:r></w:p></w:tc>
        </w:tr>
      </w:tbl>
      <w:p><w:pPr><w:pStyle w:val="Heading2"/></w:pPr><w:r><w:t>三、下一步计划</w:t></w:r></w:p>
      <w:p><w:r><w:t>四季度将重点投入渠道建设与售后体系，预计新增 3 个区域服务中心。</w:t></w:r></w:p>
    ''');

    final wordFile = File('${dir.path}/report.docx');
    await wordFile.writeAsBytes(docx);

    final wordDoc = PrintDocument(
      id: 'word',
      name: 'report.docx',
      path: wordFile.path,
      kind: DocumentKind.word,
      sizeBytes: docx.length,
    );
    final wordPdf = await service.buildPdf(wordDoc, PrintSettings());
    await File('${dir.path}/word_sample.pdf').writeAsBytes(wordPdf);

    final xlsx = buildXlsx();
    final excelFile = File('${dir.path}/sales.xlsx');
    await excelFile.writeAsBytes(xlsx);

    final excelDoc = PrintDocument(
      id: 'excel',
      name: 'sales.xlsx',
      path: excelFile.path,
      kind: DocumentKind.excel,
      sizeBytes: xlsx.length,
    );
    final excelPdf = await service.buildPdf(excelDoc, PrintSettings());
    await File('${dir.path}/excel_sample.pdf').writeAsBytes(excelPdf);

    // 更宽的表，检查多列排版与横向切换。
    final wideXlsx = buildWideXlsx();
    final wideFile = File('${dir.path}/wide.xlsx');
    await wideFile.writeAsBytes(wideXlsx);
    final wideDoc = PrintDocument(
      id: 'wide',
      name: 'wide.xlsx',
      path: wideFile.path,
      kind: DocumentKind.excel,
      sizeBytes: wideXlsx.length,
    );
    final widePdf = await service.buildPdf(wideDoc, PrintSettings());
    await File('${dir.path}/excel_wide.pdf').writeAsBytes(widePdf);

    // 长表格：检查跨页时表头是否重复。
    final longDocx = buildLongTableDocx();
    final longFile = File('${dir.path}/long.docx');
    await longFile.writeAsBytes(longDocx);
    final longDoc = PrintDocument(
      id: 'long',
      name: 'long.docx',
      path: longFile.path,
      kind: DocumentKind.word,
      sizeBytes: longDocx.length,
    );
    final longPdf = await service.buildPdf(longDoc, PrintSettings());
    await File('${dir.path}/word_long.pdf').writeAsBytes(longPdf);

    // 带日期的表格：检查日期列呈现。
    final dateXlsx = buildDateXlsx();
    final dateFile = File('${dir.path}/schedule.xlsx');
    await dateFile.writeAsBytes(dateXlsx);
    final dateDoc = PrintDocument(
      id: 'date',
      name: 'schedule.xlsx',
      path: dateFile.path,
      kind: DocumentKind.excel,
      sizeBytes: dateXlsx.length,
    );
    await File('${dir.path}/excel_dates.pdf')
        .writeAsBytes(await service.buildPdf(dateDoc, PrintSettings()));

    expect(wordPdf.length, greaterThan(3000));
    expect(excelPdf.length, greaterThan(2000));
    expect(widePdf.length, greaterThan(2000));
    expect(longPdf.length, greaterThan(3000));
  });
}
