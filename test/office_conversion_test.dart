import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_print/services/office_conversion_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.printgo.wifi_print/office');
  final calls = <MethodCall>[];
  String? stubbedPath;

  setUp(() {
    calls.clear();
    stubbedPath = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'convertToPdf') return stubbedPath;
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('识别可自动转换的旧版 Office 扩展名', () {
    expect(OfficeConversionService.isConvertible('a.doc'), isTrue);
    expect(OfficeConversionService.isConvertible('a.XLS'), isTrue);
    expect(OfficeConversionService.isConvertible('a.ppt'), isTrue);
    expect(OfficeConversionService.isConvertible('a.pptx'), isTrue);
    // OOXML 走内置解析器，保留纸张/方向等用户设置，不由 LibreOffice 转换。
    expect(OfficeConversionService.isConvertible('a.docx'), isFalse);
    expect(OfficeConversionService.isConvertible('a.xlsx'), isFalse);
    expect(OfficeConversionService.isConvertible('a.pdf'), isFalse);
  });

  test('调用原生离线转换并返回 PDF 路径', () async {
    stubbedPath = '/tmp/converted.pdf';
    final path = await const OfficeConversionService().convertToPdf(
      '/tmp/a.doc',
      '/tmp/a.pdf',
    );
    expect(path, '/tmp/converted.pdf');
    expect(calls.single.method, 'convertToPdf');
    expect(calls.single.arguments['sourcePath'], '/tmp/a.doc');
    expect(calls.single.arguments['outputPath'], '/tmp/a.pdf');
  });

  test('转换失败时抛出异常供上层提示', () async {
    stubbedPath = null;
    expect(
      () => const OfficeConversionService().convertToPdf(
        '/tmp/a.doc',
        '/tmp/a.pdf',
      ),
      throwsA(isA<FormatException>()),
    );
  });
}
