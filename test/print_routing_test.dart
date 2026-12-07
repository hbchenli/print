import 'package:flutter_test/flutter_test.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wifi_print/models/printer_device.dart';
import 'package:wifi_print/services/epson_raw_printer.dart';
import 'package:wifi_print/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const raw = PrinterDevice(
    id: 'raw',
    name: 'EPSON L3150',
    host: '192.168.1.8',
    port: 9100,
    protocol: PrinterProtocol.raw,
  );
  const ipp = PrinterDevice(
    id: 'ipp',
    name: 'Office printer',
    host: '192.168.1.9',
    port: 631,
    protocol: PrinterProtocol.ipp,
  );
  const epsonLpd = PrinterDevice(
    id: 'epson-lpd',
    name: 'EPSON L3150 Series',
    host: '192.168.1.7',
    port: 515,
    protocol: PrinterProtocol.lpd,
  );
  late AppState state;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    state = AppState();
  });
  tearDown(() => state.dispose());

  test('没有明确选择时可使用已保存的 Epson RAW', () async {
    await state.savePrinter(raw);
    expect(state.rawPrinter?.id, raw.id);
  });

  test('明确选择 IPP 后不能自动改发给附近的 RAW', () async {
    await state.savePrinter(raw);
    await state.savePrinter(ipp);
    await state.setDefaultPrinter(ipp);
    expect(state.rawPrinter, isNull);
  });

  test('已选择系统打印机时不自动使用 RAW', () async {
    await state.savePrinter(raw);
    await state.setSystemPrinter(
      const Printer(url: 'ipp://192.168.1.9/ipp/print'),
    );
    expect(state.rawPrinter, isNull);
  });

  test('RAW 的用于直连操作选择 ESC/P-R，不生成 ipp://host:9100 地址', () async {
    await state.useDeviceAsSystemPrinter(raw);
    expect(state.defaultPrinter?.id, raw.id);
    expect(state.rawPrinter?.id, raw.id);
    expect(state.systemPrinter, isNull);
  });

  test('选择只公布 LPD 的 Epson 时，将其路由到同主机 RAW 9100', () async {
    await state.savePrinter(epsonLpd);
    await state.setDefaultPrinter(epsonLpd);

    expect(state.rawPrinter, isNotNull);
    expect(state.rawPrinter!.id, epsonLpd.id);
    expect(state.rawPrinter!.protocol, PrinterProtocol.raw);
    expect(state.rawPrinter!.host, epsonLpd.host);
    expect(state.rawPrinter!.port, 9100);
  });

  test('只有已识别的 Epson LPD 才映射到 RAW 9100', () {
    expect(EpsonRawPrinter.asRawEndpoint(epsonLpd)?.port, 9100);
    expect(
      EpsonRawPrinter.asRawEndpoint(
        epsonLpd.copyWith(name: 'Brother printer'),
      ),
      isNull,
    );
  });

  test('在 RAW 和系统直连之间切换时，以最后一次明确选择为准并持久化', () async {
    await state.useDeviceAsSystemPrinter(raw);
    await state.useDeviceAsSystemPrinter(ipp);
    expect(state.rawPrinter, isNull);
    expect(state.defaultPrinterId, isNull);
    expect(state.systemPrinter?.url, 'ipp://192.168.1.9:631/ipp/print');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('default_printer'), isNull);

    await state.useDeviceAsSystemPrinter(raw);
    expect(state.rawPrinter?.id, raw.id);
    expect(state.systemPrinter, isNull);
    expect(prefs.getString('system_printer_url'), isNull);
    expect(prefs.getString('default_printer'), raw.id);
  });

  test('不支持的 RAW 和 LPD 不能伪装成 IPP', () async {
    await expectLater(
      state.useDeviceAsSystemPrinter(raw.copyWith(name: 'Brother')),
      throwsA(isA<EpsonRawException>()),
    );
    await expectLater(
      state.useDeviceAsSystemPrinter(
        ipp.copyWith(protocol: PrinterProtocol.lpd),
      ),
      throwsA(isA<EpsonRawException>()),
    );
    expect(state.systemPrinter, isNull);
  });

  test('IPP 仍可设置系统直连地址', () async {
    await state.useDeviceAsSystemPrinter(ipp);
    expect(state.systemPrinter?.url, 'ipp://192.168.1.9:631/ipp/print');
  });
}
