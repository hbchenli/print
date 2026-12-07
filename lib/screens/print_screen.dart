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
          initialChildSize: 0.88,
          minChildSize: 0.5,
          maxChildSize: 0.96,
          builder: (context, controller) {
            return ListView(
              controller: controller,
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                28 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              children: [
                Text(
                  '打印设置',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 20),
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
    final document = state.activeDocument;

    return Scaffold(
      appBar: AppBar(
        title: const Text('随身打印'),
        actions: [
          IconButton(
            tooltip: '刷新网络信息',
            onPressed: state.refreshNetwork,
            icon: const Icon(Icons.wifi_find_outlined, size: 22),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: !state.initialized
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    children: [
                      _NetworkStrip(state: state),
                      const SizedBox(height: 20),
                      _ContentSection(
                        state: state,
                        selected: document,
                        onPickFiles: _pickFiles,
                        onPickImages: _pickImages,
                      ),
                      const SizedBox(height: 12),
                      _StatusSection(
                        state: state,
                        onOpenPrinters: widget.onOpenPrinters,
                        onEditSettings: _openSettingsSheet,
                      ),
                      if (state.rawPrinter != null) ...[
                        const SizedBox(height: 12),
                        _RawNotice(name: state.rawPrinter!.name),
                      ],
                      if (state.canDirectPrint &&
                          state.systemPrinter != null) ...[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _print(direct: true),
                          icon: const Icon(Icons.bolt, size: 18),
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
      bottomNavigationBar: _ActionBar(
        busy: _busy,
        onPreview: document == null ? null : _preview,
        onPrint: document == null || _busy ? null : () => _print(direct: false),
      ),
    );
  }
}

/// 顶部网络状态：一行文字 + 状态点，不使用渐变卡片。
class _NetworkStrip extends StatelessWidget {
  const _NetworkStrip({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final connected = state.wifi.connected;
    final color = connected
        ? theme.colorScheme.primary
        : theme.colorScheme.error;

    return Row(
      children: [
        Icon(
          connected ? Icons.wifi : Icons.wifi_off,
          size: 16,
          color: color,
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            connected
                ? '${state.wifi.displayName}  ·  ${state.wifi.ip}'
                : '未连接 Wi-Fi，请连接与打印机相同的网络',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        StatusDot(label: connected ? '在线' : '离线', color: color),
      ],
    );
  }
}

/// 待打印内容区。
class _ContentSection extends StatelessWidget {
  const _ContentSection({
    required this.state,
    required this.selected,
    required this.onPickFiles,
    required this.onPickImages,
  });

  final AppState state;
  final PrintDocument? selected;
  final VoidCallback onPickFiles;
  final void Function({bool fromCamera}) onPickImages;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final document = selected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('待打印', style: theme.textTheme.titleMedium),
            if (state.documents.isNotEmpty) ...[
              const SizedBox(width: 6),
              Text(
                '${state.documents.length}',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const Spacer(),
            IconButton(
              tooltip: '添加文件',
              onPressed: onPickFiles,
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (document == null)
          SectionCard(
            padding: const EdgeInsets.fromLTRB(18, 26, 18, 22),
            child: Column(
              children: [
                Icon(
                  Icons.description_outlined,
                  size: 32,
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.5,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '还没有选择文件',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '支持 PDF、Word、Excel、图片与纯文本',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: onPickFiles,
                        icon: const Icon(Icons.attach_file, size: 18),
                        label: const Text('选文件'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => onPickImages(),
                        icon: const Icon(
                          Icons.photo_library_outlined,
                          size: 18,
                        ),
                        label: const Text('相册'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    IconButton.outlined(
                      tooltip: '拍照',
                      onPressed: () => onPickImages(fromCamera: true),
                      icon: const Icon(Icons.photo_camera_outlined, size: 20),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          SectionCard(
            padding: const EdgeInsets.fromLTRB(16, 16, 10, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        _iconFor(document),
                        color: theme.colorScheme.onPrimaryContainer,
                        size: 22,
                      ),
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
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${document.kindLabel} · ${document.sizeLabel}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '移除',
                      onPressed: () => state.removeDocument(document),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                if (state.documents.length > 1) ...[
                  const SizedBox(height: 4),
                  const Divider(indent: 0, endIndent: 6),
                  for (final item in state.documents)
                    if (item.id != document.id)
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => state.selectDocument(item),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 9, 6, 9),
                          child: Row(
                            children: [
                              Icon(
                                _iconFor(item),
                                size: 17,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  IconData _iconFor(PrintDocument document) => switch (document.kind) {
    DocumentKind.image => Icons.image_outlined,
    DocumentKind.pdf => Icons.picture_as_pdf_outlined,
    DocumentKind.text => Icons.article_outlined,
    DocumentKind.word => Icons.description_outlined,
    DocumentKind.excel => Icons.table_chart_outlined,
    DocumentKind.other => Icons.insert_drive_file_outlined,
  };
}

/// 打印机 + 打印设置，合并为一张分组列表。
class _StatusSection extends StatelessWidget {
  const _StatusSection({
    required this.state,
    required this.onOpenPrinters,
    required this.onEditSettings,
  });

  final AppState state;
  final VoidCallback? onOpenPrinters;
  final VoidCallback onEditSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final system = state.systemPrinter;
    final fallback = state.defaultPrinter;

    final String printerTitle;
    final String printerSubtitle;
    if (system != null) {
      printerTitle = system.name;
      printerSubtitle = system.url;
    } else if (fallback != null) {
      printerTitle = fallback.name;
      printerSubtitle = '${fallback.protocolLabel} · ${fallback.addressLabel}';
    } else {
      printerTitle = '选择打印机';
      printerSubtitle = '扫描局域网打印机或使用系统打印';
    }

    final settings = state.settings;
    final summary = [
      settings.paperLabel,
      settings.orientationLabel,
      settings.colorLabel,
      '${settings.copies} 份',
      settings.qualityLabel,
    ].join(' · ');

    return GroupCard(
      children: [
        ListRow(
          icon: Icons.print_outlined,
          title: printerTitle,
          subtitle: printerSubtitle,
          onTap: onOpenPrinters,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (system != null)
                IconButton(
                  tooltip: '清除直连打印机',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => state.setSystemPrinter(null),
                  icon: const Icon(Icons.link_off, size: 18),
                ),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.6,
                ),
              ),
            ],
          ),
        ),
        ListRow(
          icon: Icons.tune,
          title: '打印设置',
          subtitle: summary,
          onTap: onEditSettings,
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
          ),
        ),
      ],
    );
  }
}

/// RAW 直连说明。
class _RawNotice extends StatelessWidget {
  const _RawNotice({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            Icons.bolt_outlined,
            size: 17,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '将直连 $name（RAW 9100）',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 底部固定操作栏。
class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.busy,
    required this.onPreview,
    required this.onPrint,
  });

  final bool busy;
  final VoidCallback? onPreview;
  final VoidCallback? onPrint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.8),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: onPreview,
                icon: const Icon(Icons.visibility_outlined, size: 18),
                label: const Text('预览'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 50),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: onPrint,
                  icon: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.print_rounded, size: 19),
                  label: Text(busy ? '正在发送…' : '打印'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    textStyle: theme.textTheme.labelLarge?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
