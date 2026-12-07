import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../models/print_document.dart';
import '../services/print_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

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
      if (canRaster) {
        await for (final raster in Printing.raster(bytes, dpi: 110)) {
          pages.add(await raster.toPng());
        }
      }
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _pages = pages;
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

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.document.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: '重新生成',
            onPressed: _loading ? null : _build,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: '分享 PDF',
            onPressed: _loading ? null : _share,
            icon: const Icon(Icons.ios_share),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_printing) const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _MetaChip(label: settings.paperLabel, icon: Icons.crop_free),
                _MetaChip(
                  label: settings.orientationLabel,
                  icon: Icons.screen_rotation_alt,
                ),
                _MetaChip(label: settings.scaleLabel, icon: Icons.zoom_out_map),
                _MetaChip(
                  label: settings.colorLabel,
                  icon: Icons.palette_outlined,
                ),
              ],
            ),
          ),
          Expanded(child: _buildBody(theme)),
          if (_pages.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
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
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text('${_page + 1} / ${_pages.length}'),
                  IconButton(
                    onPressed: _page < _pages.length - 1
                        ? () => _pageController.nextPage(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                          )
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _build,
                      icon: const Icon(Icons.tune),
                      label: const Text('刷新预览'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _loading || _printing || _bytes == null
                          ? null
                          : _print,
                      icon: const Icon(Icons.print),
                      label: const Text('打印'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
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
            SizedBox(height: 12),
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
              icon: const Icon(Icons.ios_share),
              label: const Text('分享 PDF'),
            ),
          ),
        ),
      );
    }

    return Container(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      child: PageView.builder(
        controller: _pageController,
        itemCount: _pages.length,
        onPageChanged: (index) => setState(() => _page = index),
        itemBuilder: (context, index) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: Card(
                elevation: 3,
                clipBehavior: Clip.antiAlias,
                child: Image.memory(
                  _pages[index],
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(label, style: theme.textTheme.labelMedium),
        ],
      ),
    );
  }
}
