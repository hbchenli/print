import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wifi_print/models/print_settings.dart';
import 'package:wifi_print/state/app_state.dart';
import 'package:wifi_print/widgets/print_settings_panel.dart';

void main() {
  testWidgets('注入式设置面板只改局部草稿，不写全局设置', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    addTearDown(state.dispose);
    await tester.runAsync(state.initialize);

    PrintSettings? captured;
    PrintSettings draft = PrintSettings(orientation: PageOrientation.portrait);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PrintSettingsPanel(
                totalPages: 8,
                settings: draft,
                onChanged: (value) => captured = value,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 点「横向」应只回调局部值，不改全局 AppState。
    await tester.tap(find.text('横向'));
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured!.orientation, PageOrientation.landscape);
    expect(state.settings.orientation, PageOrientation.portrait);
  });
}
