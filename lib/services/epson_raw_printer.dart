import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';

import '../models/print_settings.dart';
import '../models/printer_device.dart';

/// Epson ESC/P-R 直连打印（RAW 9100）。
///
/// 入门级 Epson 喷墨机（L3150 / L3110 等 EcoTank 系列）的固件里没有
/// IPP / AirPrint 模块：631 端口直接拒绝连接，只开放 9100 原始数据流。
/// 这类机器无法通过 Android Print Framework 或 iOS AirPrint 打印，
/// 只能用厂商私有协议，也就是 ESC/P-R。
///
/// 协议命令和作业结束顺序参考 Epson Linux 驱动
/// `epson-inkjet-printer-escpr/lib/epson-escpr-api.c`。
/// TCP 发送完成不代表打印机已接受作业或完成出纸。
///
/// 命令结构：
/// ```
/// ESC + 命令字节 + 参数长度(4B 小端) + 4 字符命令名 + 参数
/// ```
///
/// 作业流程（与官方驱动一致）：
/// ```
/// EJL 握手 → 复位 → 远程模式 → TI/JS/JH/HD/PP → 退出远程
/// → ESCPR 模式 → setq(质量) → chku
/// → 每页[ setj(页面) → sttp(开始页) → dsnd × N(光栅行) → endp(结束页) ]
/// → endj → 复位 → 远程模式 → JE(结束作业) → 退出远程
/// ```
///
/// 踩过的坑：
/// * `setq` 的 colorPlane 必须是 0（24 位全彩）。填 1 会切到 256 色索引
///   模式，光栅数据无法解析，打印机会静默丢弃整个作业，只吐一张白纸。
/// * 命令字节和 4 字符命令名是两套值：开始页 `ESC 'p' "sttp"`，
///   结束页 `ESC 'p' "endp"`，结束作业 `ESC 'j' "endj"`。
/// * 光栅是 RGB 三字节一像素，行内用 Epson 变体 RLE 压缩。
/// * 多页共用一个作业头，每页重新下发 setj，不能为每页都做一次握手。
class EpsonRawPrinter {
  EpsonRawPrinter({
    this.timeout = const Duration(seconds: 20),
    this.sendTimeout = const Duration(minutes: 2),
    this.dpi = 360,
  });

  /// 建立连接的等待时间。
  final Duration timeout;

  /// 每块数据等待本地发送队列排空的上限；打印机处理页面时可能暂停接收。
  /// 每块成功后重新计时，不限制整个文件的总发送时间。
  final Duration sendTimeout;

  /// 光栅化分辨率。360 与 setj 中 resolution=0 对应。
  final double dpi;

  static const int _bpp = 3;

  /// 是否可以用 RAW 直连打印这台打印机。
  static bool supports(PrinterDevice? printer) {
    if (printer == null ||
        printer.protocol != PrinterProtocol.raw ||
        printer.port <= 0 ||
        printer.port > 65535) {
      return false;
    }
    return _isEpson(printer);
  }

  /// Some Epson devices advertise only the legacy LPD service on port 515,
  /// although their verified ESC/P-R endpoint is RAW on port 9100. Use that
  /// endpoint only for an identified Epson LPD printer; never send ESC/P-R to
  /// an arbitrary LPD device.
  static PrinterDevice? asRawEndpoint(PrinterDevice? printer) {
    if (printer == null) return null;
    if (supports(printer)) return printer;
    if (printer.protocol != PrinterProtocol.lpd ||
        printer.port != 515 ||
        !_isEpson(printer)) {
      return null;
    }
    return printer.copyWith(protocol: PrinterProtocol.raw, port: 9100);
  }

  static bool _isEpson(PrinterDevice printer) {
    // RAW 只是传输方式，不能向 HP / Brother 等设备发送 Epson 私有协议。
    final identity = [
      printer.name,
      printer.model ?? '',
      for (final entry in printer.attributes.entries)
        if (const {
          'ty',
          'usb_mfg',
          'mfg',
          'manufacturer',
          'usb_mdl',
          'product',
          'pdl',
          'cmd',
        }.contains(entry.key.toLowerCase()))
          entry.value,
    ].join(' ');
    return RegExp(
      r'\bepson\b|\besc/?p-?r\b',
      caseSensitive: false,
    ).hasMatch(identity);
  }

