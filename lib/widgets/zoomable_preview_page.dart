import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

/// 缩放只影响预览，不改变 PDF 或打印设置。
class ZoomablePreviewPage extends StatefulWidget {
  const ZoomablePreviewPage({
    super.key,
    required this.bytes,
    required this.onViewportLocked,
  });

  final Uint8List bytes;
  final ValueChanged<bool> onViewportLocked;

  @override
  State<ZoomablePreviewPage> createState() => _ZoomablePreviewPageState();
}

class _ZoomablePreviewPageState extends State<ZoomablePreviewPage> {
  final _transform = TransformationController();
  final _pointers = <int>{};
  bool _zoomed = false;
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_updateViewport);
  }

  void _updateViewport() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.001;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
    final locked = zoomed || _pointers.length > 1;
    if (locked != _locked) {
      _locked = locked;
      widget.onViewportLocked(locked);
    }
  }

  void _release(int pointer) {
    _pointers.remove(pointer);
    _updateViewport();
  }

  void _reset() {
    // Also stop any inertial pan still running inside InteractiveViewer.
    setState(() => _viewerGeneration++);
    _transform.value = Matrix4.identity();
  }

  int _viewerGeneration = 0;

  @override
  void dispose() {
    _transform.removeListener(_updateViewport);
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            onPointerDown: (event) {
              _pointers.add(event.pointer);
              _updateViewport();
            },
            onPointerUp: (event) => _release(event.pointer),
            onPointerCancel: (event) => _release(event.pointer),
            child: InteractiveViewer(
              key: ValueKey(_viewerGeneration),
              transformationController: _transform,
              minScale: 1,
              maxScale: 5,
              panEnabled: _zoomed,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 42),
                child: Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: ColoredBox(
                      color: Colors.white,
                      child: Image.memory(
                        widget.bytes,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 14,
          bottom: 12,
          child: IgnorePointer(
            child: Text(
              _zoomed ? '拖动查看细节' : '双指放大或缩小',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
        if (_zoomed)
          Positioned(
            right: 8,
            bottom: 2,
            child: TextButton.icon(
              onPressed: _reset,
              icon: const Icon(Icons.fit_screen_rounded, size: 18),
              label: const Text('还原'),
            ),
          ),
      ],
    );
  }
}
