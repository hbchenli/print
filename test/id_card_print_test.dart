import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wifi_print/models/print_settings.dart';
import 'package:wifi_print/screens/id_card_camera_screen.dart';
import 'package:wifi_print/screens/id_card_print_screen.dart';
import 'package:wifi_print/screens/print_preview_screen.dart';
import 'package:wifi_print/services/document_service.dart';
import 'package:wifi_print/services/id_card_service.dart';
import 'package:wifi_print/state/app_state.dart';
import 'package:wifi_print/utils/pdf_page_count.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/camera'),
          (_) async => throw PlatformException(code: 'CameraUnavailable'),
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/camera'),
          null,
        );
  });

  Uint8List face(int red) {
    final image = img.Image(width: 86, height: 54);
    img.fill(image, color: img.ColorRgb8(red, 100, 100));
    return Uint8List.fromList(img.encodePng(image));
  }

  Future<void> returnPhoto(WidgetTester tester, Uint8List? bytes) async {
    Navigator.of(tester.element(find.byType(IdCardCameraScreen))).pop(bytes);
    await tester.pumpAndSettle();
  }

  Future<void> waitForPreview(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (find.text('当前环境无法渲染预览').evaluate().isNotEmpty) break;
    }
    expect(find.byType(PrintPreviewScreen), findsOneWidget);
    expect(find.text('预览生成失败'), findsNothing);
    expect(find.text('当前环境无法渲染预览'), findsOneWidget);
    await tester.pumpAndSettle();
  }

  testWidgets('两面拍齐才可预览，取消重拍保留原照片，生成的 PDF 可恢复', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final directory = Directory.systemTemp.createTempSync('id_card_test');
    addTearDown(() => directory.deleteSync(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => directory.path,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final state = AppState();
    addTearDown(state.dispose);
    await tester.runAsync(state.initialize);
    await state.updateSettings(
      PrintSettings(
        paperSize: PaperSize.a5,
        pageRange: '2-3',
        orientation: PageOrientation.landscape,
      ),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: const MaterialApp(home: IdCardPrintScreen()),
      ),
    );
    final previewButton = find.widgetWithText(FilledButton, '预览并打印');
    expect(tester.widget<FilledButton>(previewButton).onPressed, isNull);

    await tester.tap(find.text('拍摄人像面'));
    await tester.pumpAndSettle();
    await returnPhoto(tester, face(200));
    expect(find.byType(Image), findsOneWidget);
    expect(tester.widget<FilledButton>(previewButton).onPressed, isNull);

    // 取消国徽面拍摄不会补出一张空白图片。
    await tester.tap(find.text('拍摄国徽面'));
    await tester.pumpAndSettle();
    await returnPhoto(tester, null);
    expect(tester.widget<FilledButton>(previewButton).onPressed, isNull);

    await tester.tap(find.text('拍摄国徽面'));
    await tester.pumpAndSettle();
    await returnPhoto(tester, face(40));
    expect(find.byType(Image), findsNWidgets(2));
    expect(tester.widget<FilledButton>(previewButton).onPressed, isNotNull);

    final front = tester.widget<Image>(find.byType(Image).first).image;
    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();
    await returnPhoto(tester, null);
    expect(tester.widget<Image>(find.byType(Image).first).image, front);

    await tester.tap(previewButton);
    await waitForPreview(tester);
    expect(find.byType(PrintPreviewScreen), findsOneWidget);
    expect(state.documents, hasLength(1));
    expect(state.settings.paperSize, PaperSize.a4);
    expect(state.settings.orientation, PageOrientation.portrait);
    expect(state.settings.scaleMode, ScaleMode.actual);
    expect(state.settings.pageRange, isEmpty);

    await tester.runAsync(() async {
      final restored = await DocumentService().loadImported();
      expect(restored, hasLength(1));
      expect(restored.single.name, '身份证正反面.pdf');
      final bytes = await File(restored.single.path).readAsBytes();
      expect(PdfPageCount.fromBytes(bytes), 1);
    });

    Navigator.of(tester.element(find.byType(PrintPreviewScreen))).pop();
    await tester.pumpAndSettle();
    await tester.tap(previewButton);
    await waitForPreview(tester);
    expect(find.byType(PrintPreviewScreen), findsOneWidget);
    expect(state.documents, hasLength(1), reason: '重复预览不重复保存相同的身份证');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('相机打不开时显示重试和返回入口', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: IdCardCameraScreen(side: IdCardSide.front)),
    );
    await tester.pumpAndSettle();
    expect(find.text('相机暂时无法打开，请关闭其他使用相机的应用后重试。'), findsOneWidget);
    expect(find.text('重新打开相机'), findsOneWidget);
    expect(tester.widget<Text>(find.text('拍摄人像面')).style?.color, Colors.white);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) => widget is IconButton && widget.tooltip == '拍摄人像面',
            ),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('相机权限被拒绝时说明如何开启权限', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/camera'),
      (_) async => throw PlatformException(code: 'CameraAccessDenied'),
    );
    await tester.pumpWidget(
      const MaterialApp(home: IdCardCameraScreen(side: IdCardSide.back)),
    );
    await tester.pumpAndSettle();
    expect(find.text('需要相机权限才能拍摄，请在系统设置中允许三色打印使用相机。'), findsOneWidget);
  });
}
