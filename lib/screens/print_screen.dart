import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app.dart';
import '../models/print_document.dart';
import '../models/print_settings.dart';
import '../services/print_service.dart';
import '../state/app_state.dart';
import '../utils/pdf_page_count.dart';
import '../widgets/common.dart';
import '../widgets/print_settings_panel.dart';
import 'id_card_print_screen.dart';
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

  /// 当前文件的总页数；null 表示还没算出来或无法解析。
  String? _pageKey;
  int? _pageCount;
  bool _counting = false;

  /// 「打印范围」只对当前文件有意义，换文件时自动回到全部页面。
  String? _rangeDocId;

  AppState? _state;
  int _seenShared = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshPageCount());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.read<AppState>();
    if (identical(state, _state)) return;
    _state?.removeListener(_onStateChanged);
    _state = state..addListener(_onStateChanged);
    _seenShared = state.sharedTick;
  }

  @override
  void dispose() {
    _state?.removeListener(_onStateChanged);
    super.dispose();
  }

  /// 从微信 / QQ 分享进来时，明确告诉用户已经加好了。
  void _onStateChanged() {
    final tick = _state?.sharedTick ?? 0;
    if (tick == _seenShared) return;
    _seenShared = tick;
    if (!mounted) return;
    final state = _state;
    final failed = state?.sharedFailed ?? 0;
    final name = state?.sharedName;
    final count = state?.sharedCount ?? 0;
    if (count == 0) {
      // 一个都没读进来：说清楚下一步怎么做，别让用户以为分享没反应。
      showAppSnackBar(
        context,
        failed == 1
            ? '微信没让读取这个文件。可以长按文件 → 用其他应用打开 → 三色打印'
            : '$failed 个文件都没读到。可以在微信里长按文件 → 用其他应用打开',
        error: true,
      );
      return;
    }
    showAppSnackBar(
      context,
      [
        count == 1 && name != null ? '已加入「$name」' : '已加入 $count 个文件',
        if (failed > 0) '另有 $failed 个没能读取，可在微信里改用「用其他应用打开」',
      ].join('；'),
    );
  }

  /// 按「文件 + 纸张 + 方向」缓存页数，改设置后需要重算。
  String _keyFor(PrintDocument document, PrintSettings settings) =>
      '${document.id}|${document.path}|${settings.paperSize.name}'
      '|${settings.orientation.name}|${settings.marginTopMm}'
      '|${settings.marginBottomMm}|${settings.scaleMode.name}'
      '|${settings.colorMode.name}';

  Future<void> _refreshPageCount() async {
    if (_counting) return;
    final state = context.read<AppState>();
    final document = state.activeDocument;
    if (document == null) {
      if (_pageCount != null || _pageKey != null) {
        setState(() {
          _pageKey = null;
          _pageCount = null;
        });
      }
      return;
    }

    // 换文件时清掉上一个文件留下的页码范围。
    if (_rangeDocId != document.id) {
      _rangeDocId = document.id;
      if (state.settings.hasPageRange) {
        await state.updateSettings(state.settings.copyWith(pageRange: ''));
        return;
      }
    }

    final settings = state.settings;
    final key = _keyFor(document, settings);
    if (key == _pageKey) return;

    // PDF 直接读文件头，图片固定一页：都不用生成，切换时立刻显示。
    if (document.kind == DocumentKind.pdf) {
      int? count;
      try {
        final bytes = File(document.path).readAsBytesSync();
        count = PdfPageCount.fromBytes(bytes);
      } catch (_) {
        count = null;
      }
      if (!mounted) return;
      setState(() {
        _pageKey = key;
        _pageCount = count;
      });
      return;
    }
    if (document.kind == DocumentKind.image) {
      setState(() {
        _pageKey = key;
        _pageCount = 1;
      });
      return;
    }

    // Word / Excel / 文本需要先生成 PDF 才知道页数。
    _counting = true;
    int? count;
    try {
      final bytes = await PrintService().buildPdf(document, settings);
      count = PdfPageCount.fromBytes(bytes);
    } catch (_) {
      count = null;
    }
    _counting = false;
    if (!mounted) return;
    setState(() {
      _pageKey = key;
      _pageCount = count;
    });
  }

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
    showPrintSettingsSheet(context, totalPages: _pageCount);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final document = state.activeDocument;

    // 文件和打印设置变化时重算页数（内部有缓存，不会重复生成 PDF）。
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshPageCount());

    return AppBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('三色打印'),
          actions: [
            _NetworkPill(
              connected: state.wifi.connected,
              label: state.wifi.connected ? '已连 Wi-Fi' : '未连 Wi-Fi',
              onTap: state.refreshNetwork,
            ),
            const SizedBox(width: 16),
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
                        pageCount: document == null ? null : _pageCount,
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
                      Card(
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          leading: Icon(
                            Icons.badge_outlined,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          title: const Text('身份证打印'),
                          subtitle: const Text('拍摄正反面，合印一张 A4'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _busy
                              ? null
                              : () => Navigator.of(context).push<void>(
                                  MaterialPageRoute(
                                    builder: (_) => const IdCardPrintScreen(),
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _StatusSection(
                        state: state,
                        onOpenPrinters: widget.onOpenPrinters,
                        onEditSettings: _openSettingsSheet,
                      ),
                      if (state.canDirectPrint &&
                          state.systemPrinter != null) ...[
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : state.settings.isManualDuplex
                                  ? _preview
                                  : () => _print(direct: true),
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
        onPrint: document == null || _busy
            ? null
            : state.settings.isManualDuplex
                ? _preview
                : () => _print(direct: false),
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
    required this.pageCount,
    required this.onPickFiles,
    required this.onPickImages,
  });

  final AppState state;
  final PrintDocument? document;
  final int? pageCount;
  final VoidCallback onPickFiles;
  final void Function({bool fromCamera}) onPickImages;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
                  // 深墨绿，像纸上的墨迹；比浅绿更有分量，白字也更清楚。
                  colors: [Color(0xFF09352A), Color(0xFF12503D)],
                ),
              ),
            ),
          ),
          Positioned(
            right: -46,
            top: -58,
            child: _Blob(size: 168, opacity: 0.14, tint: Color(0xFFD9A15C)),
          ),
          Positioned(
            left: -34,
            bottom: -70,
            child: _Blob(size: 150, opacity: 0.1, tint: Color(0xFF8FD3B4)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (current == null) ...[
                  const SizedBox(height: 2),
                  const Text(
                    '选择要打印的文件',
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
                    '支持 PDF、Word、Excel、图片和文字',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.82),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ] else ...[
                  // 当前文件是这一页最重要的信息：单独做成一块白色面板。
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1EDE2),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Icon(
                            _iconFor(current),
                            color: WifiPrintApp.brand,
                            size: 23,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                current.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF1B1C17),
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                  height: 1.3,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (pageCount != null)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: WifiPrintApp.brand.withValues(
                                          alpha: 0.10,
                                        ),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        '共 $pageCount 页',
                                        style: const TextStyle(
                                          color: WifiPrintApp.brand,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  Text(
                                    current.kindLabel,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: const Color(0xFF6B6A60),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '移除',
                          onPressed: () => state.removeDocument(current),
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: Color(0xFF8A887C),
                          ),
                        ),
                      ],
                    ),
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      Icons.ios_share,
                      size: 14,
                      color: Colors.white.withValues(alpha: 0.7),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '微信 / QQ 里点「分享」→「三色打印」也可加入',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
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
  const _Blob({
    required this.size,
    required this.opacity,
    this.tint = Colors.white,
  });

  final double size;
  final double opacity;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            tint.withValues(alpha: opacity),
            tint.withValues(alpha: 0),
          ],
          stops: const [0.25, 1],
        ),
      ),
    );
  }
}