  /// 打印一份 PDF。
  ///
  /// 用 [Printing.raster] 把 PDF 逐页光栅化（原生渲染，中文不会缺字），
  /// 再按 ESC/P-R 发送。逐页处理，同一时刻只有一页位图驻留内存。
  Future<void> printPdf({
    required PrinterDevice printer,
    required Uint8List pdf,
    required PrintSettings settings,
    List<int>? pages,
    void Function(int page, int total)? onProgress,
  }) async {
    if (!supports(printer)) {
      throw const EpsonRawException('该打印机未识别为 Epson ESC/P-R RAW 打印机');
    }
    if (dpi != 360) {
      throw const EpsonRawException('当前 ESC/P-R 编码仅支持 360 dpi');
    }
    debugPrint(
      '[RAW] printPdf 开始: ${printer.host}:${printer.port}, '
      'PDF ${pdf.length} 字节, dpi=$dpi, copies=${settings.copies}',
    );
    final socket = await _connect(printer);
    debugPrint('[RAW] TCP 连接成功');
    Object? receiveError;
    // 排空设备返回的数据，避免双向固件的接收缓冲区积压；不能将这些
    // 未解析的状态字节当作打印完成确认。读取侧的网络错误也必须报告。
    final incoming = socket.listen(
      (_) {},
      onError: (Object error) {
        receiveError = error;
      },
    );

    // 诊断：把实际发给打印机的字节完整落盘，便于与成功样本对比。
    final dump = BytesBuilder(copy: false);

    try {
      final copies = settings.copies.clamp(1, 99);
      var sent = 0;
      for (var copy = 0; copy < copies; copy++) {
        final raster = StreamIterator(
          Printing.raster(pdf, pages: pages, dpi: dpi),
        );
        try {
          if (!await raster.moveNext()) {
            throw const EpsonRawException('PDF 没有可打印的页面');
          }
          // 每份都重新走一遍作业头，避免打印机把连续两份当成一页。
          final header = _jobHeader(now: DateTime.now(), settings: settings);
          debugPrint('[RAW] 作业头 ${header.length} 字节');
          dump.add(header);
          await writeData(socket, header, stage: '第 ${copy + 1} 份作业头');

          // 逐页光栅化：同一时刻只有一页位图驻留内存。
          // 多份时重新栅格化，而不是缓存所有页（A4 每页约 50 MB）。
          var hasNext = true;
          while (hasNext) {
            final page = raster.current;
            debugPrint(
              '[RAW] 第 ${sent + 1} 页栅格化: ${page.width}×${page.height}',
            );
            if (page.width > 21845 || page.height > 65535) {
              throw EpsonRawException(
                '页面尺寸过大（${page.width}×${page.height}），无法通过 RAW 发送',
              );
            }
            final pageData = _pageCommands(page, settings: settings);
            debugPrint('[RAW] 第 ${sent + 1} 页命令 ${pageData.length} 字节, 开始发送');
            dump.add(pageData);
            await writeData(socket, pageData, stage: '第 ${sent + 1} 页');
            // endp 的 0 表示最后一页，不能给多页作业的每一页都发送 0。
            hasNext = await raster.moveNext();
            final endPage = _endPage(hasNext ? 1 : 0);
            dump.add(endPage);
            await writeData(socket, endPage, stage: '第 ${sent + 1} 页结束');
            debugPrint('[RAW] 第 ${sent + 1} 页发送完成');
            sent++;
            onProgress?.call(sent, 0);
          }

          debugPrint('[RAW] 发送作业尾 ${_jobFooter.length} 字节');
          dump.add(_jobFooter);
          await writeData(socket, _jobFooter, stage: '第 ${copy + 1} 份作业结束');
        } finally {
          await raster.cancel();
        }
      }

      // 诊断落盘：实际发送的 ESC/P-R 字节流。
      // 用 getExternalStorageDirectory 拿到 app 自己的外部目录（无需权限）。
      try {
        final dir = await getExternalStorageDirectory();
        if (dir != null) {
          final file = File('${dir.path}/escpr_dump.bin');
          await file.writeAsBytes(dump.toBytes());
          debugPrint('[RAW] 已 dump ${dump.length} 字节到 ${file.path}');
        } else {
          debugPrint('[RAW] dump 失败: 拿不到外部目录');
        }
      } catch (e) {
        debugPrint('[RAW] dump 失败: $e');
      }

      debugPrint('[RAW] 全部发送完成，关闭 socket');
      try {
        await socket.close().timeout(sendTimeout);
      } on TimeoutException {
        debugPrint('[RAW] 关闭发送连接超时，作业数据已交给本地发送队列');
        throw const EpsonRawException('打印数据已发送，但连接未正常结束。请先检查是否已出纸，避免重复打印。');
      }
      if (receiveError != null) {
        throw EpsonRawException('打印连接异常：$receiveError');
      }
      debugPrint('[RAW] socket 已关闭，打印数据发送结束（未确认出纸）');
    } on SocketException catch (error) {
      debugPrint('[RAW] SocketException: ${error.message}');
      throw EpsonRawException(
        '无法连接打印机 ${printer.host}:${printer.port}：${error.message}',
      );
    } catch (error) {
      debugPrint('[RAW] 其他异常: $error');
      rethrow;
    } finally {
      socket.destroy();
      await incoming.cancel();
    }
  }

