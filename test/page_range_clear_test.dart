import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wifi_print/state/app_state.dart';
import 'package:wifi_print/widgets/print_settings_panel.dart';

void main() {
  testWidgets('清空指定页码输入框后仍停留在指定页码界面', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    addTearDown(state.dispose);
    await tester.runAsync(state.initialize);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PrintSettingsPanel(totalPages: 8),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 进入「指定页码」。
    await tester.tap(find.text('指定页码'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    // 把输入框内容全部删掉：不应跳回「全部页面」，输入框要还在。
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });
}
