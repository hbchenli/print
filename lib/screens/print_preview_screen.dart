import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../app.dart';
import '../models/page_range.dart';
import '../models/print_document.dart';
import '../services/print_service.dart';
import '../state/app_state.dart';
import '../utils/pdf_page_count.dart';
import '../widgets/common.dart';
import '../widgets/print_settings_panel.dart';

/// PDF 预览：把生成的 PDF 逐页栅格化后展示。
class PrintPreviewScreen extends StatefulWidget {
  const PrintPreviewScreen({super.key, required this.document});

  final PrintDocument document;

  @override
  State<PrintPreviewScreen> createState() => _PrintPreviewScreenState();
}

class _PrintPreviewScreenState extends State<PrintPreviewScreen> {
  final PageController _pageController = PageController();
  final PrintService _printService = PrintService();

  Uint8List? _bytes;
  List<Uint8List> _pages = const [];
  int? _totalPages;
  String? _error;
  bool _loading = true;
  bool _printing = false;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _build());
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _build() async {
    final settings = context.read<AppState>().settings;
    final cachedCanRaster = context.read<AppState>().capabilities?.canRaster;
    setState(() {
      _loading = true;
      _error = null;
      _pages = const [];
      _page = 0;
    });

    try {
      final bytes = await _printService.buildPdf(widget.document, settings);
      final canRaster = cachedCanRaster ?? await _canRaster();
      final pages = <Uint8List>[];
      final total = PdfPageCount.fromBytes(bytes);
      if (canRaster) {
        // 只预览真正会打印的页，和「打印范围」保持一致。
        final range = settings.hasPageRange
            ? PageRange.parse(settings.pageRange, total: total)
            : null;
        await for (final raster in Printing.raster(
          bytes,
          pages: range?.pages?.map((page) => page - 1).toList(),
          dpi: 110,
        )) {
          pages.add(await raster.toPng());
        }
      }
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _pages = pages;
        _totalPages = total ?? pages.length;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  /// 桌面/测试环境可能没有原生实现，此时按「无法栅格化」处理而不是报错。
  Future<bool> _canRaster() async {
    final capabilities = context.read<AppState>().capabilities;
    if (capabilities != null) return capabilities.canRaster;
    try {
      return (await Printing.info()).canRaster;
    } catch (_) {
      return false;
    }
  }

  /// 预览页里直接改设置，不必返回首页。
  Future<void> _openSettings() async {
    await showPrintSettingsSheet(context, totalPages: _totalPages);
    if (!mounted) return;
    // 范围、纸张等可能已经变了，重新生成预览。
    await _build();
  }

  Future<void> _print() async {
    final state = context.read<AppState>();
    setState(() => _printing = true);
    try {
      // 没有 IPP/AirPrint 的打印机走厂商私有协议直连。
      if (state.canPrintRaw) {
        final printer = await state.sendRawPdf(_bytes!);
        if (!mounted) return;
        showAppSnackBar(context, '数据已发送到 ${printer.name}，请确认实际出纸');
        return;
      }

      final ok = await _printService.print(
        document: widget.document,
        settings: state.settings,
        printer: state.systemPrinter,
      );
      if (!mounted) return;
      if (ok) showAppSnackBar(context, '已发送到打印机');
    } catch (error) {
      if (mounted) showAppSnackBar(context, '打印失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _share() async {
    final state = context.read<AppState>();
    try {
      await _printService.share(
        document: widget.document,
        settings: state.settings,
      );
    } catch (error) {
      if (mounted) showAppSnackBar(context, '分享失败：$error', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final settings = state.settings;
    final theme = Theme.of(context);

    return AppBackdrop(
      accent: WifiPrintApp.brand,
      secondary: const Color(0xFFD9A15C),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
        title: Text(
          '预览',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: '打印设置',
            onPressed: _loading ? null : _openSettings,
            icon: const Icon(Icons.tune_rounded, size: 21),
          ),
          IconButton(
            tooltip: '分享 PDF',
            onPressed: _loading ? null : _share,
            icon: const Icon(Icons.ios_share, size: 21),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (_printing) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.document.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _loading ? null : _openSettings,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Tag(label: settings.paperLabel),
                        Tag(label: settings.orientationLabel),
                        Tag(label: settings.colorLabel),
                        Tag(label: '${settings.copies} 份'),
                        if (settings.hasPageRange)
                          Tag(label: settings.pageRangeLabel),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.tune_rounded,
                              size: 14,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '修改',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _buildBody(theme)),
          if (_pages.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: _page > 0
                        ? () => _pageController.previousPage(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                          )
                        : null,
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      '${_page + 1} / ${_pages.length}',
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: _page < _pages.length - 1
                        ? () => _pageController.nextPage(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                          )
                        : null,
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
            ),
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
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _loading ? null : _build,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('刷新'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 50),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _loading || _printing || _bytes == null
                            ? null
                            : _print,
                        icon: _printing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.print_rounded, size: 19),
                        label: Text(_printing ? '正在发送…' : '打印'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 50),
                        ),
                      ),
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

  Widget _buildBody(ThemeData theme) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 14),
            Text('正在生成预览…'),
          ],
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: EmptyState(
            icon: Icons.error_outline,
            title: '预览生成失败',
            message: _error,
            action: FilledButton.tonal(
              onPressed: _build,
              child: const Text('重试'),
            ),
          ),
        ),
      );
    }

    if (_pages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: EmptyState(
            icon: Icons.description_outlined,
            title: '当前环境无法渲染预览',
            message: 'PDF 已生成，可以直接打印或分享。',
            action: FilledButton.tonalIcon(
              onPressed: _share,
              icon: const Icon(Icons.ios_share, size: 18),
              label: const Text('分享 PDF'),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest.withValues(
          alpha: 0.55,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      clipBehavior: Clip.antiAlias,
      child: PageView.builder(
        controller: _pageController,
        itemCount: _pages.length,
        onPageChanged: (index) => setState(() => _page = index),
        itemBuilder: (context, index) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.memory(
                    _pages[index],
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
