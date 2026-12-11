import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_print/services/print_service.dart';

void main() {
  group('normalizeNumberPrefix', () {
    test('去掉题号后的空格，避免 pdf 断行孤立题号', () {
      expect(normalizeNumberPrefix('1． 印尼的三宝垄市'), '1．印尼的三宝垄市');
      expect(normalizeNumberPrefix('12.  明朝废丞相'), '12.明朝废丞相');
      expect(normalizeNumberPrefix('3、 顺治十年'), '3、顺治十年');
    });

    test('无空格或无题号时不改变文本', () {
      expect(normalizeNumberPrefix('1．印尼的三宝垄市'), '1．印尼的三宝垄市');
      expect(normalizeNumberPrefix('第四单元明清中国版图'), '第四单元明清中国版图');
      // 正文中间的编号不受影响（只处理开头）。
      expect(normalizeNumberPrefix('见第 1． 条说明'), '见第 1． 条说明');
    });
  });
}
