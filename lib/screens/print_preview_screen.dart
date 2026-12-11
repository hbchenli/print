import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../app.dart';
import '../models/page_range.dart';
import '../models/print_document.dart';
import '../models/print_settings.dart';
import '../services/print_service.dart';
import '../state/app_state.dart';
import '../utils/pdf_page_count.dart';
import '../widgets/common.dart';
import '../widgets/print_settings_panel.dart';
import '../widgets/zoomable_preview_page.dart';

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
  bool _previewLocked = false;

  /// 手动双面进度：0=还没开始，1=已打第一面、等待打第二面。
  int _manualDuplexStep = 0;

  /// 本次打印的设置：从全局拷贝一份，弹窗里改这里，不改全局默认设置。
  late PrintSettings _settings;

  @override
  void initState() {
    super.initState();
    _settings = context.read<AppState>().settings;
    WidgetsBinding.instance.addPostFrameCallback((_) => _build());
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _build() async {
    final settings = _settings;
    final cachedCanRaster = context.read<AppState>().capabilities?.canRaster;
    setState(() {
      _loading = true;
      _error = null;
      _pages = const [];
      _page = 0;
      _previewLocked = false;
      _manualDuplexStep = 0;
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

  /// 预览页里改设置只影响本次打印，不改全局默认设置。
  Future<void> _openSettings() async {
    await showPrintSettingsSheet(
      context,
      totalPages: _totalPages,
      initialSettings: _settings,
      onApply: (value) => _settings = value,
    );
    if (!mounted) return;
    // 范围、纸张等可能已经变了，重新生成预览。
    await _build();
  }

  /// 本次要打印的 1 基页码。
  ///
  /// 手动双面：第一面打奇数页，第二面打偶数页；单面和自动双面由打印栈处理。
  List<int>? _pagesForThisPrint(PrintSettings settings) {
    if (!settings.isManualDuplex) return null;
    final total = _totalPages ?? PdfPageCount.fromBytes(_bytes ?? Uint8List(0));
    if (total == null || total < 1) return null;
    final wanted = settings.manualDuplexPages(total, _manualDuplexStep);
    return wanted.isEmpty ? null : wanted;
  }

  /// 手动双面时纸盒里的页码说明，写进翻纸提示里，避免用户打错面。
  String _duplexHint(PrintSettings settings) {
    final flip = settings.isLandscape ? '上下翻面（像台历一样）' : '左右翻面（像书本一样）';
    return '把打好的纸按「$flip」翻过来，放回纸盒后再打印第二面。';
  }

  Future<void> _print() async {
    final state = context.read<AppState>();
    final settings = _settings;
    final pages = _pagesForThisPrint(settings);
    setState(() => _printing = true);
    try {
      // 没有 IPP/AirPrint 的打印机走厂商私有协议直连。
      if (state.canPrintRaw) {
        final printer = await state.sendRawPdf(
          _bytes!,
          pages: pages,
          usePageRange: pages == null,
          settings: settings,
        );
        if (!mounted) return;
        if (settings.isManualDuplex && _manualDuplexStep == 0) {
          setState(() => _manualDuplexStep = 1);
          showAppSnackBar(context, '第一面已发送到 ${printer.name}，请按提示翻纸');
        } else {
          if (settings.isManualDuplex) setState(() => _manualDuplexStep = 0);
          showAppSnackBar(context, '数据已发送到 ${printer.name}，请确认实际出纸');
        }
        return;
      }

      final ok = await _printService.print(
        document: widget.document,
        settings: settings,
        printer: state.systemPrinter,
        onlyPages: pages,
      );
      if (!mounted) return;
      if (ok) {
        if (settings.isManualDuplex && _manualDuplexStep == 0) {
          setState(() => _manualDuplexStep = 1);
          showAppSnackBar(context, '第一面已打印，请按提示翻纸');
        } else {
          if (settings.isManualDuplex) setState(() => _manualDuplexStep = 0);
          showAppSnackBar(context, '已发送到打印机');
        }
      }
    } catch (error) {
      if (mounted) showAppSnackBar(context, '打印失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _share() async {
    try {
      await _printService.share(
        document: widget.document,
        settings: _settings,
      );
    } catch (error) {
      if (mounted) showAppSnackBar(context, '分享失败：$error', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = _settings;

    return AppBackdrop(
      accent: WifiPrintApp.brand,
      secondary: const Color(0xFFD9A15C),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text('预览', maxLines: 1, overflow: TextOverflow.ellipsis),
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
                          if (settings.duplex != DuplexMode.simplex)
                            Tag(label: settings.duplexLabel),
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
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
            if (settings.isManualDuplex && _manualDuplexStep == 1)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.flip_camera_android_rounded,
                      size: 20,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _duplexHint(settings),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                          height: 1.5,
                        ),
                      ),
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
                              : Icon(
                                  settings.isManualDuplex &&
                                          _manualDuplexStep == 1
                                      ? Icons.flip_to_back_rounded
                                      : Icons.print_rounded,
                                  size: 19,
                                ),
                          label: Text(
                            _printing
                                ? '正在发送…'
                                : settings.isManualDuplex &&
                                        _manualDuplexStep == 1
                                    ? '打印第二面'
                                    : '打印',
                          ),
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

    // 纸张区域只用中性灰底衬托白纸，不加阴影也不用半透明白：
    // 这两者在浅色底上会把「纸」的边缘压暗，看起来像内容本身有阴影。
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      clipBehavior: Clip.antiAlias,
      child: PageView.builder(
        controller: _pageController,
        physics: _previewLocked ? const NeverScrollableScrollPhysics() : null,
        itemCount: _pages.length,
        onPageChanged: (index) => setState(() {
          _page = index;
          _previewLocked = false;
        }),
        itemBuilder: (context, index) {
          return ZoomablePreviewPage(
            key: ValueKey('$_page:$index'),
            bytes: _pages[index],
            onViewportLocked: (locked) {
              if (index == _page && mounted) {
                setState(() => _previewLocked = locked);
              }
            },
          );
        },
      ),
    );
  }
}
