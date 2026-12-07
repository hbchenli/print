enum PrinterProtocol { ipp, ipps, lpd, raw }

/// 一台网络打印机（mDNS 发现或手动添加）。
class PrinterDevice {
  const PrinterDevice({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.protocol,
    this.model,
    this.location,
    this.available = true,
    this.saved = false,
    this.attributes = const {},
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final PrinterProtocol protocol;
  final String? model;
  final String? location;
  final bool available;
  final bool saved;
  final Map<String, String> attributes;

  String get protocolLabel => switch (protocol) {
        PrinterProtocol.ipp => 'IPP',
        PrinterProtocol.ipps => 'IPP over TLS',
        PrinterProtocol.lpd => 'LPD',
        PrinterProtocol.raw => 'RAW (9100)',
      };

  String get addressLabel => '$host:$port';

  String get displayModel {
    final value = model?.trim();
    if (value == null || value.isEmpty) return protocolLabel;
    return value;
  }

  PrinterDevice copyWith({
    String? name,
    String? host,
    int? port,
    PrinterProtocol? protocol,
    String? model,
    String? location,
    bool? available,
    bool? saved,
    Map<String, String>? attributes,
  }) {
    return PrinterDevice(
      id: id,
      name: name ?? this.name,
      host: host ?? this.host,
      port: port ?? this.port,
      protocol: protocol ?? this.protocol,
      model: model ?? this.model,
      location: location ?? this.location,
      available: available ?? this.available,
      saved: saved ?? this.saved,
      attributes: attributes ?? this.attributes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'protocol': protocol.name,
        'model': model,
        'location': location,
        'available': available,
        'saved': saved,
        'attributes': attributes,
      };

  factory PrinterDevice.fromJson(Map<String, dynamic> json) {
    PrinterProtocol protocol = PrinterProtocol.ipp;
    final rawProtocol = json['protocol'];
    if (rawProtocol is String) {
      for (final value in PrinterProtocol.values) {
        if (value.name == rawProtocol) {
          protocol = value;
          break;
        }
      }
    }
    return PrinterDevice(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '未命名打印机',
      host: json['host'] as String? ?? '',
      port: (json['port'] as num?)?.toInt() ?? 631,
      protocol: protocol,
      model: json['model'] as String?,
      location: json['location'] as String?,
      available: json['available'] as bool? ?? true,
      saved: json['saved'] as bool? ?? false,
      attributes: (json['attributes'] as Map?)?.map(
            (key, value) => MapEntry(key.toString(), value.toString()),
          ) ??
          const {},
    );
  }
}
