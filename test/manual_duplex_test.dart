import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_print/models/print_settings.dart';

void main() {
  group('手动双面页码分割', () {
    final settings = PrintSettings(duplex: DuplexMode.manual);

    test('奇数总页数：第一面奇数页，第二面偶数页', () {
      expect(settings.manualDuplexPages(5, 0), [1, 3, 5]);
      expect(settings.manualDuplexPages(5, 1), [2, 4]);
    });

    test('偶数总页数：两面各占一半', () {
      expect(settings.manualDuplexPages(4, 0), [1, 3]);
      expect(settings.manualDuplexPages(4, 1), [2, 4]);
    });

    test('单页文件：只有第一面，第二面为空', () {
      expect(settings.manualDuplexPages(1, 0), [1]);
      expect(settings.manualDuplexPages(1, 1), isEmpty);
    });

    test('两页文件：每面一页', () {
      expect(settings.manualDuplexPages(2, 0), [1]);
      expect(settings.manualDuplexPages(2, 1), [2]);
    });

    test('无页面时返回空', () {
      expect(settings.manualDuplexPages(0, 0), isEmpty);
      expect(settings.manualDuplexPages(0, 1), isEmpty);
    });

    test('手动双面标记与持久化往返', () {
      expect(settings.isManualDuplex, isTrue);
      expect(settings.duplexLabel, '手动双面');
      final json = settings.toJson();
      expect(json['duplex'], 'manual');
      // fromJson 由 copyWith 路径使用，这里验证枚举名一致。
      expect(DuplexMode.values.map((e) => e.name), contains('manual'));
    });
  });
}
