import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// What the video selfie guide tells the user about their face position.
enum FaceGuideState { tooDark, noFace, offCenter, tooFar, tooClose, aligned }

// Thresholds are first guesses; tune them on real devices.
const double _minBrightness = 60;
const double _centerTolerance = 0.6;
const double _minFaceToOvalWidth = 0.55;
const double _maxFaceToOvalWidth = 0.95;

/// The oval face guide for a camera area of [area].
Rect faceOvalRect(Size area) {
  final width = math.min(area.width * 0.72, area.height * 0.62 / 1.3);
  return Rect.fromCenter(
    center: Offset(area.width / 2, area.height * 0.45),
    width: width,
    height: width * 1.3,
  );
}

/// The instruction shown for [state]; `null` means detection is off.
String faceGuideMessage(FaceGuideState? state) => switch (state) {
  null => 'Center your head in the oval and keep your face well lit.',
  FaceGuideState.tooDark => 'Keep your face well lit.',
  FaceGuideState.noFace ||
  FaceGuideState.offCenter => 'Center your face in the oval.',
  FaceGuideState.tooFar => 'Move closer to the camera.',
  FaceGuideState.tooClose => 'Move back a little.',
  FaceGuideState.aligned => 'Perfect, now smile!',
};

/// The oval outline colour: yellow when detection is off, green when aligned.
Color faceGuideColor(FaceGuideState? state) => switch (state) {
  null => const Color(0xFFFFC629),
  FaceGuideState.aligned => const Color(0xFF00C853),
  _ => const Color(0xB3FFFFFF),
};

/// Classifies detected [faces] against the on-screen [oval].
///
/// [faces] are in the upright camera image of size [imageSize], and the
/// preview fills [area] with `BoxFit.cover`. The oval is centred across, so
/// the front camera's mirrored preview needs no flip here.
FaceGuideState classifyFace({
  required List<Rect> faces,
  required Size imageSize,
  required Size area,
  required Rect oval,
  required double brightness,
}) {
  if (brightness < _minBrightness) return FaceGuideState.tooDark;
  if (faces.length != 1) return FaceGuideState.noFace;

  final face = _toScreen(faces.single, imageSize, area);
  final dx = (face.center.dx - oval.center.dx) / (oval.width / 2);
  final dy = (face.center.dy - oval.center.dy) / (oval.height / 2);
  if (dx * dx + dy * dy > _centerTolerance * _centerTolerance) {
    return FaceGuideState.offCenter;
  }
  final widthRatio = face.width / oval.width;
  if (widthRatio < _minFaceToOvalWidth) return FaceGuideState.tooFar;
  if (widthRatio > _maxFaceToOvalWidth) return FaceGuideState.tooClose;
  return FaceGuideState.aligned;
}

Rect _toScreen(Rect face, Size image, Size area) {
  final scale = math.max(area.width / image.width, area.height / image.height);
  final dx = (area.width - image.width * scale) / 2;
  final dy = (area.height - image.height * scale) / 2;
  return Rect.fromLTWH(
    dx + face.left * scale,
    dy + face.top * scale,
    face.width * scale,
    face.height * scale,
  );
}

/// A small grayscale copy of a camera frame, for face detection.
typedef GrayThumbnail = ({Uint8List pixels, int width, int height});

/// Samples every [step]th pixel of a camera frame into a grayscale image.
///
/// [bgra] frames (iOS) are 4 bytes per pixel; otherwise [bytes] is the
/// 1-byte luma plane (plane 0) of a YUV_420_888 frame (Android).
GrayThumbnail grayThumbnail({
  required Uint8List bytes,
  required int width,
  required int height,
  required int bytesPerRow,
  required bool bgra,
  required int step,
}) {
  final outWidth = width ~/ step;
  final outHeight = height ~/ step;
  final pixels = Uint8List(outWidth * outHeight);
  var o = 0;
  for (var y = 0; y < outHeight; y++) {
    final row = y * step * bytesPerRow;
    for (var x = 0; x < outWidth; x++) {
      if (bgra) {
        final i = row + x * step * 4;
        pixels[o++] =
            (0.114 * bytes[i] + 0.587 * bytes[i + 1] + 0.299 * bytes[i + 2])
                .round();
      } else {
        pixels[o++] = bytes[row + x * step];
      }
    }
  }
  return (pixels: pixels, width: outWidth, height: outHeight);
}

/// [image] turned [degrees] clockwise (0, 90, 180 or 270).
GrayThumbnail rotateGray(GrayThumbnail image, int degrees) {
  final w = image.width;
  final h = image.height;
  final source = image.pixels;
  if (degrees == 180) {
    return (
      pixels: Uint8List.fromList(source.reversed.toList()),
      width: w,
      height: h,
    );
  }
  if (degrees != 90 && degrees != 270) return image;
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      // Turned image is h wide and w tall.
      final index = degrees == 90 ? x * h + (h - 1 - y) : (w - 1 - x) * h + y;
      out[index] = source[y * w + x];
    }
  }
  return (pixels: out, width: h, height: w);
}

/// Average luma (0-255) of [pixels].
double meanBrightness(Uint8List pixels) {
  if (pixels.isEmpty) return 0;
  var total = 0;
  for (final value in pixels) {
    total += value;
  }
  return total / pixels.length;
}

/// Passes a state on only after it is seen twice in a row, so the guide does
/// not flicker. The first state passes straight through.
class FaceGuideStabilizer {
  FaceGuideState? _shown;
  FaceGuideState? _candidate;

  FaceGuideState add(FaceGuideState state) {
    if (_shown == null || state == _shown || state == _candidate) {
      _shown = state;
      _candidate = null;
    } else {
      _candidate = state;
    }
    return _shown!;
  }
}
