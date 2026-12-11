import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/print_document.dart';
import '../models/print_settings.dart';
import '../services/document_service.dart';
import '../services/id_card_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'id_card_camera_screen.dart';
import 'print_preview_screen.dart';

class IdCardPrintScreen extends StatefulWidget {
  const IdCardPrintScreen({super.key});

  @override
  State<IdCardPrintScreen> createState() => _IdCardPrintScreenState();
}

class _IdCardPrintScreenState extends State<IdCardPrintScreen> {
  Uint8List? _front;
  Uint8List? _back;
  bool _busy = false;
  PrintDocument? _savedDocument;

  Future<void> _capture(IdCardSide side) async {
    final bytes = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(builder: (_) => IdCardCameraScreen(side: side)),
    );
    if (!mounted || bytes == null) return;
    setState(() {
      if (side == IdCardSide.front) {
        _front = bytes;
      } else {
        _back = bytes;
      }
      _savedDocument = null;
    });
  }

  Future<void> _preview() async {
    if (_busy || _front == null || _back == null) return;
    final state = context.read<AppState>();
    setState(() => _busy = true);
    try {
      var document = _savedDocument;
      if (document == null) {
        final bytes = await IdCardService.buildPdf(_front!, _back!);
        document = await DocumentService().savePdf('身份证正反面.pdf', bytes);
        _savedDocument = document;
        await state.addDocuments([document]);
      } else {
        state.selectDocument(document);
      }
      // 清掉上一个文件的范围和纸张，保证首次预览为单页 A4 原始尺寸。
      await state.updateSettings(
        state.settings.copyWith(
          paperSize: PaperSize.a4,
          orientation: PageOrientation.portrait,
          scaleMode: ScaleMode.actual,
          duplex: DuplexMode.simplex,
          pageRange: '',
        ),
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => PrintPreviewScreen(document: document!),
        ),
      );
    } catch (_) {
      if (mounted) {
        showAppSnackBar(context, '身份证预览生成失败，请重试', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ready = _front != null && _back != null;
    return AppBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('身份证打印')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          children: [
            Text(
              '正反面，印在同一张纸上',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '分别拍摄两面，按身份证实际尺寸排在一张 A4 纸上。',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 24),
            _SideCard(
              side: IdCardSide.front,
              bytes: _front,
              enabled: !_busy,
              onTap: () => _capture(IdCardSide.front),
            ),
            const SizedBox(height: 22),
            _SideCard(
              side: IdCardSide.back,
              bytes: _back,
              enabled: !_busy,
              onTap: () => _capture(IdCardSide.back),
            ),
            const SizedBox(height: 24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.lightbulb_outline_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    ready ? '检查文字是否清晰、边缘是否完整，点击照片可以重拍。' : '拍摄时将身份证对齐外框，尽量避开反光。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.6,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
            child: FilledButton.icon(
              onPressed: ready && !_busy ? _preview : null,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.print_outlined, size: 20),
              label: Text(_busy ? '正在准备…' : '预览并打印'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 54)),
            ),
          ),
        ),
      ),
    );
  }
}

class _SideCard extends StatelessWidget {
  const _SideCard({
    required this.side,
    required this.bytes,
    required this.enabled,
    required this.onTap,
  });

  final IdCardSide side;
  final Uint8List? bytes;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              side.label,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              side.description,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            if (bytes != null)
              Icon(
                Icons.check_circle,
                color: theme.colorScheme.primary,
                size: 19,
              ),
          ],
        ),
        const SizedBox(height: 10),
        Material(
          color: theme.colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: theme.colorScheme.primary.withValues(alpha: 0.3),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onTap : null,
            child: AspectRatio(
              aspectRatio: IdCardService.aspectRatio,
              child: bytes != null
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.memory(bytes!, fit: BoxFit.fill),
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Text(
                              '点击重拍',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          side == IdCardSide.front
                              ? Icons.badge_outlined
                              : Icons.account_balance_outlined,
                          size: 52,
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.55,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.add_a_photo_outlined,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '拍摄${side.label}',
                              style: TextStyle(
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
        ),
      ],
    );
  }
}
