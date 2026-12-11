import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:printing/printing.dart';

import '../models/print_document.dart';
import '../models/print_settings.dart';
import '../models/printer_device.dart';
import '../services/document_service.dart';
import '../services/office_conversion_service.dart';
import '../services/epson_raw_printer.dart';
import '../services/network_service.dart';
import '../services/print_service.dart';
import '../services/printer_discovery_service.dart';
import '../services/settings_store.dart';
import '../services/share_receiver.dart';
import '../models/page_range.dart';
import '../utils/pdf_page_count.dart';

/// 全局状态：打印机、文档、打印参数、Wi-Fi 信息。
class AppState extends ChangeNotifier with WidgetsBindingObserver {
  AppState({
    PrinterDiscoveryService? discovery,
    DocumentService? documents,
    NetworkService? network,
    SettingsStore? store,
  }) : _discovery = discovery ?? PrinterDiscoveryService(),
       _documents = documents ?? DocumentService(),
       _network = network ?? NetworkService(),
       _store = store ?? SettingsStore();

  final PrinterDiscoveryService _discovery;
  final DocumentService _documents;
  final NetworkService _network;
  final SettingsStore _store;

  List<PrinterDevice> _discovered = const [];
  List<PrinterDevice> _saved = const [];
  List<PrintDocument> _documentsList = const [];
  PrintSettings _settings = PrintSettings();
  WifiInfo _wifi = const WifiInfo();
  String? _defaultPrinterId;
  String? _activeDocumentId;
  Printer? _systemPrinter;
  PrintingInfo? _capabilities;
  bool _scanning = false;
  bool _initialized = false;
  bool _disposed = false;
  StreamSubscription<List<PrinterDevice>>? _subscription;

  List<PrinterDevice> get discoveredPrinters => _discovered;
  List<PrinterDevice> get savedPrinters => _saved;
  List<PrintDocument> get documents => _documentsList;
  PrintSettings get settings => _settings;
  WifiInfo get wifi => _wifi;
  String? get defaultPrinterId => _defaultPrinterId;
  bool get scanning => _scanning;
  bool get initialized => _initialized;
  PrintingInfo? get capabilities => _capabilities;
  Printer? get systemPrinter => _systemPrinter;

  bool get canDirectPrint => _capabilities?.directPrint ?? false;
  bool get canListPrinters => _capabilities?.canListPrinters ?? false;

  /// 可用于 RAW(9100) 直连打印的打印机。
  ///
  /// 入门级 Epson 喷墨机没有 IPP/AirPrint，只能用厂商私有协议，
  /// 这时走 [EpsonRawPrinter] 而不是系统打印框架。部分 Epson 只公布
  /// LPD(515) 服务，但 L3150 已验证可用同主机的 RAW(9100) 端口。
  PrinterDevice? get rawPrinter {
    final saved = EpsonRawPrinter.asRawEndpoint(defaultPrinter);
    if (saved != null) return saved;
    // 用户已明确选择其他协议/设备时，不得被附近的 RAW 打印机劫持。
    if (_defaultPrinterId != null || _systemPrinter != null) return null;
    for (final printer in allPrinters) {
      final raw = EpsonRawPrinter.asRawEndpoint(printer);
      if (raw != null) return raw;
    }
    return null;
  }

  bool get canPrintRaw => rawPrinter != null;

  /// 当前选中的待打印文件；未显式选择时取列表第一项。
  PrintDocument? get activeDocument {
    if (_documentsList.isEmpty) return null;
    for (final document in _documentsList) {
      if (document.id == _activeDocumentId) return document;
    }
    return _documentsList.first;
  }

  PrinterDevice? get defaultPrinter {
    for (final printer in allPrinters) {
      if (printer.id == _defaultPrinterId) return printer;
    }
    return null;
  }

  /// 已保存的打印机优先，其次是本次扫描发现的。
  ///
  /// 同一台打印机在「已保存」和「刚扫描到」里各有一份时，
  /// 以新扫描到的地址为准：DHCP 会重新分配 IP，旧地址常常已失效。
  List<PrinterDevice> get allPrinters {
    final map = <String, PrinterDevice>{};
    for (final printer in [..._saved, ..._discovered]) {
      final existing = map[printer.id];
      if (existing == null) {
        map[printer.id] = printer;
      } else {
        map[printer.id] = printer.copyWith(saved: existing.saved);
      }
    }
    return map.values.toList();
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _settings = await _store.loadSettings();
    _saved = await _store.loadPrinters();
    _defaultPrinterId = await _store.loadDefaultPrinterId();
    final (url, name) = await _store.loadSystemPrinter();
    if (url != null && url.isNotEmpty) {
      _systemPrinter = Printer(url: url, name: name);
    }
    _documentsList = await _documents.loadImported();
    await _convertLegacyDocuments();
    // 微信 / QQ / 文件管理器「分享」过来的文件，冷启动时在这里补收。
    ShareReceiver.listen(_absorbShared);
    unawaited(_drainShared());
    _wifi = await _network.read();
    _subscription = _discovery.stream.listen((printers) {
      _discovered = printers;
      _adoptNewAddresses(printers);
      _safeNotify();
    });
    _initialized = true;
    _safeNotify();
    // Wi-Fi 可能在应用运行期间被关闭或切换：
    // 系统网络变化时立刻刷新，回到前台时再兜底读一次。
    WidgetsBinding.instance.addObserver(this);
    NetworkService.listen(() => unawaited(refreshNetwork()));
    await refreshCapabilities();
  }

