import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';
import 'package:wifi_print/models/print_settings.dart';
import 'package:wifi_print/models/printer_device.dart';
import 'package:wifi_print/services/epson_raw_printer.dart';
import 'package:wifi_print/services/print_service.dart';

/// Only rasterization is adapted for the headless test runner. The PDF builder,
/// ESC/P-R encoder and TCP sender are the application's production code.
class _PopplerRasterPlatform extends PrintingPlatform {
  _PopplerRasterPlatform(this.directory);
  final Directory directory;

  @override
  Stream<PdfRaster> raster(
    Uint8List document,
    List<int>? pages,
    double dpi,
  ) async* {
    final pdf = File('${directory.path}/test-page.pdf');
    await pdf.writeAsBytes(document);
    final prefix = '${directory.path}/test-page';
    final result = await Process.run('pdftoppm', [
      '-f',
      '1',
      '-singlefile',
      '-r',
      '$dpi',
      '-png',
      pdf.path,
      prefix,
    ]);
    if (result.exitCode != 0) {
      throw StateError('PDF rasterization failed: ${result.stderr}');
    }
    final image = img.decodePng(await File('$prefix.png').readAsBytes())!;
    yield PdfRaster(
      image.width,
      image.height,
      image.getBytes(order: img.ChannelOrder.rgba),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final host = Platform.environment['EPSON_TEST_HOST'];
  final enabled =
      host != null && Platform.environment['EPSON_PRINT_ONE_PAGE'] == 'YES';
  test(
    'send ONE real test page (socket completion is not proof of paper output)',
    () async {
      final directory = await Directory('build/hardware_print')
          .create(recursive: true);
      final original = PrintingPlatform.instance;
      PrintingPlatform.instance = _PopplerRasterPlatform(directory);
      try {
        final settings = PrintSettings(copies: 1);
        final pdf = await PrintService().buildTestPdf(settings);
        var sent = 0;
        await EpsonRawPrinter().printPdf(
          printer: PrinterDevice(
            id: 'hardware-test',
            name: 'EPSON L3150 Series',
            host: host!,
            port: 9100,
            protocol: PrinterProtocol.raw,
          ),
          pdf: pdf,
          settings: settings,
          onProgress: (page, _) => sent = page,
        );
        expect(sent, 1);
        // This assertion confirms transmission only. Inspect the physical page.
      } finally {
        PrintingPlatform.instance = original;
      }
    },
    skip: enabled
        ? false
        : 'Requires EPSON_TEST_HOST and EPSON_PRINT_ONE_PAGE=YES',
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
