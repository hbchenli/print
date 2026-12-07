import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_print/models/print_settings.dart';
import 'package:wifi_print/models/printer_device.dart';

void main() {
  group('PrintSettings', () {
    test('默认值', () {
      final settings = PrintSettings();
      expect(settings.paperLabel, 'A4');
      expect(settings.orientationLabel, '纵向');
      expect(settings.copies, 1);
      expect(settings.pageFormat.width, greaterThan(settings.pageFormat.height * 0.6));
    });

    test('横向交换宽高', () {
      final portrait = PrintSettings();
      final landscape = portrait.copyWith(
        orientation: PageOrientation.landscape,
      );
      expect(
        landscape.pageFormat.width,
        closeTo(portrait.pageFormat.height, 0.01),
      );
    });

    test('JSON 往返', () {
      final settings = PrintSettings(
        paperSize: PaperSize.letter,
        orientation: PageOrientation.landscape,
        copies: 3,
        colorMode: ColorMode.grayscale,
        duplex: DuplexMode.longEdge,
      );
      final restored = PrintSettings.fromJson(settings.toJson());
      expect(restored.paperSize, PaperSize.letter);
      expect(restored.orientation, PageOrientation.landscape);
      expect(restored.copies, 3);
      expect(restored.colorMode, ColorMode.grayscale);
      expect(restored.duplex, DuplexMode.longEdge);
    });

    test('自定义纸张尺寸', () {
      final settings = PrintSettings(
        paperSize: PaperSize.custom,
        customWidthMm: 120,
        customHeightMm: 180,
      );
      expect(settings.paperLabel, '120×180 mm');
      expect(
        settings.pageFormat.width,
        closeTo(120 * 72 / 25.4, 0.5),
      );
    });
  });

  group('PrinterDevice', () {
    test('JSON 往返', () {
      const printer = PrinterDevice(
        id: 'p1',
        name: '办公室打印机',
        host: '192.168.1.20',
        port: 631,
        protocol: PrinterProtocol.ipps,
        model: 'HP LaserJet',
      );
      final restored = PrinterDevice.fromJson(printer.toJson());
      expect(restored.name, '办公室打印机');
      expect(restored.protocol, PrinterProtocol.ipps);
      expect(restored.addressLabel, '192.168.1.20:631');
      expect(restored.displayModel, 'HP LaserJet');
    });
  });
}
