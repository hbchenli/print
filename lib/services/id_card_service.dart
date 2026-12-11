import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

enum IdCardSide {
  front('人像面', '带有照片的一面'),
  back('国徽面', '带有国徽的一面');

  const IdCardSide(this.label, this.description);

  final String label;
  final String description;
}

/// 取景框、照片裁切和 PDF 共用同一张身份证的比例。
class IdCardService {
  static const widthMm = 85.6;
  static const heightMm = 54.0;
  static const aspectRatio = widthMm / heightMm;

  /// 相对完整预览画面的坐标；预览采用 contain，不再额外裁切。
  static Rect guideRect(double previewAspectRatio) {
    final width = math.min(0.86, 0.72 * aspectRatio / previewAspectRatio);
    final height = width * previewAspectRatio / aspectRatio;
    return Rect.fromCenter(
      center: const Offset(0.5, 0.5),
      width: width,
      height: height,
    );
  }

  /// 照片和视频预览可能分别是 4:3、16:9，先对齐中心视野再映射外框。
  static Rect captureRect(Size photoSize, double previewAspectRatio) {
    final photoAspect = photoSize.width / photoSize.height;
    final visibleWidth = photoAspect > previewAspectRatio
        ? photoSize.height * previewAspectRatio
        : photoSize.width;
    final visibleHeight = photoAspect > previewAspectRatio
        ? photoSize.height
        : photoSize.width / previewAspectRatio;
    final guide = guideRect(previewAspectRatio);
    return Rect.fromLTWH(
      (photoSize.width - visibleWidth) / 2 + guide.left * visibleWidth,
      (photoSize.height - visibleHeight) / 2 + guide.top * visibleHeight,
      guide.width * visibleWidth,
      guide.height * visibleHeight,
    );
  }

  /// 在后台 isolate 中调用，避免高分辨率照片解码阻塞取景界面。
  static Uint8List cropCapture(Uint8List bytes, double previewAspectRatio) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) throw const FormatException('照片读取失败，请重新拍摄');
    final photo = img.bakeOrientation(decoded);
    final crop = captureRect(
      Size(photo.width.toDouble(), photo.height.toDouble()),
      previewAspectRatio,
    );
    var result = img.copyCrop(
      photo,
      x: crop.left.round(),
      y: crop.top.round(),
      width: crop.width.round(),
      height: crop.height.round(),
    );
    if (result.width > 1600) {
      result = img.copyResize(
        result,
        width: 1600,
        interpolation: img.Interpolation.cubic,
      );
    }
    return Uint8List.fromList(img.encodeJpg(result, quality: 95));
  }

  /// 正反面按实际尺寸居中放在同一张 A4 上；不把界面的边框和文字印上去。
  static Future<Uint8List> buildPdf(Uint8List front, Uint8List back) {
    final pdf = pw.Document();
    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Center(
          child: pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            children: [
              for (var index = 0; index < 2; index++) ...[
                if (index > 0) pw.SizedBox(height: 20 * PdfPageFormat.mm),
                pw.Image(
                  pw.MemoryImage(index == 0 ? front : back),
                  width: widthMm * PdfPageFormat.mm,
                  height: heightMm * PdfPageFormat.mm,
                  fit: pw.BoxFit.fill,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return pdf.save();
  }
}
