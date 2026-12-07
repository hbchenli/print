import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wifi_print/app.dart';
import 'package:wifi_print/state/app_state.dart';

Future<AppState> _readyState(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState();
  await tester.runAsync(state.initialize);
  return state;
}

Widget _app(AppState state) {
  return ChangeNotifierProvider<AppState>.value(
    value: state,
    child: const WifiPrintApp(),
  );
}

void main() {
  testWidgets('应用启动后显示四个标签页', (tester) async {
    final state = await _readyState(tester);
    await tester.pumpWidget(_app(state));
    await tester.pump();

    expect(find.text('随身打印'), findsOneWidget);
    expect(find.text('还没有选择文件'), findsOneWidget);

    await tester.tap(find.text('文件').last);
    await tester.pumpAndSettle();
    expect(find.text('文件列表是空的'), findsOneWidget);

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    expect(find.text('默认打印设置'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('打印测试页'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('打印测试页'), findsOneWidget);

    await tester.tap(find.text('打印机').last);
    await tester.pumpAndSettle();
    expect(find.text('同一 Wi-Fi 下的打印机'), findsOneWidget);
  });

  testWidgets('打印设置面板可以修改纸张', (tester) async {
    final state = await _readyState(tester);
    await tester.pumpWidget(_app(state));
    await tester.pump();

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();

    expect(find.text('A4  210×297 mm'), findsOneWidget);
    await tester.tap(find.text('A4  210×297 mm'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Letter  216×279 mm').last);
    await tester.pumpAndSettle();

    expect(state.settings.paperLabel, 'Letter');
  });
}
