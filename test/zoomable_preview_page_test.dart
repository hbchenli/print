import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:wifi_print/widgets/zoomable_preview_page.dart';

void main() {
  testWidgets('双指缩放、放大后拖动、还原及普通滑动翻页', (tester) async {
    final bytes = Uint8List.fromList(
      img.encodePng(img.Image(width: 200, height: 300)),
    );
    var locked = false;
    var page = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => PageView.builder(
              physics: locked ? const NeverScrollableScrollPhysics() : null,
              itemCount: 2,
              onPageChanged: (value) => page = value,
              itemBuilder: (_, index) => ZoomablePreviewPage(
                bytes: bytes,
                onViewportLocked: (value) => setState(() => locked = value),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final viewer = find.byType(InteractiveViewer).first;
    final center = tester.getCenter(viewer);
    final first = await tester.startGesture(
      center - const Offset(40, 0),
      pointer: 1,
    );
    final second = await tester.startGesture(
      center + const Offset(40, 0),
      pointer: 2,
    );
    await tester.pump();
    for (var i = 1; i <= 5; i++) {
      await first.moveTo(center - Offset(40 + i * 16, 0));
      await second.moveTo(center + Offset(40 + i * 16, 0));
      await tester.pump();
    }
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    final controller = tester
        .widget<InteractiveViewer>(viewer)
        .transformationController!;
    expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.5));
    expect(locked, isTrue);
    expect(page, 0);
    expect(find.text('还原'), findsOneWidget);
    final before = controller.value.clone();
    await tester.drag(viewer, const Offset(80, 50));
    await tester.pumpAndSettle();
    expect(controller.value, isNot(before));
    expect(page, 0);
    final enlargedScale = controller.value.getMaxScaleOnAxis();
    final third = await tester.startGesture(
      center - const Offset(100, 0),
      pointer: 3,
    );
    final fourth = await tester.startGesture(
      center + const Offset(100, 0),
      pointer: 4,
    );
    await tester.pump();
    for (var i = 1; i <= 4; i++) {
      await third.moveTo(center - Offset(100 - i * 10, 0));
      await fourth.moveTo(center + Offset(100 - i * 10, 0));
      await tester.pump();
    }
    await third.up();
    await fourth.up();
    await tester.pumpAndSettle();
    expect(controller.value.getMaxScaleOnAxis(), lessThan(enlargedScale));
    expect(controller.value.getMaxScaleOnAxis(), greaterThanOrEqualTo(1));
    await tester.tap(find.text('还原'));
    await tester.pumpAndSettle();
    expect(controller.value.getMaxScaleOnAxis(), 1);
    expect(locked, isFalse);
    expect(find.text('双指放大或缩小'), findsWidgets);
    await tester.drag(find.byType(PageView), const Offset(-650, 0));
    await tester.pumpAndSettle();
    expect(page, 1);
    expect(tester.takeException(), isNull);
  });
}