  /// 限速分块写入。
  ///
  /// flush 只保证数据交给底层 socket，不是打印机的作业确认。
  /// TCP 本身有流控；分块写入可避免一次向本地发送队列添加整页数据。
  @visibleForTesting
  Future<void> writeData(
    IOSink socket,
    Uint8List data, {
    required String stage,
  }) async {
    final elapsed = Stopwatch()..start();
    var nextLogAt = 256 * 1024;
    for (var offset = 0; offset < data.length; offset += _chunkSize) {
      final end = offset + _chunkSize < data.length
          ? offset + _chunkSize
          : data.length;
      socket.add(Uint8List.sublistView(data, offset, end));
      try {
        await socket.flush().timeout(sendTimeout);
      } on TimeoutException {
        debugPrint(
          '[RAW] $stage 发送停顿: flushed=$offset/${data.length}, '
          'pending=${end - offset}, elapsed=${elapsed.elapsedMilliseconds}ms, '
          'stallLimit=${sendTimeout.inMilliseconds}ms',
        );
        // 当前块可能已部分发送，不能重发该块或自动重试整个作业。
        throw EpsonRawException(
          '$stage发送超时，打印机长时间未继续接收数据。请检查缺纸、卡纸或报错状态，'
          '确认是否已出纸后再重试。',
        );
      }
      if (end >= nextLogAt || end == data.length) {
        debugPrint(
          '[RAW] $stage 本地发送队列已排空 $end/${data.length} 字节, '
          '${elapsed.elapsedMilliseconds}ms（未确认出纸）',
        );
        nextLogAt = end + 256 * 1024;
      }
      await Future<void>.delayed(_chunkDelay);
    }
  }

  /// 每次写入的字节数。
  static const int _chunkSize = 32 * 1024;

  /// 块间隔，给打印机留出处理时间。
  static const Duration _chunkDelay = Duration(milliseconds: 2);

  Future<Socket> _connect(PrinterDevice printer) async {
    final target = '${printer.host}:${printer.port}';
    Object? last;

    // 打印机休眠后第一次连接经常被拒绝，重试一次往往就成功。
    for (var attempt = 0; attempt < _connectAttempts; attempt++) {
      try {
        return await Socket.connect(
          printer.host,
          printer.port,
          timeout: timeout,
        );
      } on SocketException catch (error) {
        last = error;
        if (attempt + 1 < _connectAttempts) {
          await Future<void>.delayed(const Duration(milliseconds: 600));
        }
      }
    }

    final error = last;
    final message = error is SocketException ? error.message : '$error';
    final hint = message.contains('route') || message.contains('down')
        ? '打印机可能已关机或不在同一 Wi-Fi。'
        : '请确认打印机已开机并连到同一个 Wi-Fi。';
    throw EpsonRawException('无法连接打印机 $target：$message。$hint');
  }

  static const int _connectAttempts = 2;

  // ------------------------------------------------------------ 作业组装

