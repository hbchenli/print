import 'dart:convert';
import 'dart:typed_data';

/// MathType 的 WMF 预览图。保留字形坐标而不是把公式转成普通文字，
/// 因此分数、上下标、伸缩括号和根号不会丢失位置关系。
class WmfPicture {
  const WmfPicture(this.width, this.height, this.commands);

  final double width;
  final double height;
  final List<WmfCommand> commands;
}

sealed class WmfCommand {
  const WmfCommand();
}

class WmfText extends WmfCommand {
  const WmfText(
    this.x,
    this.y,
    this.codes,
    this.advances,
    this.font,
    this.color,
    this.align,
  );

  final double x, y;
  final List<int> codes;
  final List<double> advances;
  final WmfFont font;
  final int color, align;
}

class WmfPath extends WmfCommand {
  const WmfPath(
    this.points,
    this.width,
    this.stroke, {
    this.fill,
    this.closed = false,
  });

  final List<({double x, double y})> points;
  final double width;
  final int? stroke, fill;
  final bool closed;
}

class WmfFont {
  const WmfFont(
    this.face,
    this.height, {
    this.bold = false,
    this.italic = false,
  });

  final String face;
  final double height;
  final bool bold, italic;
}

class _Pen {
  const _Pen(this.width, this.color);
  final double width;
  final int? color;
}

class _Brush {
  const _Brush(this.color);
  final int? color;
}

class WmfParser {
  const WmfParser();

  WmfPicture parse(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    void need(int offset, int count) {
      if (offset < 0 || offset + count > bytes.length) {
        throw const FormatException('公式图像已损坏');
      }
    }

    int u16(int p) {
      need(p, 2);
      return data.getUint16(p, Endian.little);
    }

    int i16(int p) {
      need(p, 2);
      return data.getInt16(p, Endian.little);
    }

    int u32(int p) {
      need(p, 4);
      return data.getUint32(p, Endian.little);
    }

    var offset = 0;
    var originX = 0.0, originY = 0.0, width = 0.0, height = 0.0;
    if (u32(0) == 0x9ac6cdd7) {
      originX = i16(6).toDouble();
      originY = i16(8).toDouble();
      width = i16(10) - originX;
      height = i16(12) - originY;
      offset = 22;
    }
    if (u16(offset + 2) != 9) throw const FormatException('不支持的公式图像');
    final objectLimit = u16(offset + 10);
    offset += 18;
    final objects = <int, Object>{};
    void allocate(Object object) {
      var i = 0;
      while (objects.containsKey(i)) {
        i++;
      }
      if (i >= objectLimit) throw const FormatException('公式对象表已损坏');
      objects[i] = object;
    }

    var font = const WmfFont('Times New Roman', 240);
    var pen = const _Pen(1, 0);
    var brush = const _Brush(null);
    var x = 0.0, y = 0.0, color = 0, align = 0;
    final commands = <WmfCommand>[];
    var eof = false;
    while (offset + 6 <= bytes.length) {
      final size = u32(offset) * 2;
      final function = u16(offset + 4);
      if (size < 6) throw const FormatException('公式绘图指令已损坏');
      need(offset, size);
      final p = offset + 6;
      final end = offset + size;
      void params(int count) {
        if (p + count > end) throw const FormatException('公式绘图参数已损坏');
      }

      if (function == 0) {
        eof = true;
        break;
      }
      switch (function) {
        case 0x020b: // SETWINDOWORG, y/x order
          params(4);
          originY = i16(p).toDouble();
          originX = i16(p + 2).toDouble();
        case 0x020c:
          params(4);
          height = i16(p).toDouble();
          width = i16(p + 2).toDouble();
        case 0x02fb: // LOGFONT
          params(18);
          final name = latin1.decode(
            bytes.sublist(p + 18, end).takeWhile((v) => v != 0).toList(),
          );
          allocate(
            WmfFont(
              name,
              i16(p).abs().toDouble(),
              bold: i16(p + 8) >= 700,
              italic: bytes[p + 10] != 0,
            ),
          );
        case 0x02fa:
          params(10);
          allocate(
            _Pen(
              i16(p + 2).abs().toDouble(),
              u16(p) == 5 ? null : u32(p + 6) & 0xffffff,
            ),
          );
        case 0x02fc:
          params(8);
          allocate(_Brush(u16(p) == 1 ? null : u32(p + 2) & 0xffffff));
        case 0x012d:
          params(2);
          final index = u16(p);
          final object = objects[index];
          if (object is WmfFont) font = object;
          if (object is _Pen) pen = object;
          if (object is _Brush) brush = object;
          if (index == 0x8005) brush = const _Brush(null); // NULL_BRUSH
          if (index == 0x8008) pen = const _Pen(0, null); // NULL_PEN
        case 0x01f0:
          params(2);
          objects.remove(u16(p));
        case 0x0209:
          params(4);
          color = u32(p) & 0xffffff;
        case 0x012e:
          params(2);
          align = u16(p);
        case 0x0214:
          params(4);
          y = i16(p).toDouble();
          x = i16(p + 2).toDouble();
        case 0x0213:
          params(4);
          final nx = i16(p + 2).toDouble(), ny = i16(p).toDouble();
          commands.add(
            WmfPath(
              [
                (x: x - originX, y: y - originY),
                (x: nx - originX, y: ny - originY),
              ],
              pen.width,
              pen.color,
            ),
          );
          x = nx;
          y = ny;
        case 0x0324: // POLYGON
        case 0x0325: // POLYLINE
          params(2);
          final count = u16(p);
          params(2 + count * 4);
          commands.add(
            WmfPath(
              [
                for (var i = 0; i < count; i++)
                  (
                    x: i16(p + 2 + i * 4) - originX,
                    y: i16(p + 4 + i * 4) - originY,
                  ),
              ],
              pen.width,
              pen.color,
              fill: function == 0x0324 ? brush.color : null,
              closed: function == 0x0324,
            ),
          );
        case 0x0a32: // EXTTEXTOUT (ANSI, optional clipping rect and Dx array)
          params(8);
          final count = u16(p + 4), flags = u16(p + 6);
          final start = p + 8 + ((flags & 6) != 0 ? 8 : 0);
          if (start + count > end) throw const FormatException('公式文字已损坏');
          final dx = start + ((count + 1) & ~1);
          final advances = <double>[];
          if (dx + count * 2 <= end) {
            for (var i = 0; i < count; i++) {
              advances.add(i16(dx + i * 2).toDouble());
            }
          }
          commands.add(
            WmfText(
              (align & 1) != 0 ? x - originX : i16(p + 2) - originX,
              (align & 1) != 0 ? y - originY : i16(p) - originY,
              bytes.sublist(start, start + count),
              advances,
              font,
              color,
              align,
            ),
          );
          if ((align & 1) != 0) x += advances.fold<double>(0, (a, b) => a + b);
        case 0x0102: // background mode (formula background stays transparent)
        case 0x0201: // background color
        case 0x0231: // text justification
        case 0x0626: // MathType application data, not drawing instructions
        case 0x0103: // mapping mode
        case 0x0106: // polygon fill mode
          break;
        default:
          // Never silently print a partially understood formula.
          throw FormatException(
            '暂不支持此公式图像的绘图指令（${function.toRadixString(16)}）',
          );
      }
      offset = end;
    }
    if (!eof) throw const FormatException('公式图像不完整');
    if (width <= 0 || height <= 0 || commands.isEmpty) {
      throw const FormatException('公式图像为空或尺寸无效');
    }
    return WmfPicture(width, height, commands);
  }
}
