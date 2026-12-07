import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

Uint8List buildZip(Map<String, String> entries) {
  final archive = Archive();
  entries.forEach((name, content) {
    final bytes = utf8.encode(content);
    archive.add(ArchiveFile(name, bytes.length, bytes));
  });
  return ZipEncoder().encodeBytes(archive);
}

String wordXml(String bodyXml) => '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>$bodyXml</w:body>
</w:document>
''';

Uint8List buildDocx(String bodyXml) => buildZip({
      '[Content_Types].xml': '<Types/>',
      'word/document.xml': wordXml(bodyXml),
      'docProps/core.xml':
          '<cp:coreProperties xmlns:cp="x" xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>季度报告</dc:title></cp:coreProperties>',
    });

Uint8List buildXlsx() => buildZip({
      '[Content_Types].xml': '<Types/>',
      'xl/workbook.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
      xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
<sheet name="销售" sheetId="1" r:id="rId1"/>
<sheet name="空白" sheetId="2" r:id="rId2"/>
  </sheets>
</workbook>
''',
      'xl/_rels/workbook.xml.rels': '''
<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="worksheet" Target="worksheets/sheet2.xml"/>
</Relationships>
''',
      'xl/sharedStrings.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <si><t>产品</t></si>
  <si><t>数量</t></si>
  <si><t>笔记本</t></si>
</sst>
''',
      'xl/worksheets/sheet1.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
<row r="1">
  <c r="A1" t="s"><v>0</v></c>
  <c r="B1" t="s"><v>1</v></c>
</row>
<row r="2">
  <c r="A2" t="s"><v>2</v></c>
  <c r="B2"><v>12</v></c>
</row>
<row r="3">
  <c r="A3" t="inlineStr"><is><t>合计</t></is></c>
  <c r="B3"><v>3.5</v></c>
</row>
  </sheetData>
</worksheet>
''',
      'xl/worksheets/sheet2.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData/>
</worksheet>
''',
    });

/// 一个 9 列的销售表，用于检查多列排版。
Uint8List buildWideXlsx() {
  const headers = [
    '订单号',
    '客户名称',
    '区域',
    '产品',
    '数量',
    '单价',
    '金额',
    '状态',
    '备注',
  ];
  final rows = <String>[];
  for (var i = 1; i <= 12; i++) {
    rows.add('''
      <row r="$i">
        <c r="A$i" t="inlineStr"><is><t>SO-2026-${i.toString().padLeft(4, '0')}</t></is></c>
        <c r="B$i" t="inlineStr"><is><t>华东某某科技有限公司</t></is></c>
        <c r="C$i" t="inlineStr"><is><t>华东</t></is></c>
        <c r="D$i" t="inlineStr"><is><t>喷墨打印机墨盒</t></is></c>
        <c r="E$i"><v>${i * 3}</v></c>
        <c r="F$i"><v>128.5</v></c>
        <c r="G$i"><v>${(i * 3 * 128.5).toStringAsFixed(2)}</v></c>
        <c r="H$i" t="inlineStr"><is><t>${i.isEven ? '已发货' : '待发货'}</t></is></c>
        <c r="I$i" t="inlineStr"><is><t>客户要求周五前送达</t></is></c>
      </row>
    ''');
  }

  return buildZip({
    '[Content_Types].xml': '<Types/>',
    'xl/workbook.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
          xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="订单明细" sheetId="1" r:id="rId1"/></sheets>
</workbook>
''',
    'xl/_rels/workbook.xml.rels': '''
<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet1.xml"/>
</Relationships>
''',
    'xl/worksheets/sheet1.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="0">
      ${[
      for (var i = 0; i < headers.length; i++)
        '<c r="${String.fromCharCode(65 + i)}0" t="inlineStr"><is><t>${headers[i]}</t></is></c>',
    ].join()}
    </row>
    ${rows.join()}
  </sheetData>
</worksheet>
''',
  });
}

/// 带日期格式的表格：日期列使用内置格式 14，时间列使用自定义格式。
Uint8List buildDateXlsx() => buildZip({
      '[Content_Types].xml': '<Types/>',
      'xl/workbook.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
          xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="排期" sheetId="1" r:id="rId1"/></sheets>
</workbook>
''',
      'xl/_rels/workbook.xml.rels': '''
<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet1.xml"/>
</Relationships>
''',
      'xl/styles.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <numFmts count="1">
    <numFmt numFmtId="164" formatCode="yyyy&quot;年&quot;m&quot;月&quot;"/>
  </numFmts>
  <cellXfs count="4">
    <xf numFmtId="0"/>
    <xf numFmtId="14"/>
    <xf numFmtId="164"/>
    <xf numFmtId="20"/>
  </cellXfs>
</styleSheet>
''',
      'xl/worksheets/sheet1.xml': '''
<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1">
      <c r="A1" t="inlineStr"><is><t>项目</t></is></c>
      <c r="C1" t="inlineStr"><is><t>开始日期</t></is></c>
      <c r="D1" t="inlineStr"><is><t>用时</t></is></c>
      <c r="E1" t="inlineStr"><is><t>月份</t></is></c>
    </row>
    <row r="2">
      <c r="A2" t="inlineStr"><is><t>印刷</t></is></c>
      <c r="C2" s="1"><v>45658</v></c>
      <c r="D2" s="3"><v>0.5</v></c>
      <c r="E2" s="2"><v>45658</v></c>
    </row>
  </sheetData>
</worksheet>
''',
    });

/// 长表格：行数足够跨页，用于检查表头重复。
Uint8List buildLongTableDocx({int rows = 60}) {
  final body = StringBuffer(
    '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>明细清单</w:t></w:r></w:p>'
    '<w:tbl>'
    '<w:tr>'
    '<w:tc><w:p><w:r><w:t>序号</w:t></w:r></w:p></w:tc>'
    '<w:tc><w:p><w:r><w:t>物料</w:t></w:r></w:p></w:tc>'
    '<w:tc><w:p><w:r><w:t>数量</w:t></w:r></w:p></w:tc>'
    '</w:tr>',
  );
  for (var i = 1; i <= rows; i++) {
    body.write('<w:tr>'
        '<w:tc><w:p><w:r><w:t>$i</w:t></w:r></w:p></w:tc>'
        '<w:tc><w:p><w:r><w:t>物料 $i</w:t></w:r></w:p></w:tc>'
        '<w:tc><w:p><w:r><w:t>${i * 2}</w:t></w:r></w:p></w:tc>'
        '</w:tr>');
  }
  body.write('</w:tbl>');
  return buildDocx(body.toString());
}
