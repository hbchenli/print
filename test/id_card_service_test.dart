import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:wifi_print/services/id_card_service.dart';
import 'package:wifi_print/utils/pdf_page_count.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('不同照片和预览比例均映射到中心、身份证比例且不越界', () {
    for (final photo in [const Size(1200, 1600), const Size(900, 1600)]) {
      for (final preview in [9 / 16, 3 / 4]) {
        final crop = IdCardService.captureRect(photo, preview);
        expect(crop.center.dx, closeTo(photo.width / 2, 0.00001));
        expect(crop.center.dy, closeTo(photo.height / 2, 0.00001));
        expect(crop.width / crop.height, closeTo(85.6 / 54, 0.00001));
        expect(crop.left, greaterThanOrEqualTo(0));
        expect(crop.top, greaterThanOrEqualTo(0));
        expect(crop.right, lessThanOrEqualTo(photo.width));
        expect(crop.bottom, lessThanOrEqualTo(photo.height));
      }
    }
  });

  test('裁切保留框内内容，并去掉四周背景', () {
    final photo = img.Image(width: 1200, height: 1600);
    img.fill(photo, color: img.ColorRgb8(200, 0, 0));
    // 4:3 照片对应 16:9 预览：实际框在照片的 x=213..987、y=556..1044。
    img.fillRect(
      photo,
      x1: 213,
      y1: 556,
      x2: 987,
      y2: 1044,
      color: img.ColorRgb8(0, 190, 0),
    );
    final result = img.decodeJpg(
      IdCardService.cropCapture(
        Uint8List.fromList(img.encodePng(photo)),
        9 / 16,
      ),
    )!;
    expect(result.width, 774);
    expect(result.height, 488);
    for (final point in [(5, 5), (768, 482), (387, 244)]) {
      final pixel = result.getPixel(point.$1, point.$2);
      expect(pixel.g, greaterThan(170));
      expect(pixel.r, lessThan(20));
    }
  });

  test('拍照方向先按 EXIF 还原，再执行外框裁切', () {
    final landscape = img.Image(width: 1600, height: 1200);
    img.fill(landscape, color: img.ColorRgb8(180, 180, 180));
    landscape.exif.imageIfd.orientation = 6;
    final result = img.decodeJpg(
      IdCardService.cropCapture(
        Uint8List.fromList(img.encodeJpg(landscape)),
        3 / 4,
      ),
    )!;
    expect(result.width, 1032);
    expect(result.height, 651);
  });

  test('无法解码时明确报错', () {
    expect(
      () => IdCardService.cropCapture(Uint8List.fromList([0, 1]), 3 / 4),
      throwsFormatException,
    );
  });

  test('正反面 PDF 只有一张 A4，两张图片以 85.6 × 54 mm 放置', () async {
    Uint8List face(int r, int g, int b) {
      final image = img.Image(width: 856, height: 540);
      img.fill(image, color: img.ColorRgb8(r, g, b));
      return Uint8List.fromList(img.encodeJpg(image));
    }

    final pdf = await IdCardService.buildPdf(face(200, 0, 0), face(0, 0, 200));
    expect(PdfPageCount.fromBytes(pdf), 1);
    final text = latin1.decode(pdf);
    final mediaBox = RegExp(
      r'/MediaBox\s*\[([\d.]+) ([\d.]+) ([\d.]+) ([\d.]+)\]',
    ).firstMatch(text)!;
    expect(double.parse(mediaBox[3]!), closeTo(PdfPageFormat.a4.width, 0.01));
    expect(double.parse(mediaBox[4]!), closeTo(PdfPageFormat.a4.height, 0.01));

    // 检查实际绘图矩阵，防止图片被放大到整页或两面重叠。
    final streams = RegExp(
      r'<<(.*?)>>\s*stream\r?\n(.*?)\r?\nendstream',
      dotAll: true,
    );
    final content = <String>[];
    for (final stream in streams.allMatches(text)) {
      if (stream[1]!.contains('/Subtype /Image') ||
          stream[1]!.contains('/Subtype/Image')) {
        continue;
      }
      List<int> bytes = latin1.encode(stream[2]!);
      if (stream[1]!.contains('/FlateDecode')) bytes = zlib.decode(bytes);
      content.add(latin1.decode(bytes));
    }
    final matrices = RegExp(r'([\d.]+) 0 0 ([\d.]+) ([\d.]+) ([\d.]+) cm')
        .allMatches(content.join('\n'))
        .where((match) => double.parse(match[1]!) > 200)
        .toList();
    expect(matrices, hasLength(2));
    for (final matrix in matrices) {
      expect(double.parse(matrix[1]!), closeTo(85.6 * PdfPageFormat.mm, 0.01));
      expect(double.parse(matrix[2]!), closeTo(54 * PdfPageFormat.mm, 0.01));
      expect(double.parse(matrix[3]!), 0);
    }
    final centering = RegExp(r'1 0 0 1 ([\d.]+) ([\d.]+) cm')
        .allMatches(content.join('\n'))
        .firstWhere((match) => double.parse(match[1]!) > 150);
    expect(
      double.parse(centering[1]!),
      closeTo((210 - 85.6) / 2 * PdfPageFormat.mm, 0.01),
    );
    expect(
      double.parse(centering[2]!),
      closeTo((297 - 128) / 2 * PdfPageFormat.mm, 0.01),
    );
    final separation =
        (double.parse(matrices[0][4]!) - double.parse(matrices[1][4]!)).abs();
    expect(separation, closeTo(74 * PdfPageFormat.mm, 0.01));
  });
}