  /// 启动后把此前未能转换的旧版 Office 文件补转成 PDF。
  Future<void> _convertLegacyDocuments() async {
    const converter = OfficeConversionService();
    final legacy = _documentsList.where(
      (document) => OfficeConversionService.isConvertible(document.name),
    );
    if (legacy.isEmpty) return;

    var changed = false;
    final converted = <PrintDocument>[];
    final sourceIds = <String>{};
    final folder = legacy.first.path.substring(
      0,
      legacy.first.path.lastIndexOf(Platform.pathSeparator),
    );
    for (final document in legacy) {
      final pdfName =
          '${document.name.substring(0, document.name.lastIndexOf('.'))}.pdf';
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final outputPath = '$folder${Platform.pathSeparator}${stamp}_$pdfName';
      try {
        final path = await converter.convertToPdf(document.path, outputPath);
        final file = File(path);
        if (await file.exists() && await file.length() > 0) {
          converted.add(
            PrintDocument(
              id: file.path,
              name: pdfName,
              path: file.path,
              kind: DocumentKind.pdf,
              sizeBytes: await file.length(),
            ),
          );
          changed = true;
          sourceIds.add(document.id);
          continue;
        }
      } catch (_) {}
    }
    if (!changed) return;
    // 保留转换失败的原文件，让用户可以看见并得到提示。
    _documentsList = [
      ...converted,
      ..._documentsList.where((document) => !sourceIds.contains(document.id)),
    ];
    _safeNotify();
  }

  Future<void> refreshCapabilities() async {
    try {
      _capabilities = await Printing.info();
    } catch (_) {
      _capabilities = PrintingInfo.unavailable;
    }
    _safeNotify();
  }

  /// 扫描到同一台打印机的新地址时，更新已保存的记录。
  ///
  /// 打印机走 DHCP，重启或续租后 IP 会变；不做这一步的话，
  /// 默认打印机永远指向旧地址，表现为「能发现却打印失败」。
  ///
  /// 旧版本的 id 里带 IP（`名称@IP:端口`），升级后无法与新 id 匹配，
  /// 因此这里同时按名称兜底匹配，让老用户的保存记录也能自动迁移。
  void _adoptNewAddresses(List<PrinterDevice> discovered) {
    if (_saved.isEmpty) return;
    var changed = false;
    final updated = <PrinterDevice>[];
    for (final saved in _saved) {
      PrinterDevice? fresh;
      for (final printer in discovered) {
        if (printer.id == saved.id ||
            (printer.name == saved.name &&
                printer.protocol == saved.protocol)) {
          fresh = printer;
          break;
        }
      }
      if (fresh != null &&
          (fresh.id != saved.id ||
              fresh.host != saved.host ||
              fresh.port != saved.port)) {
        updated.add(fresh.copyWith(saved: true));
        changed = true;
      } else {
        updated.add(saved);
      }
    }
    if (!changed) return;
    // 默认打印机按 id 记录，迁移时要把它指向新的 id。
    final previous = _saved;
    _saved = updated;
    if (_defaultPrinterId != null) {
      for (var i = 0; i < previous.length; i++) {
        if (previous[i].id == _defaultPrinterId) {
          _defaultPrinterId = updated[i].id;
          unawaited(_store.saveDefaultPrinterId(_defaultPrinterId));
          break;
        }
      }
    }
    unawaited(_store.savePrinters(_saved));
  }

