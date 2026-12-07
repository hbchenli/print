import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../models/print_document.dart';

/// 负责选择文件/图片，并复制到应用私有目录，避免系统清理临时文件。
class DocumentService {
  final ImagePicker _imagePicker = ImagePicker();

  /// 可直接转换的格式，加上会被识别但会提示「需转换」的遗留格式，
  /// 这样用户选中 .doc / .xls 时能看到明确说明，而不是「无法选择」。
  static const List<String> supportedExtensions = [
    'pdf',
    'png',
    'jpg',
    'jpeg',
    'webp',
    'heic',
    'heif',
    'bmp',
    'gif',
    'tif',
    'tiff',
    'txt',
    'md',
    'csv',
    'log',
    'docx',
    'xlsx',
    'doc',
    'xls',
    'ppt',
    'pptx',
  ];

  Future<List<PrintDocument>> pickFiles() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: '选择要打印的文件',
      type: FileType.custom,
      allowedExtensions: supportedExtensions,
    );
    return _importPaths(
      files.map((file) => file.path).whereType<String>(),
    );
  }

  Future<List<PrintDocument>> pickImages({bool fromCamera = false}) async {
    final List<XFile> files;
    if (fromCamera) {
      final file = await _imagePicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 95,
      );
      files = file == null ? const [] : [file];
    } else {
      files = await _imagePicker.pickMultiImage(imageQuality: 95);
    }
    return _importPaths(files.map((file) => file.path));
  }

  /// 导入应用外部（例如微信/QQ 分享）传来的本地文件路径。
  Future<List<PrintDocument>> importShared(Iterable<String> paths) =>
      _importPaths(paths);

  Future<List<PrintDocument>> _importPaths(Iterable<String> paths) async {
    final root = await getApplicationDocumentsDirectory();
    final importDir = Directory('${root.path}/imports');
    if (!await importDir.exists()) {
      await importDir.create(recursive: true);
    }

    final result = <PrintDocument>[];
    for (final path in paths) {
      final source = File(path);
      if (!await source.exists()) continue;

      // 分享进来时原生侧会在文件名前加时间戳避免重名，展示前去掉。
      final raw = path.split(Platform.pathSeparator).last;
      final name = raw.replaceFirst(RegExp(r'^\d{10,}_'), '').trim();
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final target = File('${importDir.path}/${stamp}_$name');
      await source.copy(target.path);

      result.add(
        PrintDocument(
          id: target.path,
          name: name,
          path: target.path,
          kind: PrintDocument.kindFromName(name),
          sizeBytes: await target.length(),
        ),
      );
    }
    return result;
  }

  Future<void> delete(PrintDocument document) async {
    try {
      final file = File(document.path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // 文件可能已被系统清理，忽略。
    }
  }

  /// 重新扫描应用私有目录中已导入的文件（用于启动时恢复列表）。
  Future<List<PrintDocument>> loadImported() async {
    try {
      final root = await getApplicationDocumentsDirectory();
      final importDir = Directory('${root.path}/imports');
      if (!await importDir.exists()) return const [];

      final files = await importDir
          .list()
          .where((entity) => entity is File)
          .cast<File>()
          .toList();
      files.sort(
        (a, b) => b.path.compareTo(a.path),
      );

      final result = <PrintDocument>[];
      for (final file in files) {
        if (!file.path.toLowerCase().endsWith('.pdf') &&
            !supportedExtensions.any(
              (ext) => file.path.toLowerCase().endsWith('.$ext'),
            )) {
          continue;
        }
        final name = file.uri.pathSegments.last;
        // 文件名形如 1700000000000000_原始名称，展示时去掉前缀。
        final displayName = RegExp(r'^\d+_').hasMatch(name)
            ? name.replaceFirst(RegExp(r'^\d+_'), '')
            : name;
        result.add(
          PrintDocument(
            id: file.path,
            name: displayName,
            path: file.path,
            kind: PrintDocument.kindFromName(displayName),
            sizeBytes: await file.length(),
          ),
        );
      }
      return result;
    } catch (_) {
      return const [];
    }
  }
}
