import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wifi_print/app.dart';
import 'package:wifi_print/models/print_document.dart';
import 'package:wifi_print/state/app_state.dart';

/// 最小可解析的 3 页 PDF，用于截图里验证页数展示。
List<int> _threePagePdf() {
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Count 3 /Kids [3 0 R 4 0 R 5 0 R] >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] >>',
  ];
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(buffer.length);
    buffer.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xref = buffer.length;
  buffer.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer.write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
    'startxref\n$xref\n%%EOF\n',
  );
  return buffer.toString().codeUnits;
}

/// 从 Flutter SDK 缓存里找到 Material Icons 字体。
String? _materialIconsPath() {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  final home = Platform.environment['HOME'];
  const suffix =
      '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  final candidates = <String>[
    if (flutterRoot != null) '$flutterRoot$suffix',
    if (home != null) '$home/flutter$suffix',
  ];
  for (final path in candidates) {
    if (File(path).existsSync()) return path;
  }
  return null;
}

/// 生成各页面截图，用于人工检查布局。
///
/// 运行：flutter test test/golden/screens_golden_test.dart --update-goldens
void main() {
  setUpAll(() async {
    final data = File('assets/fonts/NotoSansSC-Regular.ttf').readAsBytesSync();
    final bytes = ByteData.view(
      Uint8List.fromList(data).buffer,
    );
    for (final family in ['Roboto', 'packages/material_ui/Roboto']) {
      final loader = FontLoader(family)
        ..addFont(Future<ByteData>.value(bytes));
      await loader.load();
    }

    final iconPath = _materialIconsPath();
    if (iconPath != null) {
      final iconData = File(iconPath).readAsBytesSync();
      final iconLoader = FontLoader('MaterialIcons')
        ..addFont(
          Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(iconData).buffer),
          ),
        );
      await iconLoader.load();
    }
  });


  Future<AppState> pumpApp(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final state = AppState();
    await tester.runAsync(state.initialize);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: const WifiPrintApp(),
      ),
    );
    await tester.pump();
    return state;
  }

  testWidgets('首页', (tester) async {
    await pumpApp(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/01_home.png'),
    );
  });

  testWidgets('身份证打印', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('身份证打印'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/13_id_card.png'),
    );
  });

  testWidgets('首页（选中文件）', (tester) async {
    final dir = Directory.systemTemp.createTempSync('wifi_print_golden');
    addTearDown(() => dir.deleteSync(recursive: true));

    // 真实的 3 页 PDF，让首页能显示「共 3 页」。
    File('${dir.path}/invoice.pdf').writeAsBytesSync(
      _threePagePdf(),
    );
    File('${dir.path}/scan.jpg').writeAsBytesSync([0]);

    final state = await pumpApp(tester);
    await tester.runAsync(
      () => state.addDocuments([
        PrintDocument(
          id: '${dir.path}/invoice.pdf',
          name: 'invoice.pdf',
          path: '${dir.path}/invoice.pdf',
          kind: DocumentKind.pdf,
          sizeBytes: 348213,
        ),
        PrintDocument(
          id: '${dir.path}/scan.jpg',
          name: 'scan.jpg',
          path: '${dir.path}/scan.jpg',
          kind: DocumentKind.image,
          sizeBytes: 1820312,
        ),
      ]),
    );
    await tester.pumpAndSettle();
    // 页数是异步生成的，fake async 下需要 runAsync 才会真正跑完。
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/08_home_selected.png'),
    );
  });

  testWidgets('首页（深色）', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    final state = AppState();
    await tester.runAsync(state.initialize);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: const WifiPrintApp(),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/09_home_dark.png'),
    );
  });

  testWidgets('打印机', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('打印机').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/02_printers.png'),
    );
  });

  testWidgets('文件（空）', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('文件').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/03_documents_empty.png'),
    );
  });

  testWidgets('文件（列表）', (tester) async {
    final dir = Directory.systemTemp.createTempSync('wifi_print_golden');
    addTearDown(() => dir.deleteSync(recursive: true));

    File('${dir.path}/report.docx').writeAsBytesSync([0]);
    File('${dir.path}/sales.xlsx').writeAsBytesSync([0]);
    File('${dir.path}/legacy.doc').writeAsBytesSync([0]);

    final state = await pumpApp(tester);
    await tester.runAsync(
      () => state.addDocuments([
        PrintDocument(
          id: '${dir.path}/report.docx',
          name: 'report.docx',
          path: '${dir.path}/report.docx',
          kind: DocumentKind.word,
          sizeBytes: 1258291,
        ),
        PrintDocument(
          id: '${dir.path}/sales.xlsx',
          name: 'sales.xlsx',
          path: '${dir.path}/sales.xlsx',
          kind: DocumentKind.excel,
          sizeBytes: 48213,
        ),
        PrintDocument(
          id: '${dir.path}/legacy.doc',
          name: 'legacy.doc',
          path: '${dir.path}/legacy.doc',
          kind: DocumentKind.other,
          sizeBytes: 220200,
        ),
      ]),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('文件').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/06_documents_list.png'),
    );

    // 长按进入多选：底部变成「取消 / 删除」，卡片右侧出现勾选圈。
    await tester.longPress(find.text('report.docx'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/12_documents_selecting.png'),
    );
  });

  testWidgets('文件（Word 筛选）', (tester) async {
    final state = await pumpApp(tester);
    await tester.runAsync(
      () => state.addDocuments([
        PrintDocument(
          id: '/tmp/report.docx',
          name: 'report.docx',
          path: '/tmp/report.docx',
          kind: DocumentKind.word,
          sizeBytes: 1258291,
        ),
      ]),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('文件').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Word'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/07_documents_word_filter.png'),
    );
  });

  testWidgets('设置', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/04_settings.png'),
    );
  });

  testWidgets('打印设置面板', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('打印设置'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/05_settings_panel.png'),
    );
  });

  testWidgets('打印设置面板（指定页码）', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('打印设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('指定页码'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/10_settings_page_range.png'),
    );

    // 点「打印范围」旁的问号，确认气泡里把写法说清楚了。
    await tester.tap(find.text('?'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/11_page_range_help.png'),
    );
  });
}
