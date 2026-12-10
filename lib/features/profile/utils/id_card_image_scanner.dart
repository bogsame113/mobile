import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:opencv_dart/opencv.dart' as cv;
import 'package:path_provider/path_provider.dart';

/// Detects the largest plausible ID-card quadrilateral and rectifies it locally.
class IdCardImageScanner {
  const IdCardImageScanner._();

  static Future<File?> scan(File photo) async {
    try {
      final bytes = await Isolate.run(() => _scanPath(photo.path));
      if (bytes == null || bytes.isEmpty) return null;

      final directory = await getTemporaryDirectory();
      final file = File(
        '${directory.path}${Platform.pathSeparator}'
        'veryfyd_id_scan_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  static Uint8List? _scanPath(String path) {
    cv.Mat? image;
    cv.Mat? gray;
    cv.Mat? softened;
    cv.Mat? edges;
    cv.Mat? transform;
    cv.Mat? rectified;
    cv.VecVecPoint? contours;
    cv.VecPoint? source;
    cv.VecPoint? destination;
    cv.VecI32? encodeParameters;

    try {
      image = cv.imread(path, flags: cv.IMREAD_COLOR);
      if (image.isEmpty) return null;

      gray = cv.cvtColor(image, cv.COLOR_BGR2GRAY);
      softened = cv.gaussianBlur(gray, (5, 5), 0);
      edges = cv.canny(softened, 55, 165);
      contours =
          cv.findContours(edges, cv.RETR_LIST, cv.CHAIN_APPROX_SIMPLE).$1;

      final imageArea = image.cols * image.rows.toDouble();
      final orderedContours =
          contours.toList()..sort(
            (left, right) =>
                cv.contourArea(right).compareTo(cv.contourArea(left)),
          );

      List<cv.Point>? corners;
      for (final contour in orderedContours.take(30)) {
        final area = cv.contourArea(contour);
        if (area < imageArea * 0.08 || area > imageArea * 0.88) continue;

        final approximation = cv.approxPolyDP(
          contour,
          cv.arcLength(contour, true) * 0.02,
          true,
        );
        if (approximation.length == 4 && cv.isContourConvex(approximation)) {
          final candidate = _orderCorners(approximation.toList());
          final width = math.max(
            _distance(candidate[0], candidate[1]),
            _distance(candidate[3], candidate[2]),
          );
          final height = math.max(
            _distance(candidate[0], candidate[3]),
            _distance(candidate[1], candidate[2]),
          );
          final aspect = math.max(width / height, height / width);
          if (aspect >= 1.25 && aspect <= 2.15) {
            corners = candidate;
            approximation.dispose();
            break;
          }
        }
        approximation.dispose();
      }
      if (corners == null) return null;

      final width =
          math
              .max(
                _distance(corners[0], corners[1]),
                _distance(corners[3], corners[2]),
              )
              .round();
      final height =
          math
              .max(
                _distance(corners[0], corners[3]),
                _distance(corners[1], corners[2]),
              )
              .round();
      if (width < 80 || height < 50) return null;

      source = cv.VecPoint.fromList(corners);
      destination = cv.VecPoint.fromList([
        cv.Point(0, 0),
        cv.Point(width - 1, 0),
        cv.Point(width - 1, height - 1),
        cv.Point(0, height - 1),
      ]);
      transform = cv.getPerspectiveTransform(source, destination);
      rectified = cv.warpPerspective(image, transform, (
        width,
        height,
      ), flags: cv.INTER_LINEAR);
      encodeParameters = cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, 92]);
      final (encoded, bytes) = cv.imencode(
        '.jpg',
        rectified,
        params: encodeParameters,
      );
      return encoded ? bytes : null;
    } catch (_) {
      return null;
    } finally {
      encodeParameters?.dispose();
      rectified?.dispose();
      transform?.dispose();
      destination?.dispose();
      source?.dispose();
      contours?.dispose();
      edges?.dispose();
      softened?.dispose();
      gray?.dispose();
      image?.dispose();
    }
  }

  static List<cv.Point> _orderCorners(List<cv.Point> points) {
    final bySum = [...points]..sort((a, b) => (a.x + a.y).compareTo(b.x + b.y));
    final byDifference = [...points]
      ..sort((a, b) => (b.x - b.y).compareTo(a.x - a.y));
    return [bySum.first, byDifference.first, bySum.last, byDifference.last];
  }

  static double _distance(cv.Point first, cv.Point second) {
    final dx = (first.x - second.x).toDouble();
    final dy = (first.y - second.y).toDouble();
    return math.sqrt(dx * dx + dy * dy);
  }
}
