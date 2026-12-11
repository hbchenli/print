import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/id_card_service.dart';

Uint8List _cropCapture((Uint8List, double) request) =>
    IdCardService.cropCapture(request.$1, request.$2);

class IdCardCameraScreen extends StatefulWidget {
  const IdCardCameraScreen({super.key, required this.side});

  final IdCardSide side;

  @override
  State<IdCardCameraScreen> createState() => _IdCardCameraScreenState();
}

class _IdCardCameraScreenState extends State<IdCardCameraScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  Future<void> _cameraTask = Future<void>.value();
  int _generation = 0;
  bool _loading = true;
  bool _capturing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleCamera(start: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      // 首次授权弹窗也会触发 inactive，此时让初始化正常完成。
      if (_controller?.value.isInitialized == true) {
        _scheduleCamera(start: false);
      }
    } else if (state == AppLifecycleState.paused) {
      _scheduleCamera(start: false);
    } else if (state == AppLifecycleState.resumed && _loading) {
      _scheduleCamera(start: true);
    }
  }

  /// 串行初始化和释放，避免快速切换前后台时两个相机会话相互覆盖。
  void _scheduleCamera({required bool start}) {
    final generation = ++_generation;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    _cameraTask = _cameraTask.then((_) async {
      final previous = _controller;
      _controller = null;
      try {
        await previous?.dispose();
        if (!start || !mounted || generation != _generation) return;
        final cameras = await availableCameras();
        if (!mounted || generation != _generation) return;
        final rear = cameras.where(
          (camera) => camera.lensDirection == CameraLensDirection.back,
        );
        if (rear.isEmpty) {
          throw CameraException('NoCamera', '没有可用的后置摄像头');
        }
        final controller = CameraController(
          rear.first,
          ResolutionPreset.veryHigh,
          enableAudio: false,
        );
        _controller = controller;
        await controller.initialize();
        if (!mounted || generation != _generation) return;
        await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
        await controller.setFlashMode(FlashMode.off);
        if (!mounted || generation != _generation) return;
        setState(() => _loading = false);
      } catch (error) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _loading = false;
          _error = switch (error) {
            CameraException(code: 'CameraAccessDenied') ||
            CameraException(
              code: 'CameraAccessDeniedWithoutPrompt',
            ) => '需要相机权限才能拍摄，请在系统设置中允许三色打印使用相机。',
            CameraException(code: 'CameraAccessRestricted') =>
              '相机使用受到系统限制，请检查系统的相机访问设置。',
            CameraException(code: 'NoCamera') => '没有可用的后置摄像头',
            _ => '相机暂时无法打开，请关闭其他使用相机的应用后重试。',
          };
        });
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ++_generation;
    unawaited(_cameraTask.then((_) => _controller?.dispose()));
    super.dispose();
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || _loading || _capturing) return;
    final generation = _generation;
    final previewAspect = 1 / controller.value.aspectRatio;
    setState(() => _capturing = true);
    XFile? photo;
    try {
      photo = await controller.takePicture();
      final bytes = await photo.readAsBytes();
      final cropped = await compute(_cropCapture, (bytes, previewAspect));
      if (!mounted || generation != _generation) return;
      Navigator.of(context).pop(cropped);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('拍摄失败，请保持手机稳定后重试')));
    } finally {
      // 原图仅用于本次裁切，不加入相册和文件列表。
      if (photo != null) {
        try {
          await File(photo.path).delete();
        } catch (_) {
          // 相机插件可能已清理临时文件。
        }
      }
      if (mounted) setState(() => _capturing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(
          '拍摄${widget.side.label}',
          style: const TextStyle(color: Colors.white),
        ),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.no_photography_outlined,
                              color: Colors.white70,
                              size: 48,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white),
                            ),
                            const SizedBox(height: 20),
                            OutlinedButton(
                              onPressed: () => _scheduleCamera(start: true),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('重新打开相机'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _loading || controller == null
                  ? const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    )
                  : Center(
                      child: CameraPreview(
                        controller,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final size = constraints.biggest;
                            final guide = IdCardService.guideRect(
                              size.width / size.height,
                            );
                            final frame = Rect.fromLTWH(
                              guide.left * size.width,
                              guide.top * size.height,
                              guide.width * size.width,
                              guide.height * size.height,
                            );
                            return Stack(
                              fit: StackFit.expand,
                              children: [
                                CustomPaint(painter: _CardGuidePainter(frame)),
                                Positioned(
                                  left: 12,
                                  right: 12,
                                  top: frame.bottom + 18,
                                  child: Text(
                                    '请将${widget.side.label}对齐外框',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 16, 24, 12),
              child: Text(
                '竖直握住手机，将身份证横向放入框内\n保持平整、文字清晰，避开反光',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, height: 1.6),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: IconButton.filled(
                tooltip: '拍摄${widget.side.label}',
                onPressed: _loading || _capturing || _error != null
                    ? null
                    : _capture,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF0E5741),
                  disabledBackgroundColor: Colors.white24,
                  fixedSize: const Size(76, 76),
                ),
                icon: _capturing
                    ? const SizedBox(
                        width: 28,
                        height: 28,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      )
                    : const Icon(Icons.camera_alt_rounded, size: 32),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CardGuidePainter extends CustomPainter {
  const _CardGuidePainter(this.frame);

  final Rect frame;

  @override
  void paint(Canvas canvas, Size size) {
    final rounded = RRect.fromRectAndRadius(frame, const Radius.circular(10));
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(rounded);
    canvas.drawPath(
      shade,
      Paint()..color = Colors.black.withValues(alpha: 0.6),
    );
    canvas.drawRRect(
      rounded,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    final cornerPaint = Paint()
      ..color = const Color(0xFF8FE0B4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (final corner in [
      (frame.topLeft, 1.0, 1.0),
      (frame.topRight, -1.0, 1.0),
      (frame.bottomLeft, 1.0, -1.0),
      (frame.bottomRight, -1.0, -1.0),
    ]) {
      final (point, dx, dy) = corner;
      canvas.drawPath(
        Path()
          ..moveTo(point.dx, point.dy + dy * 22)
          ..lineTo(point.dx, point.dy + dy * 10)
          ..quadraticBezierTo(point.dx, point.dy, point.dx + dx * 10, point.dy)
          ..lineTo(point.dx + dx * 22, point.dy),
        cornerPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_CardGuidePainter oldDelegate) =>
      oldDelegate.frame != frame;
}
