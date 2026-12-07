import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/print_document.dart';
import '../services/print_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'print_preview_screen.dart';

enum _DocumentFilter {
  all('全部'),
  image('图片'),
  pdf('PDF'),
  word('Word'),
  excel('Excel'),
  text('文本');

  const _DocumentFilter(this.label);

  final String label;

  bool matches(PrintDocument document) {
    return switch (this) {
      _DocumentFilter.all => true,
      _DocumentFilter.image => document.kind == DocumentKind.image,
      _DocumentFilter.pdf => document.kind == DocumentKind.pdf,
      _DocumentFilter.word => document.kind == DocumentKind.word,
      _DocumentFilter.excel => document.kind == DocumentKind.excel,
      _DocumentFilter.text => document.kind == DocumentKind.text,
    };
  }
}

class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  _DocumentFilter _filter = _DocumentFilter.all;

  Future<void> _pickFiles() async {
    final state = context.read<AppState>();
    try {
      final documents = await state.pickFiles();
      if (!mounted || documents.isEmpty) return;
      showAppSnackBar(context, '已添加 ${documents.length} 个文件');
    } catch (error) {
      if (mounted) showAppSnackBar(context, '添加文件失败：$error', error: true);
    }
  }

  Future<void> _pickImages({bool fromCamera = false}) async {
    final state = context.read<AppState>();
    try {
      final documents = await state.pickImages(fromCamera: fromCamera);
      if (!mounted || documents.isEmpty) return;
      showAppSnackBar(context, '已添加 ${documents.length} 张图片');
    } catch (error) {
      if (mounted) showAppSnackBar(context, '添加图片失败：$error', error: true);
    }
  }

  Future<void> _open(BuildContext context, PrintDocument document) async {
    final state = context.read<AppState>();
    final reason = PrintService().unsupportedReason(document);
    if (reason != null) {
      showAppSnackBar(context, reason, error: true);
      return;
    }
    state.selectDocument(document);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PrintPreviewScreen(document: document),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final documents = state.documents.where(_filter.matches).toList();
    final theme = Theme.of(context);

    return AppBackdrop(
      accent: const Color(0xFF6E4BFF),
      secondary: const Color(0xFF2F5BFF),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('文件'),
          actions: [
            IconButton(
              tooltip: '添加文件',
              onPressed: _pickFiles,
              icon: const Icon(Icons.add_rounded),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final filter in _DocumentFilter.values)
                  ChoiceChip(
                    label: Text(filter.label),
                    selected: _filter == filter,
                    onSelected: (_) => setState(() => _filter = filter),
                  ),
              ],
            ),
          ),
          Expanded(
            child: state.documents.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      EmptyState(
                        icon: Icons.folder_open,
                        title: '文件列表是空的',
                        message: '添加 PDF、Word、Excel、图片或文本文件，之后可以随时选择打印。'
                            '文件会复制到应用私有目录，不会被系统随意清理。',
                        action: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton.icon(
                              onPressed: _pickFiles,
                              icon: const Icon(Icons.attach_file, size: 18),
                              label: const Text('选择文件'),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: () => _pickImages(),
                              icon: const Icon(
                                Icons.photo_library_outlined,
                                size: 18,
                              ),
                              label: const Text('选择图片'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _pickImages(fromCamera: true),
                              icon: const Icon(
                                Icons.photo_camera_outlined,
                                size: 18,
                              ),
                              label: const Text('拍照'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : documents.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      EmptyState(
                        icon: Icons.filter_alt_off_outlined,
                        title: '没有${_filter.label}类型的文件',
                        message: '切换到「全部」查看其他文件。',
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                    itemCount: documents.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final document = documents[index];
                      return _DocumentCard(
                        document: document,
                        selected: state.activeDocument?.id == document.id,
                        onSelect: () => state.selectDocument(document),
                        onPreview: () => _open(context, document),
                        onDelete: () => _confirmDelete(context, document),
                      );
                    },
                  ),
          ),
          if (state.documents.isNotEmpty)
            Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                border: Border(
                  top: BorderSide(
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.8,
                    ),
                  ),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '共 ${state.documents.length} 个文件',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _pickFiles,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('添加'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    PrintDocument document,
  ) async {
    final state = context.read<AppState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('移除文件'),
        content: Text('确定要从列表中移除「${document.name}」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (ok == true) await state.removeDocument(document);
  }
}

class _DocumentCard extends StatelessWidget {
  const _DocumentCard({
    required this.document,
    required this.selected,
    required this.onSelect,
    required this.onPreview,
    required this.onDelete,
  });

  final PrintDocument document;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onPreview;
  final VoidCallback onDelete;

  IconData get _icon => switch (document.kind) {
    DocumentKind.image => Icons.image_outlined,
    DocumentKind.pdf => Icons.picture_as_pdf_outlined,
    DocumentKind.text => Icons.article_outlined,
    DocumentKind.word => Icons.description_outlined,
    DocumentKind.excel => Icons.table_chart_outlined,
    DocumentKind.other => Icons.insert_drive_file_outlined,
  };

  /// 不同文件类型用不同颜色，方便快速扫视。
  List<Color> get _tint => switch (document.kind) {
    DocumentKind.image => const [Color(0xFF22C7D6), Color(0xFF2F80FF)],
    DocumentKind.pdf => const [Color(0xFFFF5A6E), Color(0xFFFF8A5C)],
    DocumentKind.word => const [Color(0xFF3B6BFF), Color(0xFF6E4BFF)],
    DocumentKind.excel => const [Color(0xFF19B36B), Color(0xFF22C7A8)],
    DocumentKind.text => const [Color(0xFF6B7280), Color(0xFF9AA3B2)],
    DocumentKind.other => const [Color(0xFF8A93A6), Color(0xFFB3BAC7)],
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final exists = File(document.path).existsSync();
    final unsupported = PrintService().unsupportedReason(document);
    final blocked = !exists || unsupported != null;
    final statusColor = exists && unsupported == null
        ? theme.colorScheme.onSurfaceVariant
        : theme.colorScheme.error;
    final statusSuffix = !exists
        ? ' · 文件已丢失'
        : unsupported != null
        ? ' · 需转换格式'
        : '';

    return Container(
      decoration: BoxDecoration(
        color: selected
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.55)
            : theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: selected
            ? Border.all(color: theme.colorScheme.primary, width: 1.4)
            : null,
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF101828).withValues(
              alpha: theme.brightness == Brightness.dark ? 0.3 : 0.05,
            ),
            blurRadius: 18,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onSelect,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: _tint,
                  ),
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: [
                    BoxShadow(
                      color: _tint.first.withValues(alpha: 0.32),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(_icon, size: 21, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      document.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${document.kindLabel} · ${document.sizeLabel}$statusSuffix',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: Icon(
                    Icons.check_circle_rounded,
                    size: 19,
                    color: theme.colorScheme.primary,
                  ),
                ),
              IconButton(
                tooltip: unsupported ?? '预览',
                visualDensity: VisualDensity.compact,
                onPressed: blocked ? null : onPreview,
                icon: const Icon(Icons.visibility_outlined, size: 19),
              ),
              IconButton(
                tooltip: '移除',
                visualDensity: VisualDensity.compact,
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, size: 19),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
