import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Seam over the platform camera so widget tests can inject fakes.
abstract class CameraGateway {
  /// Starts the camera. Returns false when permission is denied or there is
  /// no camera. Must not throw.
  Future<bool> init();

  /// Live preview, sized to fill its parent.
  Widget preview();

  /// Takes a still and returns its JPEG bytes.
  Future<Uint8List> capture();

  /// Releases the camera. Safe to call more than once; [init] may be called
  /// again afterwards.
  void dispose();
}

/// [CameraGateway] over the `camera` package: back camera, medium resolution,
/// no audio, JPEG stills.
class CameraPackageGateway implements CameraGateway {
  CameraController? _controller;

  /// Bumped by [init] and [dispose] so an init that was overtaken by a
  /// dispose releases its controller instead of leaking it.
  int _generation = 0;

  @override
  Future<bool> init() async {
    final generation = ++_generation;
    CameraController? controller;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) return false;
      final camera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      if (generation != _generation) {
        await controller.dispose();
        return false;
      }
      _controller = controller;
      return true;
    } catch (_) {
      // CameraException (denied, restricted, in use) or anything else.
      try {
        await controller?.dispose();
      } catch (_) {}
      return false;
    }
  }

  @override
  Widget preview() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.expand();
    }
    final size = controller.value.previewSize;
    if (size == null) return CameraPreview(controller);
    // previewSize is reported in landscape; the app is portrait-only.
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: size.height,
          height: size.width,
          child: CameraPreview(controller),
        ),
      ),
    );
  }

  @override
  Future<Uint8List> capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      throw StateError('Camera is not ready');
    }
    final file = await controller.takePicture();
    return file.readAsBytes();
  }

  @override
  void dispose() {
    _generation++;
    final controller = _controller;
    _controller = null;
    controller?.dispose();
  }
}

final cameraGatewayProvider = Provider<CameraGateway>((ref) {
  final gateway = CameraPackageGateway();
  ref.onDispose(gateway.dispose);
  return gateway;
});