  /// 作业头：握手 + 进入 ESC/P-R 模式 + 质量参数。
  Uint8List _jobHeader({
    required DateTime now,
    required PrintSettings settings,
  }) {
    final out = BytesBuilder(copy: false)
      ..add(_ejlEnter)
      ..add(_printerReset)
      ..add(_enterRemote)
      ..add(_remoteTi(now))
      ..add(_remoteJs)
      ..add(_remoteJh)
      ..add(_remoteHd)
      ..add(_remotePp)
      ..add(_exitRemote)
      ..add(_escprMode)
      ..add(_setq(settings: settings))
      ..add(_chku);
    return out.toBytes();
  }

  /// 单页数据：setj → sttp → 光栅行。endp 在确定是否还有下一页后发送。
  Uint8List _pageCommands(PdfRaster page, {required PrintSettings settings}) {
    final out = BytesBuilder(copy: false)
      ..add(_setj(page.width, page.height))
      ..add(_startPage);

    final rgba = page.pixels;
    final width = page.width;
    final rowBytes = width * _bpp;
    final row = Uint8List(rowBytes);
    final grayscale = settings.colorMode == ColorMode.grayscale;

    /// PDF 光栅化的空白背景是透明像素 (r=0,g=0,b=0,a=0)，
    /// 直接取 RGB 会把整页当纯黑发出去。必须先按 alpha 合成到白底。
    int blend(int color, int alpha) =>
        alpha >= 255 ? color : (color * alpha + 255 * (255 - alpha)) ~/ 255;

    for (var y = 0; y < page.height; y++) {
      var src = y * width * 4;
      var dst = 0;
      if (grayscale) {
        for (var x = 0; x < width; x++) {
          final a = rgba[src + 3];
          final r = blend(rgba[src], a);
          final g = blend(rgba[src + 1], a);
          final b = blend(rgba[src + 2], a);
          // 亮度加权，兼顾彩色图转黑白的可读性。
          final v = (r * 299 + g * 587 + b * 114) ~/ 1000;
          row[dst] = v;
          row[dst + 1] = v;
          row[dst + 2] = v;
          src += 4;
          dst += 3;
        }
      } else {
        for (var x = 0; x < width; x++) {
          final a = rgba[src + 3];
          row[dst] = blend(rgba[src], a);
          row[dst + 1] = blend(rgba[src + 1], a);
          row[dst + 2] = blend(rgba[src + 2], a);
          src += 4;
          dst += 3;
        }
      }
      out.add(_dsnd(0, y, row));
    }

    return out.toBytes();
  }

  /// 遵循驱动 SendEndJob() 的单面作业流程。
  /// 必须先用 endj 结束 ESC/P-R，再复位并进入 REMOTE1 发送 JE。
  /// LD 是恢复 NVR 默认值，驱动仅在双面作业结束时发送，并非送纸命令。
  static final Uint8List _jobFooter = Uint8List.fromList([
    ..._escprCommand(0x6A, 'endj', Uint8List(0)),
    ..._printerReset,
    ..._enterRemote,
    ..._remoteJe,
    ..._exitRemote,
  ]);

  /// 组装一份完整作业。仅用于测试与离线校验。
  @visibleForTesting
  static Uint8List encodeJob({
    required int width,
    required int height,
    required Uint8List Function(int y) rowAt,
    required PrintSettings settings,
    required DateTime now,
  }) {
    final printer = EpsonRawPrinter();
    final out = BytesBuilder(copy: false)
      ..add(printer._jobHeader(now: now, settings: settings))
      ..add(_setj(width, height))
      ..add(_startPage);
    for (var y = 0; y < height; y++) {
      out.add(_dsnd(0, y, rowAt(y)));
    }
    out
      ..add(_endPage(0))
      ..add(_jobFooter);
    return out.toBytes();
  }

  // ---------------------------------------------------------------- 命令

  /// EJL 握手：退出 1284.4 包模式，准备接收原始打印命令。
  static final Uint8List _ejlEnter = Uint8List.fromList([
    0x00,
    0x00,
    0x00,
    0x1B,
    0x01,
    ...'@EJL 1284.4\n'.codeUnits,
    ...'@EJL     \n'.codeUnits,
  ]);

