import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wifi_print/app.dart';
import 'package:wifi_print/models/print_settings.dart';
import 'package:wifi_print/state/app_state.dart';
import 'package:wifi_print/widgets/print_settings_panel.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('打印设置选中项有高对比底色和勾选，切换同步参数（dark=$dark）', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      addTearDown(state.dispose);
      await tester.runAsync(state.initialize);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: state, child: const WifiPrintApp()),
      );
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      final theme = (dark ? app.darkTheme : app.theme)!;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: SingleChildScrollView(
                child: PrintSettingsPanel(totalPages: 8),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final style = theme.segmentedButtonTheme.style!;
      const selected = {WidgetState.selected};
      expect(
        style.backgroundColor!.resolve(selected),
        theme.colorScheme.primary,
      );
      expect(
        style.foregroundColor!.resolve(selected),
        theme.colorScheme.onPrimary,
      );
      expect(
        style.backgroundColor!.resolve({}),
        isNot(theme.colorScheme.primary),
      );
      var direction = tester.widget<SegmentedButton<PageOrientation>>(
        find.byType(SegmentedButton<PageOrientation>),
      );
      expect(direction.showSelectedIcon, isTrue);
      expect(direction.selected, {PageOrientation.portrait});
      await tester.tap(find.text('横向'));
      await tester.pumpAndSettle();
      expect(state.settings.orientation, PageOrientation.landscape);
      direction = tester.widget<SegmentedButton<PageOrientation>>(
        find.byType(SegmentedButton<PageOrientation>),
      );
      expect(direction.selected, {PageOrientation.landscape});
      await tester.ensureVisible(find.text('指定页码'));
      await tester.tap(find.text('指定页码'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('奇数页'));
      await tester.tap(find.text('奇数页'));
      await tester.pumpAndSettle();
      expect(state.settings.pageRange, '奇数页');
      final chip = find
          .ancestor(of: find.text('奇数页'), matching: find.byType(InkWell))
          .first;
      expect(
        find.descendant(of: chip, matching: find.byIcon(Icons.check_rounded)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