/// 标题栏右侧的网络状态胶囊：一眼看到连没连上，点一下重新读。
class _NetworkPill extends StatelessWidget {
  const _NetworkPill({
    required this.connected,
    required this.label,
    required this.onTap,
  });

  final bool connected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = connected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSecondaryContainer;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
          decoration: BoxDecoration(
            color: connected
                ? theme.colorScheme.primary.withValues(alpha: 0.12)
                : theme.colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: connected
                  ? theme.colorScheme.primary.withValues(alpha: 0.20)
                  : theme.colorScheme.secondary.withValues(alpha: 0.28),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(connected ? Icons.wifi : Icons.wifi_off, size: 14, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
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
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(vertical: 2),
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
    // 没有系统打印机和默认打印机时，实际打印会走 RAW 直连，
    // 这里必须显示那台机器，否则界面会误报「未选择」。
    final raw = state.rawPrinter;

    final String printerTitle;
    final String printerSubtitle;
    final bool ready;
    if (system != null) {
      printerTitle = system.name;
      printerSubtitle = '已连接';
      ready = true;
    } else if (fallback != null) {
      printerTitle = fallback.name;
      printerSubtitle = '已连接';
      ready = true;
    } else if (raw != null) {
      printerTitle = raw.name;
      printerSubtitle = '已连接';
      ready = true;
    } else {
      printerTitle = '选择打印机';
      printerSubtitle = '还没选打印机';
      ready = false;
    }

    final settings = state.settings;
    final summary = <String>[
      settings.paperLabel,
      settings.colorLabel,
      '${settings.copies} 份',
      if (settings.hasPageRange) settings.pageRangeLabel,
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
                    color: onPrint == null
                        ? null
                        : WifiPrintApp.brand,
                    boxShadow: onPrint == null
                        ? null
                        : [
                            BoxShadow(
                              color: WifiPrintApp.brand.withValues(alpha: 0.24),
                              blurRadius: 16,
                              offset: const Offset(0, 5),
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
