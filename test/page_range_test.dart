import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_print/models/page_range.dart';
import 'package:wifi_print/models/print_settings.dart';

void main() {
  List<int>? pages(String raw, {int? total}) =>
      PageRange.parse(raw, total: total).pages;

  test('留空或写全部都表示全部页面', () {
    expect(PageRange.parse('').isAll, isTrue);
    expect(PageRange.parse('  ').isAll, isTrue);
    expect(PageRange.parse('全部页面').isAll, isTrue);
    expect(PageRange.parse('所有页').isAll, isTrue);
  });

  test('单个页码与区间', () {
    expect(pages('3'), [3]);
    expect(pages('1-5'), [1, 2, 3, 4, 5]);
    expect(pages('第1-5页'), [1, 2, 3, 4, 5]);
    expect(pages('2~4'), [2, 3, 4]);
    expect(pages('5-3'), [3, 4, 5]);
  });

  test('逗号、顿号、分号都当作分隔符', () {
    expect(pages('1,3,5'), [1, 3, 5]);
    expect(pages('1、3、5'), [1, 3, 5]);
    expect(pages('1-3,8'), [1, 2, 3, 8]);
    expect(pages('3,1,2'), [1, 2, 3]);
  });

  test('省略一端表示到开头或结尾', () {
    expect(pages('3-'), isNull); // 需要总页数才能展开
    expect(pages('3-', total: 6), [3, 4, 5, 6]);
    expect(pages('-4'), [1, 2, 3, 4]);
  });

  test('奇数页与偶数页', () {
    expect(pages('奇数页', total: 7), [1, 3, 5, 7]);
    expect(pages('偶数页', total: 7), [2, 4, 6]);
    expect(pages('奇数页'), isNull);
    // 和区间混写时合并去重。
    expect(pages('奇数页,2', total: 5), [1, 2, 3, 5]);
  });

  test('全角标点与空格不影响解析', () {
    expect(pages('１－３'), [1, 2, 3]);
    expect(pages(' 1 , 3 - 4 '), [1, 3, 4]);
  });

  test('超出总页数或页码非法时给出提示', () {
    final over = PageRange.parse('8', total: 5);
    expect(over.isValid, isFalse);
    expect(over.error, contains('共 5 页'));

    final zero = PageRange.parse('0');
    expect(zero.isValid, isFalse);

    final junk = PageRange.parse('abc');
    expect(junk.isValid, isFalse);
    expect(junk.error, isNotNull);
  });

  test('展示文案是中文，不暴露原始写法', () {
    expect(PageRange.parse('').label, '全部页面');
    expect(PageRange.parse('1-5').label, '第 1-5 页');
    expect(PageRange.parse('3').label, '第 3 页');
    expect(PageRange.parse('奇数页').label, '奇数页');
    expect(PageRange.parse('1,3').label, '第 1、3 页');
    expect(PageRange.parse('-4').label, '第 1-4 页');
    expect(PageRange.parse('3-').label, '第 3 页起');
  });

  test('打印范围随设置一起保存和恢复', () {
    final settings = PrintSettings().copyWith(pageRange: '1-3,7');
    final restored = PrintSettings.fromJson(settings.toJson());
    expect(restored.pageRange, '1-3,7');
    expect(restored.hasPageRange, isTrue);
    expect(restored.pageRangeLabel, '第 1-3、7 页');

    final cleared = restored.copyWith(pageRange: '');
    expect(cleared.hasPageRange, isFalse);
    expect(cleared.pageRangeLabel, '全部页面');
  });
}
