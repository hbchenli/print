import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wifi_print/models/print_document.dart';
import 'package:wifi_print/screens/print_preview_screen.dart';
import 'package:wifi_print/state/app_state.dart';

import 'office_samples.dart';

/// 预览界面在没有原生打印插件（测试环境）时不应崩溃，
/// 而是退化为「分享 PDF」的提示。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Word 文档预览在无栅格能力时给出分享提示', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('wifi_print_preview');
    addTearDown(() => dir.deleteSync(recursive: true));

    final file = File('${dir.path}/report.docx')
      ..writeAsBytesSync(
        buildDocx(
          '<w:p><w:pPr><w:pStyle w:val="Title"/></w:pPr>'
          '<w:r><w:t>预览测试</w:t></w:r></w:p>',
        ),
      );

    final state = AppState();
    await tester.runAsync(state.initialize);
    addTearDown(state.dispose);

    final document = PrintDocument(
      id: file.path,
      name: 'report.docx',
      path: file.path,
      kind: DocumentKind.word,
      sizeBytes: file.lengthSync(),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          home: PrintPreviewScreen(document: document),
        ),
      ),
    );

    // 等待 PDF 生成完成（真实的异步 IO）。
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      if (find.text('当前环境无法渲染预览').evaluate().isNotEmpty ||
          find.text('预览生成失败').evaluate().isNotEmpty) {
        break;
      }
    }

    expect(find.text('预览生成失败'), findsNothing);
    expect(find.text('当前环境无法渲染预览'), findsOneWidget);
    expect(find.text('分享 PDF'), findsWidgets);
    expect(find.text('打印'), findsOneWidget);
  });
}
