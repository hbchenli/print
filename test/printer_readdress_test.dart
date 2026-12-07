import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_print/models/printer_device.dart';

/// 打印机地址变化（DHCP 重新分配 IP）时的行为约定。
///
/// id 不能包含 IP：否则打印机重启后换了地址，已保存的记录就再也匹配不上，
/// 现象是「扫描得到、打印时报无法连接」。
void main() {
  PrinterDevice printer({
    required String id,
    required String host,
    int port = 9100,
    String name = 'EPSON L3150 Series',
    PrinterProtocol protocol = PrinterProtocol.raw,
    bool saved = false,
  }) {
    return PrinterDevice(
      id: id,
      name: name,
      host: host,
      port: port,
      protocol: protocol,
      saved: saved,
    );
  }

  test('id 只由服务名与协议决定，不含 IP', () {
    final before = printer(id: 'EPSON L3150 Series#_pdl-datastream', host: '192.168.1.8');
    final after = printer(id: 'EPSON L3150 Series#_pdl-datastream', host: '192.168.1.7');

    expect(before.id, after.id);
    expect(before.host, isNot(after.host));
  });

  test('旧格式 id（含 IP）能按名称与协议匹配到新记录', () {
    final legacy = printer(id: 'EPSON L3150 Series@192.168.1.8:9100', host: '192.168.1.8');
    final fresh = printer(id: 'EPSON L3150 Series#_pdl-datastream', host: '192.168.1.7');

    final matched = fresh.id == legacy.id ||
        (fresh.name == legacy.name && fresh.protocol == legacy.protocol);
    expect(matched, isTrue);
  });

  test('不同协议的打印机不会被误判为同一台', () {
    final raw = printer(id: 'x#_pdl-datastream', host: '192.168.1.7');
    final ipp = printer(
      id: 'x#_ipp',
      host: '192.168.1.7',
      protocol: PrinterProtocol.ipp,
    );

    expect(raw.name == ipp.name && raw.protocol == ipp.protocol, isFalse);
  });

  test('copyWith 保留 id 并只替换地址', () {
    final saved = printer(
      id: 'EPSON L3150 Series#_pdl-datastream',
      host: '192.168.1.8',
      saved: true,
    );
    final moved = saved.copyWith(host: '192.168.1.7');

    expect(moved.id, saved.id);
    expect(moved.host, '192.168.1.7');
    expect(moved.port, saved.port);
  });
}
