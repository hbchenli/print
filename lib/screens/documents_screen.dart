import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app.dart';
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

  /// 长按进入多选后，这里是被选中的文件 id。
  final Set<String> _picked = {};

  bool get _selecting => _picked.isNotEmpty;

  void _togglePick(PrintDocument document) {
    setState(() {
      if (!_picked.remove(document.id)) _picked.add(document.id);
    });
  }

  void _clearPicks() => setState(_picked.clear);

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
      accent: WifiPrintApp.brand,
      secondary: const Color(0xFFD9A15C),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(_selecting ? '已选 ${_picked.length} 个' : '文件'),
          leading: _selecting
              ? IconButton(
                  tooltip: '退出多选',
                  onPressed: _clearPicks,
                  icon: const Icon(Icons.close_rounded),
                )
              : null,
          actions: [
            if (!_selecting)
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
                        selecting: _selecting,
                        picked: _picked.contains(document.id),
                        active: state.activeDocument?.id == document.id,
                        onTap: () {
                          if (_selecting) {
                            _togglePick(document);
                          } else {
                            _open(context, document);
                          }
                        },
                        onLongPress: () {
                          if (_selecting) {
                            _togglePick(document);
                          } else {
                            setState(() => _picked.add(document.id));
                          }
                        },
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
                  child: _selecting
                      ? Row(
                          children: [
                            Expanded(
                              child: Text(
                                '已选 ${_picked.length} 个',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _clearPicks,
                              child: const Text('取消'),
                            ),
                            const SizedBox(width: 4),
                            FilledButton.icon(
                              onPressed: () => _confirmDeletePicked(state),
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 18,
                              ),
                              label: const Text('删除'),
                              style: FilledButton.styleFrom(
                                backgroundColor: theme.colorScheme.error,
                                foregroundColor: theme.colorScheme.onError,
                              ),
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: Text(
                                '共 ${state.documents.length} 个文件 · 长按可多选',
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

  /// 删除多选中的文件；一次确认，逐个删，不会中途弹很多框。
  Future<void> _confirmDeletePicked(AppState state) async {
    final targets = state.documents
        .where((document) => _picked.contains(document.id))
        .toList();
    if (targets.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除 ${targets.length} 个文件'),
        content: Text(
          targets.length == 1
              ? '确定要从列表中移除「${targets.first.name}」吗？'
              : '确定要从列表中移除这 ${targets.length} 个文件吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    for (final document in targets) {
      await state.removeDocument(document);
    }
    if (!mounted) return;
    setState(_picked.clear);
    showAppSnackBar(context, '已删除 ${targets.length} 个文件');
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
    required this.selecting,
    required this.picked,
    required this.active,
    required this.onTap,
    required this.onLongPress,
    required this.onDelete,
  });

  final PrintDocument document;

  /// 是否处于多选模式（由「长按」进入）。
  final bool selecting;
  final bool picked;

  /// 是否是首页正在使用的那个文件。
  final bool active;

  final VoidCallback onTap;
  final VoidCallback onLongPress;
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
    // 图标底色：按纸张与油墨的色系走，避免满屏彩块。
    DocumentKind.image => const [Color(0xFF2E8B8B), Color(0xFF3FA7A0)],
    DocumentKind.pdf => const [Color(0xFFC2534B), Color(0xFFD97A5F)],
    DocumentKind.word => const [Color(0xFF2F5C97), Color(0xFF4479B8)],
    DocumentKind.excel => const [Color(0xFF1B6B54), Color(0xFF3E9A72)],
    DocumentKind.text => const [Color(0xFF6B6A60), Color(0xFF8E8D80)],
    DocumentKind.other => const [Color(0xFF8A887C), Color(0xFFAAA89A)],
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final exists = File(document.path).existsSync();
    final unsupported = PrintService().unsupportedReason(document);
    final statusColor = exists && unsupported == null
        ? theme.colorScheme.onSurfaceVariant
        : theme.colorScheme.error;
    final statusSuffix = !exists
        ? ' · 文件已丢失'
        : unsupported != null
        ? ' · 暂不支持'
        : '';

    final highlighted = selecting ? picked : active;
    return Container(
      decoration: BoxDecoration(
        color: highlighted
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.55)
            : theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: highlighted
            ? Border.all(color: theme.colorScheme.primary, width: 1.4)
            : null,
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2F2C22).withValues(
              alpha: theme.brightness == Brightness.dark ? 0.3 : 0.05,
            ),
            blurRadius: 18,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // 点一下直接看预览；长按进入多选，再批量删。
        onTap: onTap,
        onLongPress: onLongPress,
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
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.3,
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
              if (selecting)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Icon(
                    picked
                        ? Icons.check_circle_rounded
                        : Icons.circle_outlined,
                    size: 21,
                    color: picked
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outline,
                  ),
                )
              else if (active)
                Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: Icon(
                    Icons.check_circle_rounded,
                    size: 19,
                    color: theme.colorScheme.primary,
                  ),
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
