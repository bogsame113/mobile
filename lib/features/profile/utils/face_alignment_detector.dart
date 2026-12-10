import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:veryfyd/features/profile/utils/face_alignment.dart';

/// Faces in an upright grayscale frame, as fractions of its size.
typedef FrameFaceFinder = Future<List<Rect>> Function(GrayThumbnail frame);

/// Asks the phone's own face finder (Vision on iOS, the framework's
/// `FaceDetector` on Android) through the `veryfyd/face_focus` channel.
///
/// The native side answers a list of `[left, top, width, height]` fractions
/// from the frame's top left, one per face, and an error when it could not
/// check.
Future<List<Rect>> platformFrameFaces(GrayThumbnail frame) async {
  final answer = await const MethodChannel(
    'veryfyd/face_focus',
  ).invokeListMethod<Object?>('detectFrame', {
    'pixels': frame.pixels,
    'width': frame.width,
    'height': frame.height,
  });
  return [
    for (final face in answer ?? const <Object?>[])
      if (face case [
        final num left,
        final num top,
        final num width,
        final num height,
      ])
        Rect.fromLTWH(
          left.toDouble(),
          top.toDouble(),
          width.toDouble(),
          height.toDouble(),
        ),
  ];
}

const Duration _minFrameInterval = Duration(milliseconds: 200);
const int _thumbnailWidth = 320;

/// Reads camera frames and reports where the user's face sits in the oval.
///
/// Runs at most one check at a time and one every 200 ms. After any error it
/// calls [onUnavailable] once and ignores later frames.
class FaceAlignmentDetector {
  FaceAlignmentDetector({
    required this.onState,
    required this.onUnavailable,
    this.findFaces = platformFrameFaces,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final void Function(FaceGuideState state) onState;
  final VoidCallback onUnavailable;
  final FrameFaceFinder findFaces;
  final DateTime Function() _now;
  final FaceGuideStabilizer _stabilizer = FaceGuideStabilizer();

  /// The camera area and oval on screen, set by the page on layout.
  Size area = Size.zero;
  Rect oval = Rect.zero;

  /// Clockwise turn that makes a frame upright.
  int rotation = 0;

  bool _busy = false;
  bool _stopped = false;
  DateTime? _lastRun;

  void onFrame(CameraImage image) {
    final plane = image.planes.first;
    addFrame(
      bytes: plane.bytes,
      width: image.width,
      height: image.height,
      bytesPerRow: plane.bytesPerRow,
      bgra: image.format.group == ImageFormatGroup.bgra8888,
    );
  }

  void addFrame({
    required Uint8List bytes,
    required int width,
    required int height,
    required int bytesPerRow,
    required bool bgra,
  }) {
    if (_busy || _stopped || area.isEmpty) return;
    final now = _now();
    final last = _lastRun;
    if (last != null && now.difference(last) < _minFrameInterval) return;
    _lastRun = now;
    _busy = true;
    unawaited(
      _check(
        bytes: bytes,
        width: width,
        height: height,
        bytesPerRow: bytesPerRow,
        bgra: bgra,
      ),
    );
  }

  Future<void> _check({
    required Uint8List bytes,
    required int width,
    required int height,
    required int bytesPerRow,
    required bool bgra,
  }) async {
    try {
      // Copied before the first await: the camera reuses the frame's buffer.
      final upright = rotateGray(
        grayThumbnail(
          bytes: bytes,
          width: width,
          height: height,
          bytesPerRow: bytesPerRow,
          bgra: bgra,
          // Upright width is the short side: Android frames arrive landscape.
          step: (math.min(width, height) ~/ _thumbnailWidth).clamp(1, 16),
        ),
        rotation,
      );
      final fractions = await findFaces(upright);
      if (_stopped) return;
      final size = Size(upright.width.toDouble(), upright.height.toDouble());
      final state = classifyFace(
        faces: [
          for (final f in fractions)
            Rect.fromLTWH(
              f.left * size.width,
              f.top * size.height,
              f.width * size.width,
              f.height * size.height,
            ),
        ],
        imageSize: size,
        area: area,
        oval: oval,
        brightness: meanBrightness(upright.pixels),
      );
      onState(_stabilizer.add(state));
    } catch (_) {
      if (_stopped) return;
      _stopped = true;
      onUnavailable();
    } finally {
      _busy = false;
    }
  }

  /// Ignores every later frame and result.
  void stop() => _stopped = true;
}