  Future<void> refreshNetwork() async {
    final next = await _network.read();
    // 只在真正变化时重建界面，避免每次切回前台都闪一下。
    if (next.connected == _wifi.connected &&
        next.ssid == _wifi.ssid &&
        next.ip == _wifi.ip) {
      return;
    }
    _wifi = next;
    _safeNotify();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refreshNetwork());
  }

  Future<void> startScan() async {
    if (_scanning) return;
    _scanning = true;
    _safeNotify();

    await _discovery.start();
    await Future<void>.delayed(const Duration(seconds: 8));
    await _discovery.stop();

    _scanning = false;
    _safeNotify();
  }

  Future<void> updateSettings(PrintSettings settings) async {
    _settings = settings;
    _safeNotify();
    await _store.saveSettings(settings);
  }

  Future<void> resetSettings() => updateSettings(PrintSettings());

  void selectDocument(PrintDocument? document) {
    _activeDocumentId = document?.id;
    _safeNotify();
  }

  Future<void> addDocuments(List<PrintDocument> documents) async {
    if (documents.isEmpty) return;
    _documentsList = [...documents, ..._documentsList];
    _activeDocumentId = documents.first.id;
    _safeNotify();
  }

  Future<void> removeDocument(PrintDocument document) async {
    _documentsList = _documentsList
        .where((item) => item.id != document.id)
        .toList();
    if (_activeDocumentId == document.id) _activeDocumentId = null;
    _safeNotify();
    await _documents.delete(document);
  }

  Future<List<PrintDocument>> pickFiles() async {
    final documents = await _documents.pickFiles();
    await addDocuments(documents);
    return documents;
  }

  int _sharedTick = 0;
  int _sharedFailed = 0;
  String? _sharedName;
  int _sharedCount = 0;

  /// 每收到一次外部分享就加一，界面据此切回「打印」页。
  int get sharedTick => _sharedTick;

  /// 最近一次分享里，有几个文件因为权限或文件已删除没能读进来。
  int get sharedFailed => _sharedFailed;

  /// 最近一次分享实际导入的文件名（首个），没有则为 null。
  String? get sharedName => _sharedName;

  /// 最近一次分享实际导入的文件数。
  int get sharedCount => _sharedCount;

  /// 导入从微信 / QQ 等应用分享进来的文件，并切换为当前文件。
  Future<List<PrintDocument>> importShared(Iterable<String> paths) async {
    final documents = await _documents.importShared(paths);
    if (documents.isNotEmpty) {
      await addDocuments(documents);
      _sharedName = documents.first.name;
      _sharedCount = documents.length;
    }
    _sharedTick++;
    _safeNotify();
    return documents;
  }

  /// 原生侧提示有新分享时，主动去取一次。
  Future<void> _drainShared() async {
    final payload = await ShareReceiver.takePending();
    await applyShared(payload);
  }

  void _absorbShared(SharedPayload payload) {
    unawaited(applyShared(payload));
  }

  /// 把一次分享的结果接到当前文件上：成功就切换过去，失败就只计数。
  Future<void> applyShared(SharedPayload payload) async {
    _sharedFailed = payload.failed;
    _sharedName = null;
    _sharedCount = 0;
    if (payload.paths.isEmpty) {
      // 只失败时也要提示一次，否则点分享后界面毫无反应。
      if (payload.failed > 0) {
        _sharedTick++;
        _safeNotify();
      }
      return;
    }
    try {
      await importShared(payload.paths);
    } catch (_) {
      // 分享进来的文件可能已被删除或格式不支持，界面上给提示即可。
      _sharedFailed = payload.paths.length;
      _sharedTick++;
      _safeNotify();
    }
  }

  Future<List<PrintDocument>> pickImages({bool fromCamera = false}) async {
    final documents = await _documents.pickImages(fromCamera: fromCamera);
    await addDocuments(documents);
    return documents;
  }

  Future<void> savePrinter(PrinterDevice printer) async {
    if (_saved.any((item) => item.id == printer.id)) return;
    _saved = [..._saved, printer.copyWith(saved: true)];
    await _store.savePrinters(_saved);
    _safeNotify();
  }

  Future<void> removePrinter(PrinterDevice printer) async {
    _saved = _saved.where((item) => item.id != printer.id).toList();
    if (_defaultPrinterId == printer.id) {
      _defaultPrinterId = null;
      await _store.saveDefaultPrinterId(null);
    }
    await _store.savePrinters(_saved);
    _safeNotify();
  }

  Future<void> setDefaultPrinter(PrinterDevice? printer) async {
    _defaultPrinterId = printer?.id;
    if (printer != null) {
      _systemPrinter = null;
      await _store.saveSystemPrinter(null, null);
    }
    await _store.saveDefaultPrinterId(_defaultPrinterId);
    _safeNotify();
  }

  Future<void> setSystemPrinter(Printer? printer) async {
    _systemPrinter = printer;
    if (printer != null) {
      _defaultPrinterId = null;
      await _store.saveDefaultPrinterId(null);
    }
    await _store.saveSystemPrinter(printer?.url, printer?.name);
    _safeNotify();
  }

  /// 用 mDNS 发现的打印机地址构造直连打印机（实验性，主要适用于 iOS）。
  Future<void> useDeviceAsSystemPrinter(PrinterDevice device) async {
    if (device.protocol == PrinterProtocol.raw) {
      if (!EpsonRawPrinter.supports(device)) {
        throw const EpsonRawException('该 RAW 打印机尚不支持 ESC/P-R 直连，请使用厂商打印服务');
      }
      await savePrinter(device);
      await setDefaultPrinter(device);
      return;
    }
    if (device.protocol != PrinterProtocol.ipp &&
        device.protocol != PrinterProtocol.ipps) {
      throw const EpsonRawException('只有 IPP/IPPS 打印机可设置为系统直连打印机');
    }
    final scheme = device.protocol == PrinterProtocol.ipps ? 'ipps' : 'ipp';
    final url = '$scheme://${device.host}:${device.port}/ipp/print';
    await setSystemPrinter(
      Printer(url: url, name: device.name, model: device.model),
    );
  }

  /// 走 RAW(9100) 直连打印，绕过系统打印框架。
  ///
  /// 适用于没有 IPP/AirPrint 模块的入门级 Epson 喷墨机。
  /// 返回实际使用的打印机，便于界面提示。
  Future<PrinterDevice> printRaw({
    required PrintDocument document,
    void Function(int page, int total)? onProgress,
  }) async {
    debugPrint('[RAW] AppState.printRaw: ${document.name}');
    final pdf = await PrintService().buildPdf(document, _settings);
    debugPrint('[RAW] PDF 生成完成: ${pdf.length} 字节');
    return sendRawPdf(pdf, onProgress: onProgress);
  }

  /// 把「打印范围」换算成 0 基页码，并按实际页数校正。
  ///
  /// 返回 null 表示打印全部页面。范围完全落在文件之外时直接报错，
  /// 避免发出一份空作业让用户以为打印机坏了。
  List<int>? _selectedPages(Uint8List pdf) {
    if (!_settings.hasPageRange) return null;
    final total = PdfPageCount.fromBytes(pdf);
    final range = PageRange.parse(_settings.pageRange, total: total);
    if (!range.isValid) {
      throw EpsonRawException(range.error!);
    }
    final pages = range.pages;
    if (pages == null) {
      // 「奇数页」「3-」这类写法必须知道总页数，否则宁可不打。
      throw const EpsonRawException('读不出这份文件的页数，请改为「全部页面」');
    }
    if (pages.isEmpty) {
      throw EpsonRawException(
        total == null ? '没有符合条件的页面' : '没有符合条件的页面（共 $total 页）',
      );
    }
    return pages.map((page) => page - 1).toList();
  }

  /// 打印测试页（RAW 直连）。
  Future<PrinterDevice> printTestRaw({
    void Function(int page, int total)? onProgress,
  }) async {
    final pdf = await PrintService().buildTestPdf(_settings);
    // 测试页永远只打这一整页，不受「打印范围」影响。
    return sendRawPdf(pdf, usePageRange: false, onProgress: onProgress);
  }

  /// 把已生成的 PDF 通过 ESC/P-R 直接发给打印机。
  Future<PrinterDevice> sendRawPdf(
    Uint8List pdf, {
    List<int>? pages,
    bool usePageRange = true,
    PrintSettings? settings,
    void Function(int page, int total)? onProgress,
  }) async {
    final printer = rawPrinter;
    debugPrint(
      '[RAW] sendRawPdf: printer=${printer?.name} ${printer?.host}:${printer?.port}',
    );
    if (printer == null) {
      throw const EpsonRawException('没有可用的 RAW 打印机，请先扫描并保存打印机');
    }
    final effective = settings ?? _settings;
    // 局部设置带来的打印范围也要跟着切换，否则会用回全局的范围。
    final selected = pages ??
        (usePageRange
            ? (identical(effective, _settings)
                ? _selectedPages(pdf)
                : _selectedPagesFor(pdf, effective))
            : null);

    await EpsonRawPrinter().printPdf(
      printer: printer,
      pdf: pdf,
      settings: effective,
      pages: selected,
      onProgress: onProgress,
    );
    return printer;
  }

  /// 按给定的设置把「打印范围」换算成 0 基页码。
  List<int>? _selectedPagesFor(Uint8List pdf, PrintSettings settings) {
    if (!settings.hasPageRange) return null;
    final total = PdfPageCount.fromBytes(pdf);
    final range = PageRange.parse(settings.pageRange, total: total);
    if (!range.isValid) throw EpsonRawException(range.error!);
    final pages = range.pages;
    if (pages == null || pages.isEmpty) {
      throw const EpsonRawException('打印范围没有匹配的页面');
    }
    return pages.map((page) => page - 1).toList();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    _subscription?.cancel();
    _discovery.dispose();
    super.dispose();
  }
}
