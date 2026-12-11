import 'dart:io';

import 'package:wifi_print/services/office_parser.dart';
import 'package:wifi_print/models/office_content.dart';

void main() {
  final bytes = File(
    '/private/var/folders/6r/kv0bq8lj6px9s2rx4xv5ndd40000gn/T/opencode/math.docx',
  ).readAsBytesSync();
  final content = const OfficeParser().parseWord(bytes);
  for (final block in content.blocks) {
    if (block is OfficeParagraphBlock) {
      print(block.paragraph.plainText);
    } else if (block is OfficeTableBlock) {
      print('[table ${block.table.rows.length}]');
    }
  }
}
// ignore_for_file: avoid_print
