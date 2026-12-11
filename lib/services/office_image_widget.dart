import 'dart:math' as math;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/office_content.dart';
import 'wmf_parser.dart';

/// One renderer for preview and print: both consume the same generated PDF.
pw.Widget officeImageWidget(
  OfficeImage image,
  pw.Font mathFont,
  pw.Font cjkFont,
) {
  if (!image.isWmf) {
    return pw.Image(
      pw.MemoryImage(image.bytes),
      width: image.width,
      height: image.height,
      fit: pw.BoxFit.fill,
    );
  }
  final WmfPicture picture;
  try {
    picture = const WmfParser().parse(image.bytes);
  } on FormatException {
    throw const FormatException('此 Word 的公式图像损坏或暂不支持，请在 Word 中另存为 PDF 后打印。');
  }
  return pw.LayoutBuilder(
    builder: (context, constraints) {
      final scale = math.min(1.0, constraints!.maxWidth / image.width);
      final width = image.width * scale, height = image.height * scale;
      final sx = width / picture.width, sy = height / picture.height;
      final symbol =
          context.document.fonts.whereType<_WmfSymbolFont>().firstOrNull ??
          _WmfSymbolFont(context.document);
      final regular = pw.Font.times().getFont(context);
      final italic = pw.Font.timesItalic().getFont(context);
      final bold = pw.Font.timesBold().getFont(context);
      final boldItalic = pw.Font.timesBoldItalic().getFont(context);
      final mathPdf = mathFont.getFont(context);
      final cjkPdf = cjkFont.getFont(context);
      PdfColor color(int rgb) => PdfColor(
        (rgb & 255) / 255,
        ((rgb >> 8) & 255) / 255,
        ((rgb >> 16) & 255) / 255,
      );

      return pw.CustomPaint(
        size: PdfPoint(width, height),
        painter: (canvas, size) {
          for (final command in picture.commands) {
            switch (command) {
              case WmfPath():
                if (command.points.isEmpty) continue;
                canvas.saveContext();
                canvas.moveTo(
                  command.points.first.x * sx,
                  height - command.points.first.y * sy,
                );
                for (final point in command.points.skip(1)) {
                  canvas.lineTo(point.x * sx, height - point.y * sy);
                }
                if (command.closed) canvas.closePath();
                if (command.fill != null) {
                  canvas.setFillColor(color(command.fill!));
                }
                if (command.stroke != null) {
                  canvas.setStrokeColor(color(command.stroke!));
                  canvas.setLineWidth(math.max(command.width * sx, 0.25));
                }
                if (command.fill != null && command.stroke != null) {
                  canvas.fillAndStrokePath();
                } else if (command.fill != null) {
                  canvas.fillPath();
                } else if (command.stroke != null) {
                  canvas.strokePath();
                }
                canvas.restoreContext();
              case WmfText():
                final face = command.font.face;
                if (!const {
                  'Times New Roman',
                  'Symbol',
                  'MT Extra',
                  'Euclid Math One',
                  'Symbol Tiger Expert',
                  'ËÎÌå',
                  '·ÂËÎ',
                }.contains(face)) {
                  throw const FormatException('此公式包含暂不支持的字体，请另存为 PDF 后打印。');
                }
                final isSymbol =
                    face == 'Symbol' ||
                    face == 'MT Extra' ||
                    face == 'Symbol Tiger Expert';
                final isCjk = face == 'ËÎÌå' || face == '·ÂËÎ';
                final font = isCjk
                    ? cjkPdf
                    : face == 'Euclid Math One'
                    ? mathPdf
                    : isSymbol
                    ? symbol
                    : command.font.bold
                    ? (command.font.italic ? boldItalic : bold)
                    : (command.font.italic ? italic : regular);
                final fontSize = command.font.height * sy;
                var x = command.x * sx;
                var y = height - command.y * sy;
                // GDI TA_BASELINE = 24, TA_BOTTOM = 8; otherwise coordinates are top-aligned.
                if ((command.align & 24) == 0) y -= font.ascent * fontSize;
                if ((command.align & 24) == 8) y -= font.descent * fontSize;
                final glyphs = <({int code, int bytes})>[];
                for (var i = 0; i < command.codes.length; i++) {
                  var code = command.codes[i], count = 1;
                  if (face == 'MT Extra') {
                    code = switch (code) {
                      0x49 => 0xc7,
                      0x55 => 0xc8,
                      _ => throw const FormatException(
                        '此公式包含暂不支持的 MathType 符号，请另存为 PDF。',
                      ),
                    };
                  } else if (face == 'Euclid Math One') {
                    // MathType's complement operator, not an ordinary Latin C.
                    if (code != 0xf0) {
                      throw const FormatException('此公式包含暂不支持的花体符号，请另存为 PDF。');
                    }
                    code = 0x2201;
                  } else if (face != 'Times New Roman' &&
                      !isSymbol &&
                      code >= 128) {
                    // GBK A84F = divides/vertical set separator, used by old Chinese Word.
                    if (code == 0xa8 &&
                        i + 1 < command.codes.length &&
                        command.codes[i + 1] == 0x4f) {
                      // Keep the full-em Chinese glyph and its side bearings.
                      // Replacing it with Times '|' moves the ink left onto x.
                      code = 0x2223;
                      count = 2;
                      i++;
                    } else {
                      throw const FormatException('此公式包含暂不支持的旧字体符号，请另存为 PDF。');
                    }
                  }
                  glyphs.add((code: code, bytes: count));
                }
                final widths = <double>[];
                var index = 0;
                for (final glyph in glyphs) {
                  widths.add(
                    command.advances.isEmpty
                        ? font.glyphMetrics(glyph.code).width * fontSize
                        : command.advances
                                  .skip(index)
                                  .take(glyph.bytes)
                                  .fold<double>(0, (a, b) => a + b) *
                              sx,
                  );
                  index += glyph.bytes;
                }
                final textWidth = widths.fold<double>(0, (a, b) => a + b);
                if ((command.align & 6) == 6) x -= textWidth / 2;
                if ((command.align & 6) == 2) x -= textWidth;
                canvas.setFillColor(color(command.color));
                for (var i = 0; i < glyphs.length; i++) {
                  canvas.drawString(
                    font,
                    fontSize,
                    String.fromCharCode(glyphs[i].code),
                    x,
                    y,
                  );
                  x += widths[i];
                }
            }
          }
        },
      );
    },
  );
}

/// PDF's Symbol font uses its own byte encoding, not WinAnsi. The generic
/// Type1 wrapper sets WinAnsi for all fonts, which corrupts Greek/operators.
class _WmfSymbolFont extends PdfFont {
  // The metrics delegate also needs the document before super construction.
  // ignore: use_super_parameters
  _WmfSymbolFont(PdfDocument document)
    : _metrics = PdfFont.symbol(document),
      super.create(document, subtype: '/Type1') {
    params['/BaseFont'] = const PdfName('/Symbol');
  }

  final PdfFont _metrics;
  @override
  String get fontName => 'Symbol';
  @override
  double get ascent => _metrics.ascent;
  @override
  double get descent => _metrics.descent;
  @override
  int get unitsPerEm => 1000;
  @override
  PdfFontMetrics glyphMetrics(int charCode) => _metrics.glyphMetrics(charCode);
  @override
  bool isRuneSupported(int charCode) => charCode >= 0 && charCode < 256;
  @override
  void prepare() {
    super.prepare();
    params.values.remove('/Encoding');
  }
}
