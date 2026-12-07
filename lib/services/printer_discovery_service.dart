import 'dart:async';

import 'package:bonsoir/bonsoir.dart';

import '../models/printer_device.dart';

/// 通过 mDNS / Bonjour 发现局域网中的 IPP / AirPrint 打印机。
class PrinterDiscoveryService {
  static const List<String> serviceTypes = [
    '_ipp._tcp',
    '_ipps._tcp',
    '_printer._tcp',
    '_pdl-datastream._tcp',
  ];

  final Map<String, BonsoirDiscovery> _discoveries = {};
  final Map<String, PrinterDevice> _printers = {};
  final StreamController<List<PrinterDevice>> _controller =
      StreamController<List<PrinterDevice>>.broadcast();

  Stream<List<PrinterDevice>> get stream => _controller.stream;

  List<PrinterDevice> get printers => List.unmodifiable(_printers.values);

  bool get isRunning => _discoveries.isNotEmpty;

  Future<void> start() async {
    if (isRunning) return;
    _printers.clear();
    _emit();

    for (final type in serviceTypes) {
      try {
        final discovery = BonsoirDiscovery(type: type, printLogs: false);
        await discovery.initialize();
        discovery.eventStream?.listen(
          (event) => _onEvent(type, discovery, event),
        );
        await discovery.start();
        _discoveries[type] = discovery;
      } catch (_) {
        // 某些平台/网络可能不支持某个服务类型，忽略即可。
      }
    }
    _emit();
  }

  void _onEvent(
    String type,
    BonsoirDiscovery discovery,
    BonsoirDiscoveryEvent event,
  ) {
    switch (event) {
      case BonsoirDiscoveryServiceFoundEvent():
        event.service.resolve(discovery.serviceResolver);
      case BonsoirDiscoveryServiceResolvedEvent():
        final service = event.service;
        final host = _pickHost(service);
        if (host == null || service.port <= 0) return;
        // id 只依赖服务名与服务类型，不包含 IP：
        // 打印机用 DHCP，重启或续租后 IP 会变，若把 IP 写进 id，
        // 已保存的打印机就再也匹配不上了。
        final id = '${service.name}#${type.replaceAll('._tcp', '')}';
        _printers[id] = PrinterDevice(
          id: id,
          name: service.name,
          host: host,
          port: service.port,
          protocol: _protocolFor(type, service.port),
          model: service.attributes['ty'] ??
              service.attributes['usb_MDL'] ??
              service.attributes['product'],
          location: service.attributes['note'] ??
              service.attributes['location'],
          attributes: service.attributes,
        );
        _emit();
      case BonsoirDiscoveryServiceLostEvent():
        final service = event.service;
        _printers.removeWhere((_, printer) => printer.name == service.name);
        _emit();
      default:
        break;
    }
  }

  String? _pickHost(BonsoirService service) {
    for (final address in service.hostAddresses) {
      if (!address.contains(':')) return address;
    }
    if (service.hostAddresses.isNotEmpty) return service.hostAddresses.first;
    final hostname = service.hostname;
    if (hostname != null && hostname.isNotEmpty) return hostname;
    return null;
  }

  PrinterProtocol _protocolFor(String type, int port) {
    if (type == '_ipps._tcp') return PrinterProtocol.ipps;
    if (type == '_pdl-datastream._tcp' || port == 9100) {
      return PrinterProtocol.raw;
    }
    if (type == '_printer._tcp' || port == 515) return PrinterProtocol.lpd;
    return PrinterProtocol.ipp;
  }

  void _emit() {
    final list = _printers.values.toList()
      ..sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    if (!_controller.isClosed) _controller.add(list);
  }

  Future<void> stop() async {
    for (final discovery in _discoveries.values) {
      try {
        await discovery.stop();
      } catch (_) {
        // ignore
      }
    }
    _discoveries.clear();
    _emit();
  }

  Future<void> dispose() async {
    await stop();
    await _controller.close();
  }
}
