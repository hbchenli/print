import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:wifi_print/models/office_content.dart';
import 'package:wifi_print/models/print_document.dart';
import 'package:wifi_print/models/print_settings.dart';
import 'package:wifi_print/services/office_parser.dart';
import 'package:wifi_print/services/office_image_widget.dart';
import 'package:wifi_print/services/print_service.dart';
import 'package:wifi_print/services/wmf_parser.dart';

Uint8List sampleWmf({bool placeable = true, bool cjkSeparator = false}) {
  List<int> words(List<int> values) {
    final data = ByteData(values.length * 2);
    for (var i = 0; i < values.length; i++) {
      data.setUint16(i * 2, values[i] & 0xffff, Endian.little);
    }
    return data.buffer.asUint8List();
  }

  List<int> record(int function, List<int> parameters) {
    final data = ByteData(6);
    data.setUint32(0, 3 + parameters.length ~/ 2, Endian.little);
    data.setUint16(4, function, Endian.little);
    return [...data.buffer.asUint8List(), ...parameters];
  }

  final records = <int>[
    ...record(0x020b, words([20, 10])),
    ...record(0x020c, words([400, 1000])),
    ...record(0x02fb, [
      ...words([-240, 0, 0, 0, 400]),
      1,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      ...cjkSeparator
          ? [0xcb, 0xce, 0xcc, 0xe5, 0, 0]
          : [...latin1.encode('Times New Roman'), 0],
    ]),
    ...record(0x012d, words([0])),
    ...record(0x012e, words([25])),
    ...record(0x0214, words([260, 30])),
    ...record(0x0a32, [
      ...words([0, 0, cjkSeparator ? 4 : 3, 0]),
      ...cjkSeparator ? [0xa8, 0x4f, 0xa8, 0x4f] : [...latin1.encode('x+1'), 0],
      ...words(cjkSeparator ? [400, 0, 384, 0] : [130, 180, 120]),
    ]),
    ...record(0x02fa, words([0, 8, 0, 0, 0])),
    ...record(0x012d, words([1])),
    ...record(0x0214, words([280, 30])),
    ...record(0x0213, words([280, 460])),
    ...record(0x02fc, words([0, 0, 0, 0])),
    ...record(0x012d, words([2])),
    ...record(0x0324, words([3, 30, 280, 50, 300, 70, 280])),
    ...record(0x0000, []),
  ];
  final header = ByteData(18);
  header.setUint16(0, 1, Endian.little);
  header.setUint16(2, 9, Endian.little);
  header.setUint16(4, 0x0300, Endian.little);
  header.setUint32(6, (18 + records.length) ~/ 2, Endian.little);
  header.setUint16(10, 3, Endian.little);
  header.setUint32(12, 100, Endian.little);
  return Uint8List.fromList([
    if (placeable) ...[
      0xd7,
      0xcd,
      0xc6,
      0x9a,
      ...words([0, 10, 20, 1010, 420, 1440, 0, 0, 0]),
    ],
    ...header.buffer.asUint8List(),
    ...records,
  ]);
}