  static final Uint8List _printerReset = Uint8List.fromList([0x1B, 0x40]);
  static final Uint8List _exitRemote = Uint8List.fromList([
    0x1B,
    0x00,
    0x00,
    0x00,
  ]);

  static final Uint8List _enterRemote = Uint8List.fromList([
    0x1B,
    0x28,
    0x52,
    0x08,
    0x00,
    0x00,
    ...'REMOTE1'.codeUnits,
  ]);

  static final Uint8List _escprMode = Uint8List.fromList([
    0x1B,
    0x28,
    0x52,
    0x06,
    0x00,
    0x00,
    ...'ESCPR'.codeUnits,
  ]);

  static final Uint8List _remoteJs = _remoteCommand('JS', [0, 0, 0, 0]);

  /// JH：把驱动库标识告诉打印机，部分固件用它决定是否接受光栅。
  ///
  /// payload = response(1) + jobType(1) + jobId(4) + "ESCPRLib"(8)。
  /// 长度必须为 14；多余的零会使下一个 HD 命令解析错位。
  static final Uint8List _remoteJh = _remoteCommand('JH', [
    0,
    0,
    0,
    0,
    0,
    0,
    ...'ESCPRLib'.codeUnits,
  ]);

  /// HD：远程头命令，末字节 platform，0x04 = Linux（官方驱动默认）。
  static final Uint8List _remoteHd = Uint8List.fromList([
    ...'HD'.codeUnits,
    0x03,
    0x00,
    0x00,
    0x03,
    0x04,
  ]);

  /// PP：进纸来源，01 FF = 自动选择。
  static final Uint8List _remotePp = Uint8List.fromList([
    ...'PP'.codeUnits,
    0x03,
    0x00,
    0x00,
    0x01,
    0xFF,
  ]);

  /// JE：结束作业（长度 1，内容 0x00）。
  static final Uint8List _remoteJe = Uint8List.fromList([
    ...'JE'.codeUnits,
    0x01,
    0x00,
    0x00,
  ]);

  static final Uint8List _chku = Uint8List.fromList([
    0x1B,
    0x75,
    0x02,
    0x00,
    0x00,
    0x00,
    ...'chku'.codeUnits,
    0x01,
    0x01,
  ]);

  static final Uint8List _startPage = _escprCommand(0x70, 'sttp', Uint8List(0));
  static Uint8List _endPage(int remaining) =>
      _escprCommand(0x70, 'endp', Uint8List.fromList([remaining]));

  static Uint8List _remoteCommand(String name, List<int> payload) =>
      Uint8List.fromList([
        ...name.codeUnits,
        payload.length & 0xFF,
        payload.length >> 8,
        ...payload,
      ]);

  /// TI：作业时间戳。
  static Uint8List _remoteTi(DateTime now) {
    final data = <int>[
      (now.year >> 8) & 0xFF,
      now.year & 0xFF,
      now.month,
      now.day,
      now.hour,
      now.minute,
      now.second,
    ];
    return Uint8List.fromList([...'TI'.codeUnits, 0x08, 0x00, 0x00, ...data]);
  }

  /// setq：质量与色彩模式。
  ///
  /// 布局：mediaType, quality, colorMode, brightness, contrast,
  /// saturation, colorPlane, paletteSize(2B 大端)。
  static Uint8List _setq({required PrintSettings settings}) {
    final quality = switch (settings.quality) {
      PrintQuality.draft => 0,
      PrintQuality.normal => 1,
      PrintQuality.high => 2,
    };
    // Epson epson-escpr-def.h: EPS_CM_COLOR=0, EPS_CM_MONOCHROME=1.
    final colorMode = settings.colorMode == ColorMode.color ? 0 : 1;
    return _escprCommand(
      0x71,
      'setq',
      Uint8List.fromList([
        0x00, // mediaType：普通纸
        quality,
        colorMode,
        0x00, // brightness
        0x00, // contrast
        0x00, // saturation
        0x00, // colorPlane：0 = 24 位全彩，填 1 会导致整页被丢弃
        0x00, 0x00, // paletteSize
      ]),
    );
  }

