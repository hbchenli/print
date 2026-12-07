import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_print/utils/pdf_page_count.dart';

void main() {
  Uint8List bytesOf(String text) => Uint8List.fromList(latin1.encode(text));

  test('读取页面树里的 Count', () {
    final bytes = bytesOf(
      '%PDF-1.5\n'
      '4 0 obj\n<< /Type /Pages /Count 3 /Kids [1 0 R 2 0 R] >>\nendobj\n'
      '%%EOF',
    );
    expect(PdfPageCount.fromBytes(bytes), 3);
  });

  test('多层页面树取最大的 Count', () {
    final bytes = bytesOf(
      '%PDF-1.5\n'
      '4 0 obj\n<< /Type /Pages /Count 12 /Kids [5 0 R] >>\nendobj\n'
      '5 0 obj\n<< /Type /Pages /Count 1 /Parent 4 0 R >>\nendobj\n'
      '%%EOF',
    );
    expect(PdfPageCount.fromBytes(bytes), 12);
  });

  test('页面树在压缩流里也能读出来', () {
    final compressed = ZLibEncoder().encode(
      utf8.encode('/Type /Pages /Count 7 /Kids [1 0 R] '),
    );
    final pdf = <int>[
      ...latin1.encode('%PDF-1.5\n4 0 obj\n<< /Type /ObjStm >>\nstream\n'),
      ...compressed,
      ...latin1.encode('\nendstream\nendobj\n%%EOF'),
    ];
    expect(PdfPageCount.fromBytes(Uint8List.fromList(pdf)), 7);
  });

  test('没有 /Count 时按页面对象数量估算', () {
    final bytes = bytesOf(
      '%PDF-1.5\n'
      '<< /Type /Page /Parent 2 0 R >>\n'
      '<< /Type /Page /Parent 2 0 R >>\n'
      '%%EOF',
    );
    expect(PdfPageCount.fromBytes(bytes), 2);
  });

  test('缺少页面树时返回 null', () {
    expect(PdfPageCount.fromBytes(bytesOf('%PDF-1.5\n%%EOF')), isNull);
  });
}