Uint8List formulaDocx({
  bool missing = false,
  bool native = false,
  bool unsupported = false,
}) {
  final picture = img.Image(width: 20, height: 10);
  img.fill(picture, color: img.ColorRgb8(0, 0, 0));
  const object =
      '<w:object><v:shape style="width:50pt;height:20pt"><v:imagedata r:id="formula"/></v:shape><o:OLEObject r:id="ole"/></w:object>';
  final entries = <String, List<int>>{
    'word/document.xml': utf8.encode('''
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:v="v" xmlns:o="o" xmlns:r="r" xmlns:wp="wp" xmlns:a="a" xmlns:mc="mc" xmlns:m="m">
<w:body>
<w:p><w:r><w:t>before</w:t>$object<w:t>after</w:t></w:r></w:p>
<w:p><w:r><w:rPr><w:position w:val="-4"/></w:rPr>$object</w:r></w:p>
<w:p><w:r><mc:AlternateContent><mc:Choice>$object</mc:Choice><mc:Fallback>$object</mc:Fallback></mc:AlternateContent></w:r></w:p>
<w:p><w:r><w:drawing><wp:extent cx="254000" cy="127000"/><a:blip r:embed="raster"/></w:drawing></w:r></w:p>
<w:tbl><w:tr><w:tc><w:p><w:r>$object</w:r></w:p></w:tc></w:tr></w:tbl>
${native ? '<w:p><m:oMath><m:r><m:t>x</m:t></m:r></m:oMath></w:p>' : ''}
</w:body></w:document>'''),
    'word/_rels/document.xml.rels': utf8.encode('''<Relationships>
<Relationship Id="formula" Target="media/formula.wmf"/>
<Relationship Id="raster" Target="/word/media/image.png"/>
</Relationships>'''),
    if (!missing)
      'word/media/formula.wmf': unsupported ? [1, 2, 3] : sampleWmf(),
    'word/media/image.png': img.encodePng(picture),
  };
  final archive = Archive();
  for (final e in entries.entries) {
    archive.add(ArchiveFile(e.key, e.value.length, e.value));
  }
  return ZipEncoder().encodeBytes(archive);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'GBK set separators use full-em U+2223, never narrow Times bars',
    () async {
      final pdf = pw.Document();
      final cjk = pw.Font.ttf(
        await rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf'),
      );
      final mathFont = pw.Font.ttf(
        await rootBundle.load('assets/fonts/DejaVuMathTeXGyre.ttf'),
      );
      pdf.addPage(
        pw.Page(
          build: (_) => officeImageWidget(
            OfficeImage(
              sampleWmf(cjkSeparator: true),
              width: 50,
              height: 20,
              isWmf: true,
            ),
            mathFont,
            cjk,
          ),
        ),
      );
      await pdf.save();
      final font = pdf.document.fonts.whereType<PdfTtfFont>().singleWhere(
        (f) => f.fontName.contains('NotoSansSC'),
      );
      expect(font.unicodeCMap.cmap.where((c) => c == 0x2223).length, 1);
      expect(font.unicodeCMap.cmap, isNot(contains(0x7c)));
      expect(font.glyphMetrics(0x2223).left, greaterThan(0.4));
    },
  );
  test(
    'WMF preserves glyph positions, Dx, font styles, lines and filled polygons',
    () {
      for (final placeable in [true, false]) {
        final picture = const WmfParser().parse(
          sampleWmf(placeable: placeable),
        );
        expect(picture.width, 1000);
        expect(picture.height, 400);
        final text = picture.commands.whereType<WmfText>().single;
        expect(text.codes, latin1.encode('x+1'));
        expect(text.advances, [130, 180, 120]);
        expect((text.x, text.y), (20, 240));
        expect(text.font.italic, isTrue);
        expect(text.font.height, 240);
        final paths = picture.commands.whereType<WmfPath>().toList();
        expect(paths.first.points.last, (x: 450.0, y: 260.0));
        expect(paths.last.closed, isTrue);
        expect(paths.last.fill, 0);
      }
    },
  );
  test('damaged or unknown WMF never silently prints partial formulas', () {
    final bytes = sampleWmf();
    expect(
      () => const WmfParser().parse(bytes.sublist(0, bytes.length - 8)),
      throwsFormatException,
    );
    final unknown = Uint8List.fromList(bytes);
    ByteData.sublistView(unknown).setUint16(44, 0x7777, Endian.little);
    expect(() => const WmfParser().parse(unknown), throwsFormatException);
  });
  test('Word keeps inline order, formula-only paragraphs, fallback once, PNG and table formulas', () {
    final content = const OfficeParser().parseWord(formulaDocx());
    expect(content.blocks.length, 5);
    final paragraphs = content.blocks
        .whereType<OfficeParagraphBlock>()
        .map((b) => b.paragraph)
        .toList();
    expect(paragraphs.first.spans.map((s) => s.text), ['before', '', 'after']);
    expect(paragraphs.first.spans[1].image!.width, 50);
    expect(paragraphs[1].isBlank, isFalse);
    expect(paragraphs[1].spans.single.image!.baseline, -2);
    expect(paragraphs[2].spans.length, 1);
    expect(paragraphs[3].spans.single.image!.isWmf, isFalse);
    expect(paragraphs[3].spans.single.image!.width, 20);
    final table = (content.blocks.last as OfficeTableBlock).table;
    expect(
      table.paragraphs!.single.single.single.spans.single.image,
      isNotNull,
    );
  });
  test(
    'missing/unsupported images and native formulas give actionable errors',
    () {
      for (final bytes in [
        formulaDocx(missing: true),
        formulaDocx(native: true),
        formulaDocx(unsupported: true),
      ]) {
        expect(
          () => const OfficeParser().parseWord(bytes),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('PDF'),
            ),
          ),
        );
      }
    },
  );
  test(
    'formula document builds preview/print PDF without printer calls',
    () async {
      final directory = await Directory.systemTemp.createTemp('word_formula');
      try {
        final bytes = formulaDocx();
        final file = await File('${directory.path}/formula.docx')
            .writeAsBytes(bytes);
        final document = PrintDocument(
          id: 'formula',
          name: 'formula.docx',
          path: file.path,
          kind: DocumentKind.word,
          sizeBytes: bytes.length,
        );
        final pdf = await PrintService().buildPdf(document, PrintSettings());
        expect(String.fromCharCodes(pdf.take(4)), '%PDF');
        expect(pdf.length, greaterThan(1000));
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
}