  /// setj：纸张尺寸、边距、可打印区域与分辨率。
  ///
  /// 单位为 1/360 英寸；resolution 0 = 360×360 dpi。
  static Uint8List _setj(int width, int height) {
    final payload = BytesBuilder(copy: false);
    void u32be(int v) => payload.add([
      (v >> 24) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 8) & 0xFF,
      v & 0xFF,
    ]);
    void u16be(int v) => payload.add([(v >> 8) & 0xFF, v & 0xFF]);

    u32be(width); // 纸张宽
    u32be(height); // 纸张高
    u16be(0); // 上边距
    u16be(0); // 左边距
    u32be(width); // 可打印宽
    u32be(height); // 可打印高
    payload.add([0x00]); // 分辨率
    payload.add([0x00]); // 打印方向

    return _escprCommand(0x6A, 'setj', payload.toBytes());
  }

  /// dsnd：传输一行光栅。
  ///
  /// 布局：x(2B 大端), y(2B 大端), 压缩标志, 数据长度(2B 大端), 数据。
  static Uint8List _dsnd(int x, int y, Uint8List row) {
    final (data, compressed) = _rleEncode(row);
    final payload = Uint8List(7 + data.length);
    payload[0] = (x >> 8) & 0xFF;
    payload[1] = x & 0xFF;
    payload[2] = (y >> 8) & 0xFF;
    payload[3] = y & 0xFF;
    payload[4] = compressed ? 1 : 0;
    payload[5] = (data.length >> 8) & 0xFF;
    payload[6] = data.length & 0xFF;
    payload.setRange(7, 7 + data.length, data);
    return _escprCommand(0x64, 'dsnd', payload);
  }

  /// Epson 变体 RLE。
  ///
  /// 重复段：`0xFF - count + 2` 后跟一个像素的值；
  /// 字面段：`count - 1` 后跟 count 个原始像素。
  /// 压缩后不比原文小就退回原数据（返回 false）。
  static (Uint8List, bool) _rleEncode(Uint8List pixels) {
    final pixelCount = pixels.length ~/ _bpp;
    if (pixelCount == 0) return (pixels, false);

    final out = BytesBuilder(copy: false);
    var src = 0;
    var compressed = true;

    bool same(int a, int b) {
      final pa = a * _bpp;
      final pb = b * _bpp;
      return pixels[pa] == pixels[pb] &&
          pixels[pa + 1] == pixels[pb + 1] &&
          pixels[pa + 2] == pixels[pb + 2];
    }

    while (src < pixelCount) {
      if (src + 1 < pixelCount && same(src, src + 1)) {
        var rep = 2;
        while (rep < 0x81 &&
            src + rep < pixelCount &&
            same(src + rep - 1, src + rep)) {
          rep++;
        }
        if (out.length + 1 + _bpp > pixels.length) {
          compressed = false;
          break;
        }
        out.addByte((0xFF - rep + 2) & 0xFF);
        final p = src * _bpp;
        out.add(pixels.sublist(p, p + _bpp));
        src += rep;
      } else {
        var rep = 1;
        while (rep < 0x80 &&
            src + rep + 1 < pixelCount &&
            !same(src + rep, src + rep + 1)) {
          rep++;
        }
        if (out.length + 1 + rep * _bpp > pixels.length) {
          compressed = false;
          break;
        }
        out.addByte((rep - 1) & 0xFF);
        out.add(pixels.sublist(src * _bpp, (src + rep) * _bpp));
        src += rep;
      }
    }

    if (!compressed) return (pixels, false);
    return (out.toBytes(), true);
  }

  static Uint8List _escprCommand(int code, String name, Uint8List payload) {
    assert(name.length == 4);
    final out = Uint8List(10 + payload.length);
    out[0] = 0x1B;
    out[1] = code;
    out[2] = payload.length & 0xFF;
    out[3] = (payload.length >> 8) & 0xFF;
    out[4] = (payload.length >> 16) & 0xFF;
    out[5] = (payload.length >> 24) & 0xFF;
    for (var i = 0; i < 4; i++) {
      out[6 + i] = name.codeUnitAt(i);
    }
    out.setRange(10, 10 + payload.length, payload);
    return out;
  }
}

/// RAW 直连打印失败。
class EpsonRawException implements Exception {
  const EpsonRawException(this.message);

  final String message;

  @override
  String toString() => message;
}
