import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app.dart';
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

    return AppBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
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
                      _HeroCard(
                        state: state,
                        document: document,
                        onPickFiles: _pickFiles,
                        onPickImages: _pickImages,
                      ),
                      if (state.documents.length > 1) ...[
                        const SizedBox(height: 10),
                        _DocumentSwitcher(
                          state: state,
                          active: document,
                          onManage: _pickFiles,
                        ),
                      ],
                      const SizedBox(height: 18),
                      _SectionLabel(label: '打印目标'),
                      const SizedBox(height: 8),
                      _StatusSection(
                        state: state,
                        onOpenPrinters: widget.onOpenPrinters,
                        onEditSettings: _openSettingsSheet,
                      ),
                      if (state.rawPrinter != null) ...[
                        const SizedBox(height: 10),
                        _RawNotice(name: state.rawPrinter!.name),
                      ],
                      if (state.canDirectPrint &&
                          state.systemPrinter != null) ...[
                        const SizedBox(height: 10),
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
      ),
    );
  }
}

/// 渐变首要卡片：把网络状态、当前文件和添加入口合成一块。
class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.state,
    required this.document,
    required this.onPickFiles,
    required this.onPickImages,
  });

  final AppState state;
  final PrintDocument? document;
  final VoidCallback onPickFiles;
  final void Function({bool fromCamera}) onPickImages;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final connected = state.wifi.connected;
    final current = document;

    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [WifiPrintApp.brand, WifiPrintApp.brandAlt],
                ),
              ),
            ),
          ),
          Positioned(
            right: -46,
            top: -58,
            child: _Blob(size: 168, opacity: 0.16),
          ),
          Positioned(
            left: -34,
            bottom: -70,
            child: _Blob(size: 150, opacity: 0.1),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _GlassChip(
                      icon: connected ? Icons.wifi : Icons.wifi_off,
                      label: connected
                          ? (state.wifi.ip ?? state.wifi.displayName)
                          : '未连接 Wi-Fi',
                    ),
                    const Spacer(),
                    _GlassChip(
                      icon: Icons.layers_outlined,
                      label: '${state.documents.length} 个文件',
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (current == null) ...[
                  const Text(
                    '还没有选择文件',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'PDF · Word · Excel · 图片 · 纯文本',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.82),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ] else ...[
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(
                          _iconFor(current),
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              current.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${current.kindLabel} · ${current.sizeLabel}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: Colors.white.withValues(alpha: 0.8),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '移除',
                        onPressed: () => state.removeDocument(current),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _GlassButton(
                        icon: Icons.attach_file,
                        label: '选择文件',
                        onTap: onPickFiles,
                        filled: true,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: _GlassButton(
                        icon: Icons.photo_library_outlined,
                        label: '相册',
                        onTap: () => onPickImages(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _GlassButton(
                      icon: Icons.photo_camera_outlined,
                      label: '拍照',
                      onTap: () => onPickImages(fromCamera: true),
                      compact: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _iconFor(PrintDocument document) => switch (document.kind) {    DocumentKind.image => Icons.image_outlined,
    DocumentKind.pdf => Icons.picture_as_pdf_outlined,
    DocumentKind.text => Icons.article_outlined,
    DocumentKind.word => Icons.description_outlined,
    DocumentKind.excel => Icons.table_chart_outlined,
    DocumentKind.other => Icons.insert_drive_file_outlined,
  };
}

class _Blob extends StatelessWidget {
  const _Blob({required this.size, required this.opacity});

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            Colors.white.withValues(alpha: opacity),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0.25, 1],
        ),
      ),
    );
  }
}

class _GlassChip extends StatelessWidget {
  const _GlassChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassButton extends StatelessWidget {
  const _GlassButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = false,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final bg = filled
        ? Colors.white
        : Colors.white.withValues(alpha: 0.18);
    final fg = filled ? WifiPrintApp.brand : Colors.white;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          height: 46,
          padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 10),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: fg),
              if (!compact) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 多文件时的横向切换条。
class _DocumentSwitcher extends StatelessWidget {
  const _DocumentSwitcher({
    required this.state,
    required this.active,
    required this.onManage,
  });

  final AppState state;
  final PrintDocument? active;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 34,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final item in state.documents)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                avatar: Icon(
                  item.id == active?.id
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  size: 15,
                  color: item.id == active?.id
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                selected: item.id == active?.id,
                onSelected: (_) => state.selectDocument(item),
              ),
            ),
          ActionChip(
            avatar: Icon(
              Icons.add_rounded,
              size: 16,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            label: const Text('添加'),
            onPressed: onManage,
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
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
    final bool ready;
    if (system != null) {
      printerTitle = system.name;
      printerSubtitle = system.url;
      ready = true;
    } else if (fallback != null) {
      printerTitle = fallback.name;
      printerSubtitle = '${fallback.protocolLabel} · ${fallback.addressLabel}';
      ready = true;
    } else {
      printerTitle = '选择打印机';
      printerSubtitle = '扫描局域网打印机或使用系统打印';
      ready = false;
    }

    final settings = state.settings;
    final summary = [
      settings.paperLabel,
      settings.orientationLabel,
      settings.colorLabel,
      '${settings.copies} 份',
      settings.qualityLabel,
    ].join('  ·  ');

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF101828).withValues(alpha: 0.05),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          _TargetRow(
            icon: Icons.print_rounded,
            title: printerTitle,
            subtitle: printerSubtitle,
            accent: ready
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurfaceVariant,
            badge: ready ? '就绪' : null,
            onTap: onOpenPrinters,
            trailing: system == null
                ? null
                : IconButton(
                    tooltip: '清除直连打印机',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => state.setSystemPrinter(null),
                    icon: const Icon(Icons.link_off, size: 18),
                  ),
          ),
          Divider(
            height: 1,
            indent: 66,
            color: theme.colorScheme.outlineVariant,
          ),
          _TargetRow(
            icon: Icons.tune_rounded,
            title: '打印设置',
            subtitle: summary,
            accent: theme.colorScheme.secondary,
            onTap: onEditSettings,
          ),
        ],
      ),
    );
  }
}

