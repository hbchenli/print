import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wifi_print/app.dart';
import 'package:wifi_print/models/print_document.dart';
import 'package:wifi_print/services/document_service.dart';
import 'package:wifi_print/services/share_receiver.dart';
import 'package:wifi_print/state/app_state.dart';

/// 只替换「把外部路径导入成文档」这一步，
/// 其它（设置、打印机、页数）仍走真实实现。
class _FakeDocuments extends DocumentService {
  _FakeDocuments({this.error});

  /// 设置后模拟「文件读不出来」。
  final Object? error;

  final List<String> received = [];

  @override
  Future<List<PrintDocument>> importShared(Iterable<String> paths) async {
    received.addAll(paths);
    if (error != null) throw error!;
    return [
      for (final path in paths)
        PrintDocument(
          id: path,
          name: path.split('/').last,
          path: path,
          kind: DocumentKind.pdf,
          sizeBytes: 1024,
        ),
    ];
  }
}

Future<AppState> _state(WidgetTester tester, DocumentService documents) async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(documents: documents);
  await tester.runAsync(state.initialize);
  addTearDown(state.dispose);
  return state;
}

Widget _app(AppState state) => ChangeNotifierProvider<AppState>.value(
      value: state,
      child: const WifiPrintApp(),
    );

void main() {
  testWidgets('分享进来的文件会被设为当前文件，并切回「打印」页', (tester) async {
    final documents = _FakeDocuments();
    final state = await _state(tester, documents);

    await tester.pumpWidget(_app(state));
    await tester.pump();

    // 先去「文件」页，模拟用户当时不在打印页。
    await tester.tap(find.text('文件').last);
    await tester.pumpAndSettle();
    expect(find.text('文件列表是空的'), findsOneWidget);

    await tester.runAsync(
      () => state.applyShared(
        const SharedPayload(paths: ['/tmp/微信文件.pdf']),
      ),
    );
    await tester.pumpAndSettle();

    expect(documents.received, ['/tmp/微信文件.pdf']);
    expect(state.activeDocument?.name, '微信文件.pdf');
    expect(state.sharedTick, 1);
    expect(state.sharedFailed, 0);

    // 自动回到打印页，并把文件显示在首页卡片上。
    expect(find.text('选择要打印的文件'), findsNothing);
    expect(find.text('微信文件.pdf'), findsWidgets);
  });

  testWidgets('分享的文件读不出来时给出提示，不会静默失败', (tester) async {
    final documents = _FakeDocuments(error: const FormatException('损坏'));
    final state = await _state(tester, documents);

    await tester.pumpWidget(_app(state));
    await tester.pump();

    await tester.runAsync(
      () => state.applyShared(
        const SharedPayload(paths: ['/tmp/打不开.pdf']),
      ),
    );
    await tester.pump();

    expect(state.sharedTick, 1);
    expect(state.sharedFailed, 1);
    expect(state.activeDocument, isNull);
    expect(find.textContaining('没让读取'), findsOneWidget);
  });

  testWidgets('对方没给权限时，提示改用「用其他应用打开」', (tester) async {
    final state = await _state(tester, _FakeDocuments());

    await tester.pumpWidget(_app(state));
    await tester.pump();

    await tester.runAsync(
      () => state.applyShared(const SharedPayload(failed: 1)),
    );
    await tester.pump();

    expect(state.sharedTick, 1);
    expect(state.sharedFailed, 1);
    expect(find.textContaining('用其他应用打开'), findsOneWidget);
  });
}
