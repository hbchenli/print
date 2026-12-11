// Optional local regression against a private document; never sent to a printer.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_print/models/office_content.dart';
import 'package:wifi_print/models/print_document.dart';
import 'package:wifi_print/models/print_settings.dart';
import 'package:wifi_print/services/office_parser.dart';
import 'package:wifi_print/services/print_service.dart';
import 'package:wifi_print/services/wmf_parser.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const source = String.fromEnvironment('WORD_FORMULA_SOURCE');
  const output = String.fromEnvironment('WORD_FORMULA_OUTPUT');
  test(
    'private MathType document retains all embedded images and builds PDF',
    () async {
      final file = File(source);
      final bytes = await file.readAsBytes();
      final parsed = const OfficeParser().parseWord(bytes);
      final images = <OfficeImage>[];
      void collect(OfficeParagraph p) {
        images.addAll(p.spans.map((s) => s.image).whereType<OfficeImage>());
      }

      for (final block in parsed.blocks) {
        switch (block) {
          case OfficeParagraphBlock(:final paragraph):
            collect(paragraph);
          case OfficeTableBlock(:final table):
            for (final row
                in table.paragraphs ?? <List<List<OfficeParagraph>>>[]) {
              for (final cell in row) {
                for (final p in cell) {
                  collect(p);
                }
              }
            }
        }
      }
      expect(images.length, 141);
      expect(images.where((i) => i.isWmf).length, 128);
      for (final image in images.where((i) => i.isWmf)) {
        expect(const WmfParser().parse(image.bytes).commands, isNotEmpty);
      }
      final pdf = await PrintService().buildPdf(
        PrintDocument(
          id: source,
          name: 'math.docx',
          path: source,
          kind: DocumentKind.word,
          sizeBytes: bytes.length,
        ),
        PrintSettings(),
      );
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
      if (output.isNotEmpty) await File(output).writeAsBytes(pdf);
    },
    skip: source.isEmpty
        ? 'Supply WORD_FORMULA_SOURCE to check a private document'
        : false,
  );
}
