import 'package:pdf/pdf.dart';

/// 常用纸张尺寸（单位：毫米）。
enum PaperSize {
  a3('A3', 297, 420),
  a4('A4', 210, 297),
  a5('A5', 148, 210),
  b5('B5', 176, 250),
  letter('Letter', 215.9, 279.4),
  legal('Legal', 215.9, 355.6),
  photo4x6('4×6 照片', 101.6, 152.4),
  photo5x7('5×7 照片', 127, 177.8),
  custom('自定义', 210, 297);

  const PaperSize(this.label, this.widthMm, this.heightMm);

  final String label;
  final double widthMm;
  final double heightMm;

  bool get isCustom => this == PaperSize.custom;

  /// 转为 pdf 包的页面格式；横向时交换宽高。
  PdfPageFormat format({
    bool landscape = false,
    double? customWidthMm,
    double? customHeightMm,
  }) {
    final w = (isCustom ? (customWidthMm ?? widthMm) : widthMm) *
        PdfPageFormat.mm;
    final h = (isCustom ? (customHeightMm ?? heightMm) : heightMm) *
        PdfPageFormat.mm;
    return landscape ? PdfPageFormat(h, w) : PdfPageFormat(w, h);
  }
}
