import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_print/models/office_content.dart';
import 'package:wifi_print/services/office_parser.dart';

import 'office_samples.dart';

void main() {
  const parser = OfficeParser();

  group('Word', () {
    test('解析段落、标题与加粗', () {
      final docx = buildDocx('''
        <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>第一章 概述</w:t></w:r></w:p>
        <w:p>
          <w:r><w:t>普通</w:t></w:r>
          <w:r><w:rPr><w:b/></w:rPr><w:t>加粗</w:t></w:r>
        </w:p>
        <w:p><w:r><w:t xml:space="preserve">   </w:t></w:r></w:p>
      ''');

      final content = parser.parseWord(docx);
      expect(content.title, '季度报告');
      expect(content.blocks.length, 2);

      final heading = content.blocks[0] as OfficeParagraphBlock;
      expect(heading.paragraph.style, OfficeParagraphStyle.heading1);
      expect(heading.paragraph.plainText, '第一章 概述');

      final paragraph = content.blocks[1] as OfficeParagraphBlock;
      expect(paragraph.paragraph.plainText, '普通加粗');
      expect(paragraph.paragraph.spans.length, 2);
      expect(paragraph.paragraph.spans[1].bold, isTrue);
    });

    test('题号与正文分属两个 run 时仍在同一段落', () {
      // 真实文档中「1」和「． 印尼…」是两个独立 run，正文以全角句号开头。
      // 解析必须把它们放进同一段落的连续 spans，渲染层才能合并、避免题号独占一行。
      final docx = buildDocx('''
        <w:p>
          <w:r><w:rPr><w:sz w:val="18"/></w:rPr><w:t>1</w:t></w:r>
          <w:r><w:rPr><w:sz w:val="18"/></w:rPr><w:t>． 印尼的三宝垄市</w:t></w:r>
        </w:p>
      ''');
      final content = parser.parseWord(docx);
      expect(content.blocks.length, 1);
      final paragraph = (content.blocks.first as OfficeParagraphBlock).paragraph;
      expect(paragraph.spans.length, 2);
      expect(paragraph.spans[0].text, '1');
      expect(paragraph.spans[1].text, '． 印尼的三宝垄市');
      expect(paragraph.plainText, '1． 印尼的三宝垄市');
    });

    test('读取段落缩进（题干悬挂 / 选项左缩进）', () {
      final docx = buildDocx('''
        <w:p>
          <w:pPr><w:ind w:left="360" w:hanging="360"/></w:pPr>
          <w:r><w:t>1． 题干</w:t></w:r>
        </w:p>
        <w:p>
          <w:pPr><w:ind w:left="360"/></w:pPr>
          <w:r><w:t>A．选项</w:t></w:r>
        </w:p>
      ''');
      final content = parser.parseWord(docx);
      final q = (content.blocks[0] as OfficeParagraphBlock).paragraph;
      expect(q.leftIndentPt, 18.0); // 360 twips = 18pt
      expect(q.hangingIndentPt, 18.0);
      final opt = (content.blocks[1] as OfficeParagraphBlock).paragraph;
      expect(opt.leftIndentPt, 18.0);
      expect(opt.hangingIndentPt, 0.0);
    });

    test('解析表格', () {
      final docx = buildDocx('''
        <w:p><w:r><w:t>表格如下</w:t></w:r></w:p>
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

      final content = parser.parseWord(docx);
      expect(content.blocks.length, 2);
      final table = (content.blocks[1] as OfficeTableBlock).table;
      expect(table.columnCount, 2);
      expect(table.rows.length, 2);
      expect(table.rows[1][0], '收入');
      expect(table.rows[1][1], '1200');
    });

    test('列表项标记', () {
      final docx = buildDocx('''
        <w:p>
          <w:pPr><w:numPr><w:numId w:val="1"/></w:numPr></w:pPr>
          <w:r><w:t>第一条</w:t></w:r>
        </w:p>
      ''');
      final content = parser.parseWord(docx);
      final paragraph = (content.blocks.first as OfficeParagraphBlock).paragraph;
      expect(paragraph.numbered, isTrue);
      expect(paragraph.bullet, isFalse);
    });

    test('读取段落对齐方式（居中标题）', () {
      final docx = buildDocx('''
        <w:p>
          <w:pPr><w:pStyle w:val="Title"/><w:jc w:val="center"/></w:pPr>
          <w:r><w:t>居中的主标题</w:t></w:r>
        </w:p>
        <w:p>
          <w:pPr><w:jc w:val="right"/></w:pPr>
          <w:r><w:t>右对齐</w:t></w:r>
        </w:p>
      ''');
      final content = parser.parseWord(docx);
      final title = (content.blocks[0] as OfficeParagraphBlock).paragraph;
      expect(title.style, OfficeParagraphStyle.title);
      expect(title.alignment, OfficeAlignment.center);
      final right = (content.blocks[1] as OfficeParagraphBlock).paragraph;
      expect(right.alignment, OfficeAlignment.right);
    });
  });

  group('Excel', () {
    test('解析工作表、共享字符串与数字', () {
      final workbook = parser.parseWorkbook(buildXlsx());
      expect(workbook.sheets.length, 1, reason: '空工作表应被跳过');

      final sheet = workbook.sheets.first;
      expect(sheet.name, '销售');
      expect(sheet.rows[0], ['产品', '数量']);
      expect(sheet.rows[1], ['笔记本', '12']);
      expect(sheet.rows[2][0], '合计');
      expect(sheet.rows[2][1], '3.5');
      expect(sheet.truncated, isFalse);
    });

    test('行列超限时标记截断', () {
      final workbook = parser.parseWorkbook(buildXlsx(), maxRows: 2);
      expect(workbook.sheets.first.truncated, isTrue);
      expect(workbook.sheets.first.rows.length, 2);
    });

    test('日期与时间单元格按格式呈现', () {
      final workbook = parser.parseWorkbook(buildDateXlsx());
      final sheet = workbook.sheets.single;

      expect(sheet.rows[0], ['项目', '', '开始日期', '用时', '月份']);
      // 45658 = 2025-01-01（Excel 1900 日期系统）。
      expect(sheet.rows[1][2], '2025-01-01');
      // 小于 1 的序列号只有时间部分，输出 12:00 而不是 1899 的日期。
      expect(sheet.rows[1][3], '12:00');
      // 自定义格式 yyyy"年"m"月" 也识别为日期。
      expect(sheet.rows[1][4], '2025-01-01');
    });

    test('非日期样式的数字保持原样', () {
      final workbook = parser.parseWorkbook(buildDateXlsx());
      final sheet = workbook.sheets.single;
      expect(sheet.rows[1][0], '印刷');
      expect(sheet.rows[1][1], '');
    });
  });
}
