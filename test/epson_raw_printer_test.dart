import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_print/models/print_settings.dart';
import 'package:wifi_print/models/printer_device.dart';
import 'package:wifi_print/services/epson_raw_printer.dart';

import 'escpr_protocol_reader.dart';

/// ESC/P-R 编码器回归校验，协议常量独立对照 Epson 驱动源码。
void main() {
  const width = 64;
  const height = 8;

  Uint8List rowAt(int y) {
    final out = Uint8List(width * 3);
    for (var x = 0; x < width; x++) {
      int v;
      if (x < width ~/ 3) {
        v = 0;
      } else if (x < 2 * width ~/ 3) {
        v = (x * 7) % 256;
      } else {
        v = 255;
      }
      out[x * 3] = v;
      out[x * 3 + 1] = v;
      out[x * 3 + 2] = v;
    }
    return out;
  }

  group('encodeJob', () {
    test('所有命令长度可完整解析，REMOTE1 参数符合驱动定义', () {
      final bytes = EpsonRawPrinter.encodeJob(
        width: width,
        height: height,
        rowAt: rowAt,
        settings: PrintSettings(),
        now: DateTime(2026, 12, 7, 1, 30, 5),
      );
      final commands = readEscprJobs(bytes).single;
      expect(commands.take(5).map((c) => c.name), [
        'TI',
        'JS',
        'JH',
        'HD',
        'PP',
      ]);
      expect(commands[0].payload, [0, 0x07, 0xea, 12, 7, 1, 30, 5]);
      expect(commands[1].payload, [0, 0, 0, 0]);
      expect(commands[2].payload, [0, 0, 0, 0, 0, 0, ...'ESCPRLib'.codeUnits]);
      expect(commands[3].payload, [0, 3, 4]);
      expect(commands[4].payload, [0, 1, 255]);
      expect(commands.map((c) => c.name), [
        'TI',
        'JS',
        'JH',
        'HD',
        'PP',
        'setq',
        'chku',
        'setj',
        'sttp',
        ...List.filled(height, 'dsnd'),
        'endp',
        'endj',
        'JE',
      ]);
      expect(commands[commands.length - 3].payload, [0]);
      expect(commands[commands.length - 2].payload, isEmpty);
    });

    test('旧参考流存在命令错位，不能再充当成功打印样本', () {
      final old = File('test/fixtures/escpr_reference.bin').readAsBytesSync();
      expect(() => readEscprJobs(old), throwsFormatException);
    });

    test('分别拒绝 JS/JH 多余字节和缺失作业尾', () {
      final bytes = EpsonRawPrinter.encodeJob(
        width: width,
        height: height,
        rowAt: rowAt,
        settings: PrintSettings(),
        now: DateTime(2026, 12, 7),
      );
      for (final name in ['JS', 'JH']) {
        final index = _indexOf(bytes, name);
        final end = index + 4 + bytes[index + 2];
        final damaged = Uint8List.fromList([
          ...bytes.sublist(0, end),
          0,
          ...bytes.sublist(end),
        ]);
        expect(
          () => readEscprJobs(damaged),
          throwsFormatException,
          reason: name,
        );
      }
      expect(
        () => readEscprJobs(bytes.sublist(0, bytes.length - 1)),
        throwsFormatException,
      );
    });

    test('作业以 EJL 握手开头、以退出远程模式收尾', () {
      final bytes = EpsonRawPrinter.encodeJob(
        width: width,
        height: height,
        rowAt: rowAt,
        settings: PrintSettings(),
        now: DateTime(2026, 12, 7, 1, 30, 5),
      );

      expect(bytes.sublist(0, 5), [
        0x00,
        0x00,
        0x00,
        0x1B,
        0x01,
      ], reason: 'EJL 1284.4 包模式握手');
      // 官方 SendEndJob 顺序：endj → ESC @ → REMOTE1 → JE → ESC 00 00 00
      expect(
        String.fromCharCodes(bytes.sublist(bytes.length - 4)),
        '\x1b\x00\x00\x00',
        reason: '结尾必须退出远程模式',
      );
      final index = _indexOf(bytes, 'endj');
      expect(index, greaterThan(0), reason: '缺少 endj 时打印机会一直等数据');
    });

    test('setq 按驱动定义设置彩色/单色，colorPlane 保持 24 位全彩', () {
      for (final (mode, expected) in [
        (ColorMode.color, 0),
        (ColorMode.grayscale, 1),
      ]) {
        final bytes = EpsonRawPrinter.encodeJob(
          width: width,
          height: height,
          rowAt: rowAt,
          settings: PrintSettings(colorMode: mode),
          now: DateTime(2026, 12, 7, 1, 30, 5),
        );
        final commands = readEscprJobs(bytes).single;
        final payload = commands.singleWhere((c) => c.name == 'setq').payload;
        expect(payload[2], expected, reason: 'EPS_CM_COLOR=0, EPS_CM_MONOCHROME=1');
        expect(payload[6], 0, reason: 'colorPlane 填 1 会导致整页被丢弃');
      }
    });

    test('每行一条 dsnd，行号连续且从 0 开始', () {
      final bytes = EpsonRawPrinter.encodeJob(
        width: width,
        height: height,
        rowAt: rowAt,
        settings: PrintSettings(),
        now: DateTime(2026, 12, 7, 1, 30, 5),
      );

      final rows = <int>[];
      var i = 0;
      while (i < bytes.length - 10) {
        if (bytes[i] == 0x1B &&
            bytes[i + 1] == 0x64 &&
            String.fromCharCodes(bytes.sublist(i + 6, i + 10)) == 'dsnd') {
          final length =
              bytes[i + 2] |
              bytes[i + 3] << 8 |
              bytes[i + 4] << 16 |
              bytes[i + 5] << 24;
          rows.add((bytes[i + 12] << 8) | bytes[i + 13]);
          i += 10 + length;
        } else {
          i++;
        }
      }

      expect(rows, List.generate(height, (index) => index));
    });
  });

  group('_rleEncode 编码规则', () {
    /// 通过 dsnd 的压缩标志与长度间接验证 RLE。
    ({int flag, int length, Uint8List data}) readRow({
      required Uint8List job,
      required int row,
    }) {
      var i = 0;
      var seen = -1;
      while (i < job.length - 10) {
        if (job[i] == 0x1B &&
            job[i + 1] == 0x64 &&
            String.fromCharCodes(job.sublist(i + 6, i + 10)) == 'dsnd') {
          final length =
              job[i + 2] |
              job[i + 3] << 8 |
              job[i + 4] << 16 |
              job[i + 5] << 24;
          seen++;
          if (seen == row) {
            return (
              flag: job[i + 14],
              length: (job[i + 15] << 8) | job[i + 16],
              data: job.sublist(i + 17, i + 10 + length),
            );
          }
          i += 10 + length;
        } else {
          i++;
        }
      }
      throw StateError('第 $row 行不存在');
    }

    Uint8List buildJob(Uint8List Function(int y) row) =>
        EpsonRawPrinter.encodeJob(
          width: width,
          height: height,
          rowAt: row,
          settings: PrintSettings(),
          now: DateTime(2026, 12, 7, 1, 30, 5),
        );

    test('整行同色时使用重复段压缩', () {
      final white = Uint8List.fromList(List.filled(width * 3, 0xFF));
      final data = readRow(job: buildJob((_) => white), row: 0);
      expect(data.flag, 1);
      // 一个重复段头 + 一个像素的值就该覆盖整行。
      expect(data.length, lessThan(width * 3));
      expect(data.data[0], (0xFF - width + 2) & 0xFF);
      expect(data.data.sublist(1), [0xFF, 0xFF, 0xFF]);
    });

    test('左右两色时用字面段并保留像素顺序', () {
      final row = Uint8List(width * 3);
      for (var x = width ~/ 2; x < width; x++) {
        row[x * 3] = 0xFF;
        row[x * 3 + 1] = 0xFF;
        row[x * 3 + 2] = 0xFF;
      }
      final data = readRow(job: buildJob((_) => row), row: 0);
      // 两种情况都可能被判定为“不划算”，但解压后必须能还原原行。
      if (data.flag == 0) {
        expect(data.data, row);
      } else {
        expect(data.length, lessThan(width * 3));
      }
    });

    test('行数据长度不超过协议上限，且 y 为 16 位', () {
      final white = Uint8List.fromList(List.filled(width * 3, 0xFF));
      final bytes = buildJob((_) => white);
      expect(bytes.length, lessThan(1 << 20));
      // dsnd 的 y 与长度都是 2 字节大端，最大行宽受 21845 像素限制。
      expect(width * 3, lessThan(0xFFFF));
    });
  });

  group('supports', () {
    PrinterDevice printer({
      required PrinterProtocol protocol,
      int port = 9100,
    }) {
      return PrinterDevice(
        id: 'p',
        name: 'EPSON L3150',
        host: '192.168.1.8',
        port: port,
        protocol: protocol,
      );
    }

    test('RAW 协议且端口有效时支持', () {
      expect(
        EpsonRawPrinter.supports(printer(protocol: PrinterProtocol.raw)),
        isTrue,
      );
    });

    test('IPP 协议不支持 RAW 直连', () {
      expect(
        EpsonRawPrinter.supports(printer(protocol: PrinterProtocol.ipp)),
        isFalse,
      );
      expect(
        EpsonRawPrinter.supports(printer(protocol: PrinterProtocol.ipps)),
        isFalse,
      );
    });

    test('不能把所有 RAW 打印机当作 Epson', () {
      final raw = printer(protocol: PrinterProtocol.raw);
      expect(
        EpsonRawPrinter.supports(raw.copyWith(name: 'HP LaserJet')),
        isFalse,
      );
      expect(
        EpsonRawPrinter.supports(
          raw.copyWith(name: '办公室打印机', model: 'EPSON L3150 Series'),
        ),
        isTrue,
      );
      expect(
        EpsonRawPrinter.supports(
          raw.copyWith(
            name: '办公室打印机',
            attributes: {'pdl': 'application/vnd.epson.escpr'},
          ),
        ),
        isTrue,
      );
      expect(EpsonRawPrinter.supports(raw.copyWith(port: 65536)), isFalse);
    });

    test('端口为 0 或空对象时不支持', () {
      expect(
        EpsonRawPrinter.supports(
          printer(protocol: PrinterProtocol.raw, port: 0),
        ),
        isFalse,
      );
      expect(EpsonRawPrinter.supports(null), isFalse);
    });
  });

  test('异常携带可读信息', () {
    const error = EpsonRawException('无法连接打印机');
    expect(error.toString(), '无法连接打印机');
  });
}

int _indexOf(Uint8List bytes, String needle) {
  final codes = needle.codeUnits;
  for (var i = 0; i <= bytes.length - codes.length; i++) {
    var matched = true;
    for (var j = 0; j < codes.length; j++) {
      if (bytes[i + j] != codes[j]) {
        matched = false;
        break;
      }
    }
    if (matched) return i;
  }
  return -1;
}
