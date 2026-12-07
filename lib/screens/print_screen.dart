import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/print_document.dart';
import '../services/print_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/print_settings_panel.dart';
import 'print_preview_screen.dart';

class PrintScreen extends StatefulWidget {
  const PrintScreen({super.key, this.onOpenPrinters});

  /// 跳转到「打印机」标签页。
  final VoidCallback? onOpenPrinters;

  @override
  State<PrintScreen> createState() => _PrintScreenState();
}

class _PrintScreenState extends State<PrintScreen> {
  bool _busy = false;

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

  Future<void> _print({required bool direct}) async {
    final state = context.read<AppState>();
    final document = state.activeDocument;
    if (document == null) {
      showAppSnackBar(context, '请先添加要打印的文件', error: true);
      return;
    }

    final service = PrintService();
    final reason = service.unsupportedReason(document);
    if (reason != null) {
      showAppSnackBar(context, reason, error: true);
      return;
    }

    // 没有 IPP/AirPrint 的打印机走厂商私有协议直连。
    final rawPrinter = state.rawPrinter;
    if (rawPrinter != null && !direct) {
      await _printRaw(rawPrinter.name);
      return;
    }

    setState(() => _busy = true);
    try {
      final ok = await service.print(
        document: document,
        settings: state.settings,
        printer: state.systemPrinter,
        direct: direct,
      );
      if (!mounted) return;
      if (ok) {
        showAppSnackBar(context, '已发送「${document.name}」到打印机');
      }
    } catch (error) {
      if (mounted) showAppSnackBar(context, '打印失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// RAW(9100) 直连打印，带逐页进度提示。
  Future<void> _printRaw(String printerName) async {
    final state = context.read<AppState>();
    final document = state.activeDocument;
    if (document == null) return;

    setState(() => _busy = true);
    try {
      await state.printRaw(
        document: document,
        onProgress: (page, total) {
          if (!mounted) return;
          showAppSnackBar(
            context,
            total > 0 ? '正在发送第 $page/$total 页…' : '正在发送第 $page 页…',
          );
        },
      );
      if (!mounted) return;
      showAppSnackBar(context, '「${document.name}」数据已发送到 $printerName，请确认实际出纸');
    } catch (error) {
      if (mounted) showAppSnackBar(context, '打印失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _preview() {
    final document = context.read<AppState>().activeDocument;
    if (document == null) {
      showAppSnackBar(context, '请先添加要打印的文件', error: true);
      return;
    }
    final reason = PrintService().unsupportedReason(document);
    if (reason != null) {
      showAppSnackBar(context, reason, error: true);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PrintPreviewScreen(document: document),
      ),
    );
  }

  void _openSettingsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.85,
          minChildSize: 0.5,
          maxChildSize: 0.96,
          builder: (context, controller) {
            return ListView(
              controller: controller,
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                24 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              children: [
                Text(
                  '打印设置',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                const PrintSettingsPanel(),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final document = state.activeDocument;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('随身打印'),
            Text(
              state.wifi.displayName,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '刷新网络信息',
            onPressed: state.refreshNetwork,
            icon: const Icon(Icons.wifi_find_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: !state.initialized
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      _NetworkBanner(state: state),
                      const SizedBox(height: 12),
                      SectionCard(
                        title: '打印内容',
                        icon: Icons.description_outlined,
                        action: Text(
                          '${state.documents.length} 个',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton.tonalIcon(
                                  onPressed: _pickFiles,
                                  icon: const Icon(Icons.attach_file),
                                  label: const Text('文件'),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: () => _pickImages(),
                                  icon: const Icon(
                                    Icons.photo_library_outlined,
                                  ),
                                  label: const Text('相册'),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: () =>
                                      _pickImages(fromCamera: true),
                                  icon: const Icon(Icons.photo_camera_outlined),
                                  label: const Text('拍照'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (state.documents.isEmpty)
                              const EmptyState(
                                compact: true,
                                icon: Icons.note_add_outlined,
                                title: '还没有待打印的文件',
                                message: '支持 PDF、Word、Excel、图片、纯文本，也可以直接拍照打印。',
                              )
                            else
                              for (final item in state.documents)
                                _DocumentTile(
                                  document: item,
                                  selected: item.id == document?.id,
                                  onSelect: () => state.selectDocument(item),
                                  onDelete: () => state.removeDocument(item),
                                ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      _PrinterCard(
                        state: state,
                        onOpenPrinters: widget.onOpenPrinters,
                      ),
                      const SizedBox(height: 12),
                      _SettingsSummaryCard(
                        state: state,
                        onEdit: _openSettingsSheet,
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: document == null ? null : _preview,
                              icon: const Icon(Icons.preview_outlined),
                              label: const Text('预览'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: document == null || _busy
                                  ? null
                                  : () => _print(direct: false),
                              icon: const Icon(Icons.print),
                              label: const Text('打印'),
                            ),
                          ),
                        ],
                      ),
                      if (state.rawPrinter != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.secondaryContainer
                                .withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.print_outlined,
                                size: 18,
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '将直连 ${state.rawPrinter!.name}'
                                  '（RAW 9100，不走系统打印）',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color:
                                        theme.colorScheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (state.canDirectPrint &&
                          state.systemPrinter != null) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _print(direct: true),
                          icon: const Icon(Icons.bolt),
                          label: Text(
                            '直接打印到 ${state.systemPrinter!.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _NetworkBanner extends StatelessWidget {
  const _NetworkBanner({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final connected = state.wifi.connected;
    final color = connected
        ? theme.colorScheme.primary
        : theme.colorScheme.error;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.primaryContainer.withValues(alpha: 0.7),
            theme.colorScheme.surfaceContainerLow,
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          Icon(
            connected ? Icons.wifi : Icons.wifi_off,
            color: connected ? theme.colorScheme.primary : color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.wifi.displayName,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  connected ? 'IP ${state.wifi.ip}' : '请连接与打印机相同的 Wi-Fi 网络',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          StatusDot(
            label: connected ? '在线' : '离线',
            color: connected ? theme.colorScheme.primary : color,
          ),
        ],
      ),
    );
  }
}

class _DocumentTile extends StatelessWidget {
  const _DocumentTile({
    required this.document,
    required this.selected,
    required this.onSelect,
    required this.onDelete,
  });

  final PrintDocument document;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onDelete;

  IconData get _icon => switch (document.kind) {
    DocumentKind.image => Icons.image_outlined,
    DocumentKind.pdf => Icons.picture_as_pdf_outlined,
    DocumentKind.text => Icons.article_outlined,
    DocumentKind.word => Icons.description_outlined,
    DocumentKind.excel => Icons.table_chart_outlined,
    DocumentKind.other => Icons.insert_drive_file_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unsupported = PrintService().unsupportedReason(document);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.55)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onSelect,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Icon(
                  _icon,
                  color: selected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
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
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      Text(
                        '${document.kindLabel} · ${document.sizeLabel}'
                        '${unsupported == null ? '' : ' · 需转换格式'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: unsupported == null
                              ? theme.colorScheme.onSurfaceVariant
                              : theme.colorScheme.error,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Icon(
                    Icons.check_circle,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                IconButton(
                  tooltip: '移除',
                  visualDensity: VisualDensity.compact,
                  onPressed: onDelete,
                  icon: const Icon(Icons.close, size: 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PrinterCard extends StatelessWidget {
  const _PrinterCard({required this.state, this.onOpenPrinters});

  final AppState state;
  final VoidCallback? onOpenPrinters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final system = state.systemPrinter;
    final fallback = state.defaultPrinter;

    final String title;
    final String subtitle;
    if (system != null) {
      title = system.name;
      subtitle = state.canDirectPrint
          ? '直连打印机 · ${system.url}'
          : '系统打印机 · ${system.url}';
    } else if (fallback != null) {
      title = fallback.name;
      final raw = state.rawPrinter;
      subtitle = raw?.id == fallback.id
          ? '直连打印机 · RAW (9100) · ${raw!.addressLabel}'
          : '${fallback.protocolLabel} · ${fallback.addressLabel}';
    } else {
      title = '未选择打印机';
      subtitle = '扫描局域网打印机，或使用系统打印对话框选择。';
    }

    return SectionCard(
      title: '打印机',
      icon: Icons.print_outlined,
      action: TextButton(onPressed: onOpenPrinters, child: const Text('管理')),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: theme.colorScheme.secondaryContainer,
            child: Icon(
              system != null ? Icons.bolt : Icons.router_outlined,
              color: theme.colorScheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (system != null)
            IconButton(
              tooltip: '清除直连打印机',
              onPressed: () => state.setSystemPrinter(null),
              icon: const Icon(Icons.link_off),
            ),
        ],
      ),
    );
  }
}

class _SettingsSummaryCard extends StatelessWidget {
  const _SettingsSummaryCard({required this.state, required this.onEdit});

  final AppState state;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final settings = state.settings;
    final chips = <String>[
      settings.paperLabel,
      settings.orientationLabel,
      settings.scaleLabel,
      settings.colorLabel,
      settings.duplexLabel,
      '${settings.copies} 份',
      settings.qualityLabel,
    ];

    return SectionCard(
      title: '打印设置',
      icon: Icons.tune,
      action: TextButton(onPressed: onEdit, child: const Text('调整')),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final label in chips)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
        ],
      ),
    );
  }
}