class _TargetRow extends StatelessWidget {
  const _TargetRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    this.onTap,
    this.trailing,
    this.badge,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback? onTap;
  final Widget? trailing;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    accent.withValues(alpha: 0.95),
                    accent.withValues(alpha: 0.62),
                  ],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 19, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge!,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            ?trailing,
            Icon(
              Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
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
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            Icons.bolt_rounded,
            size: 17,
            color: theme.colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '将直连 $name（RAW 9100）',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
                fontWeight: FontWeight.w600,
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
        color: theme.colorScheme.surfaceContainerLowest,
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Container(
                height: 54,
                width: 54,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: IconButton(
                  tooltip: '预览',
                  onPressed: onPreview,
                  icon: const Icon(Icons.visibility_outlined, size: 21),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: onPrint == null
                        ? null
                        : const LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              WifiPrintApp.brand,
                              WifiPrintApp.brandAlt,
                            ],
                          ),
                    boxShadow: onPrint == null
                        ? null
                        : [
                            BoxShadow(
                              color: WifiPrintApp.brand.withValues(alpha: 0.32),
                              blurRadius: 18,
                              offset: const Offset(0, 6),
                            ),
                          ],
                  ),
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
                        : const Icon(Icons.print_rounded, size: 20),
                    label: Text(busy ? '正在发送…' : '打印'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 54),
                      backgroundColor: Colors.transparent,
                      disabledBackgroundColor:
                          theme.colorScheme.surfaceContainer,
                      shadowColor: Colors.transparent,
                      foregroundColor: Colors.white,
                      disabledForegroundColor: theme.colorScheme.onSurfaceVariant,
                      textStyle: theme.textTheme.labelLarge?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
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
