import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';
import 'package:wifi_print/models/print_settings.dart';
import 'package:wifi_print/models/printer_device.dart';
import 'package:wifi_print/services/epson_raw_printer.dart';

import 'escpr_protocol_reader.dart';

class _RasterPlatform extends PrintingPlatform {
  _RasterPlatform(this.pages);
  final List<PdfRaster> pages;
  int calls = 0;

  @override
  Stream<PdfRaster> raster(
    Uint8List document,
    List<int>? selected,
    double dpi,
  ) {
    calls++;
    expect(dpi, 360);
    return Stream.fromIterable(pages);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SlowSink extends Fake implements IOSink {
  _SlowSink(this.flushDelay);

  final Duration? flushDelay;
  final bytes = BytesBuilder();
  int writes = 0;

  @override
  void add(List<int> data) {
    writes++;
    bytes.add(data);
  }

  @override
  Future<void> flush() => flushDelay == null
      ? Completer<void>().future
      : Future<void>.delayed(flushDelay!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PrintingPlatform original;
  late ServerSocket server;
  late Completer<Uint8List> received;
  late PrinterDevice device;
  final clients = <Socket>[];

  setUp(() async {
    original = PrintingPlatform.instance;
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    received = Completer<Uint8List>();
    server.listen((socket) {
      clients.add(socket);
      unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
      final bytes = BytesBuilder();
      // 双向固件可能回传状态；即使对端不主动断开，客户端也应结束发送。
      socket.add([0, 1, 2, 3]);
      void finish() {
        if (!received.isCompleted) received.complete(bytes.toBytes());
      }

      socket.listen(bytes.add, onDone: finish, onError: (Object _) => finish());
    });
    device = PrinterDevice(
      id: 'test',
      name: 'EPSON L3150',
      host: server.address.address,
      port: server.port,
      protocol: PrinterProtocol.raw,
    );
  });

  tearDown(() async {
    PrintingPlatform.instance = original;
    for (final socket in clients) {
      socket.destroy();
    }
    clients.clear();
    await server.close();
  });

  test('慢速发送按每块等待，不受连接超时或整个文件耗时限制', () async {
    final printer = EpsonRawPrinter(
      timeout: const Duration(milliseconds: 1),
      sendTimeout: const Duration(milliseconds: 200),
    );
    final sink = _SlowSink(const Duration(milliseconds: 60));
    final data = Uint8List.fromList(
      List.generate(6 * 32 * 1024 + 13, (i) => i % 251),
    );
    final elapsed = Stopwatch()..start();
    await printer.writeData(sink, data, stage: '第 1 页');
    expect(elapsed.elapsed, greaterThan(printer.sendTimeout));
    expect(sink.bytes.toBytes(), orderedEquals(data));
    expect(sink.writes, 7);
  });

  test('发送完全停顿时有限等待，报告页面且不重发任何数据', () async {
    final printer = EpsonRawPrinter(
      sendTimeout: const Duration(milliseconds: 20),
    );
    final sink = _SlowSink(null);
    await expectLater(
      printer.writeData(sink, Uint8List(100 * 1024), stage: '第 3 页'),
      throwsA(
        isA<EpsonRawException>().having(
          (e) => e.message,
          'message',
          allOf(contains('第 3 页发送超时'), contains('确认是否已出纸')),
        ),
      ),
    );
    expect(sink.writes, 1);
    expect(sink.bytes.length, 32 * 1024);
  });

  test('超过 2 MB 的光栅经本地 TCP 发送完整，无丢行或缺少作业尾', () async {
    PrintingPlatform.instance = _RasterPlatform([
      PdfRaster(
        1024,
        900,
        Uint8List.fromList(
          List.generate(
            1024 * 900 * 4,
            (i) => i % 4 == 3 ? 255 : (i * 73 + i ~/ 4) % 256,
          ),
        ),
      ),
    ]);
    await EpsonRawPrinter().printPdf(
      printer: device,
      pdf: Uint8List(0),
      settings: PrintSettings(),
    );
    final bytes = await received.future.timeout(const Duration(seconds: 5));
    expect(bytes.length, greaterThan(2 * 1024 * 1024));
    final commands = readEscprJobs(bytes).single;
    final rows = commands.where((c) => c.name == 'dsnd').toList();
    expect(rows, hasLength(900));
    for (var y = 0; y < rows.length; y++) {
      expect(rows[y].payload.sublist(2, 4), [y >> 8, y & 255]);
    }
    expect(commands.singleWhere((c) => c.name == 'endp').payload, [0]);
    expect(commands[commands.length - 2].name, 'endj');
    expect(commands.last.name, 'JE');
  });

  for (final pageCount in [1, 2]) {
    test('$pageCount 页、两份的实际 TCP 字节有完整头尾及正确 endp', () async {
      final raster = _RasterPlatform(
        List.generate(
          pageCount,
          (_) => PdfRaster(
            150,
            100,
            Uint8List.fromList(
              List.generate(
                150 * 100 * 4,
                (i) => i % 4 == 3 ? 255 : (i * 73 + i ~/ 4) % 256,
              ),
            ),
          ),
        ),
      );
      PrintingPlatform.instance = raster;
      final progress = <int>[];
      await EpsonRawPrinter()
          .printPdf(
            printer: device,
            pdf: Uint8List(0),
            settings: PrintSettings(copies: 2),
            onProgress: (page, _) => progress.add(page),
          )
          .timeout(const Duration(seconds: 5));
      final jobs = readEscprJobs(
        await received.future.timeout(const Duration(seconds: 5)),
      );
      expect(jobs, hasLength(2));
      expect(raster.calls, 2);
      for (final commands in jobs) {
        expect(commands.where((c) => c.name == 'sttp'), hasLength(pageCount));
        expect(
          commands.where((c) => c.name == 'dsnd'),
          hasLength(pageCount * 100),
        );
        expect(
          commands.where((c) => c.name == 'endp').map((c) => c.payload.single),
          pageCount == 1 ? [0] : [1, 0],
        );
        expect(commands[commands.length - 2].name, 'endj');
        expect(commands.last.name, 'JE');
      }
      expect(progress, List.generate(pageCount * 2, (i) => i + 1));
    });
  }

  test('透明 PDF 背景合成白色，半透明颜色正确保留', () async {
    PrintingPlatform.instance = _RasterPlatform([
      PdfRaster(
        3,
        1,
        Uint8List.fromList([0, 0, 0, 0, 255, 0, 0, 128, 0, 0, 0, 255]),
      ),
    ]);
    await EpsonRawPrinter().printPdf(
      printer: device,
      pdf: Uint8List(0),
      settings: PrintSettings(),
    );
    final commands = readEscprJobs(await received.future).single;
    final row = commands.singleWhere((c) => c.name == 'dsnd').payload;
    expect(row.sublist(0, 7), [0, 0, 0, 0, 0, 0, 9]);
    expect(row.sublist(7), [255, 255, 255, 255, 127, 127, 0, 0, 0]);
  });

  test('灰度模式把发票深红线转换为深灰色像素', () async {
    PrintingPlatform.instance = _RasterPlatform([
      PdfRaster(2, 1, Uint8List.fromList([128, 0, 0, 255, 255, 255, 255, 255])),
    ]);
    await EpsonRawPrinter().printPdf(
      printer: device,
      pdf: Uint8List(0),
      settings: PrintSettings(colorMode: ColorMode.grayscale),
    );
    final commands = readEscprJobs(await received.future).single;
    expect(commands.singleWhere((c) => c.name == 'setq').payload[2], 1);
    final row = commands.singleWhere((c) => c.name == 'dsnd').payload;
    expect(row.sublist(0, 7), [0, 0, 0, 0, 0, 0, 6]);
    expect(row.sublist(7), [38, 38, 38, 255, 255, 255]);
  });

  test('空 PDF 报错且不发送空作业', () async {
    PrintingPlatform.instance = _RasterPlatform([]);
    await expectLater(
      EpsonRawPrinter().printPdf(
        printer: device,
        pdf: Uint8List(0),
        settings: PrintSettings(),
      ),
      throwsA(
        isA<EpsonRawException>().having(
          (e) => e.message,
          'message',
          contains('没有可打印'),
        ),
      ),
    );
    expect(await received.future, isEmpty);
  });

  test('不支持的 RAW 设备在建立连接前报错', () async {
    await expectLater(
      EpsonRawPrinter().printPdf(
        printer: device.copyWith(name: 'HP'),
        pdf: Uint8List(0),
        settings: PrintSettings(),
      ),
      throwsA(isA<EpsonRawException>()),
    );
    expect(clients, isEmpty);
  });
}
