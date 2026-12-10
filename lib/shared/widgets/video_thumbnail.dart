import 'package:veryfyd/shared/media/feed_media_diagnostics.dart';
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:veryfyd/core/utils/image_cache_key.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:path_provider/path_provider.dart';
import 'package:crypto/crypto.dart';

/// Generate a unique filename for caching based on the video URL
String getUniqueFileName(String url) {
  final bytes = utf8.encode(url);
  final digest = md5.convert(bytes);
  return '${digest.toString()}.jpg';
}

/// Thumbnails are decoded natively and fetch the video over the network, so
/// only a couple run at once; a feed of videos would otherwise start them all.
const int _maxConcurrentThumbnails = 2;
int _runningThumbnails = 0;
final Queue<Completer<void>> _thumbnailWaiters = Queue<Completer<void>>();

Future<void> _acquireThumbnailSlot() async {
  if (_runningThumbnails < _maxConcurrentThumbnails) {
    _runningThumbnails++;
    return;
  }
  final waiter = Completer<void>();
  _thumbnailWaiters.add(waiter);
  await waiter.future;
}

void _releaseThumbnailSlot() {
  if (_thumbnailWaiters.isNotEmpty) {
    // Hand the slot straight to the next waiter.
    _thumbnailWaiters.removeFirst().complete();
  } else {
    _runningThumbnails--;
  }
}

/// Generate a thumbnail for a video and cache it in temp folder.
///
/// The cache name ignores the URL's signature (see [stableImageCacheKey]), so a
/// re-signed URL for the same video reuses the file, and includes [maxHeight]
/// so a small tile thumbnail is not served where a large poster is wanted.
Future<File?> generateVideoThumbnail(
  String videoUrl, {
  int maxHeight = 200,
  int quality = 75,
}) async {
  var slotAcquired = false;
  try {
    if (videoUrl.isEmpty) return null;
    final normalizedVideoUrl = _normalizeVideoUrl(videoUrl);
    if (normalizedVideoUrl.isEmpty) return null;

    final tempDir = await getTemporaryDirectory();

    if (!tempDir.existsSync()) {
      tempDir.createSync(recursive: true);
    }

    final fileName = getUniqueFileName(
      '${stableImageCacheKey(normalizedVideoUrl)}|h$maxHeight',
    );
    final filePath = '${tempDir.path}/$fileName';
    final file = File(filePath);

    // Return cached file if it exists
    if (file.existsSync()) return file;

    final asked = Stopwatch()..start();
    await _acquireThumbnailSlot();
    slotAcquired = true;
    final waitedMs = asked.elapsedMilliseconds;

    // Another caller may have written it while this one waited for a slot.
    if (file.existsSync()) return file;

    // A video that never answers must not hold one of the few slots forever.
    final bytes = await VideoThumbnail.thumbnailData(
      video: normalizedVideoUrl,
      imageFormat: ImageFormat.JPEG,
      maxHeight: maxHeight,
      quality: quality,
    ).timeout(const Duration(seconds: 20));

    FeedMediaDiagnostics.log(
      'thumb.done',
      'host=${Uri.tryParse(normalizedVideoUrl)?.host} slotWait=${waitedMs}ms extract=${asked.elapsedMilliseconds - waitedMs}ms bytes=${bytes?.length ?? 0}',
    );
    if (bytes == null || bytes.isEmpty) return null;

    await file.writeAsBytes(bytes, flush: true);
    return file;
  } catch (error) {
    FeedMediaDiagnostics.log('thumb.failed', 'error=${error.runtimeType}');
    return null;
  } finally {
    if (slotAcquired) _releaseThumbnailSlot();
  }
}

String _normalizeVideoUrl(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '';

  final direct = Uri.tryParse(trimmed);
  if (direct != null &&
      (direct.scheme == 'http' || direct.scheme == 'https') &&
      direct.host.isNotEmpty) {
    return direct.toString();
  }

  final encoded = Uri.tryParse(Uri.encodeFull(trimmed));
  if (encoded != null &&
      (encoded.scheme == 'http' || encoded.scheme == 'https') &&
      encoded.host.isNotEmpty) {
    return encoded.toString();
  }

  return '';
}
