import 'dart:convert'; // For jsonDecode
import 'dart:math' show max;
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/request_limiter.dart';
import '../../../core/config/environment.dart';
import '../models/image_model.dart';
import '../../media/feed_media_diagnostics.dart';
import '../../media/media_url.dart';

class ImageRepository {
  final ApiClient _apiClient;
  final DateTime Function() _now;
  static final Map<String, ImageModel> _imageCache =
      {}; // In-memory cache for ImageModel

  /// When each cached answer is asked for again, wherever the cache is read.
  /// The server signs every URL, original or variant, for one hour, so an
  /// answer is used for [_urlTtl], or for [_variantFallbackTtl] when it is an
  /// original that a variant is about to replace. Past that time the entry
  /// stays until the next answer replaces it: it stands in for a request that
  /// fails.
  static final Map<String, DateTime> _imageExpiry = {};

  /// The cache keeps the addresses of the latest pictures seen, not every one
  /// of the session.
  static const int maxCachedImages = 500;

  /// A feed page builds many pictures together, each asking for its address.
  /// Only this many asks run at once; the rest wait their turn, the newest
  /// first (what was just scrolled to), and an ask whose picture is no longer
  /// on any screen is dropped instead of sent.
  static const int maxConcurrentLookups = 8;
  static final RequestLimiter _lookupLimiter = RequestLimiter(
    maxConcurrent: maxConcurrentLookups,
    newestFirst: true,
  );

  static const Duration _lookupTimeout = Duration(seconds: 20);

  /// Who still wants the answer of each lookup on its way.
  static final Map<String, List<bool Function()>> _lookupWanted = {};

  /// Lookups on their way, so the same picture asked twice meanwhile waits for
  /// the first answer instead of asking again.
  static final Map<String, Future<ImageModel>> _lookupsInFlight = {};
  static const _variantFallbackTtl = Duration(seconds: 30);
  static const _urlTtl = Duration(minutes: 50);

  /// Pictures whose lookup just failed, and until when they are not asked for
  /// again. A card that rebuilds, or scrolls back into view, would otherwise
  /// repeat the same failing request each time.
  static final Map<String, DateTime> _failedUntil = {};
  static const _failureRetryDelay = Duration(seconds: 10);
  static final ImageModel _emptyImageModel = ImageModel(imageUrl: '');

  /// Clock of a repository made without its own `now`: the widgets make theirs
  /// that way, so a test that needs time to pass moves this one.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  ImageRepository({ApiClient? apiClient, DateTime Function()? now})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>(),
      _now = now ?? (() => clock());

  static String sanitizeImageReference(
    String? value, {
    bool allowFileId = true,
  }) {
    final normalized = value?.trim() ?? '';
    if (normalized.isEmpty || normalized.toLowerCase() == 'null') {
      return '';
    }

    final uri = Uri.tryParse(normalized);
    final isNetworkUrl =
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
    if (!isNetworkUrl) {
      return allowFileId ? normalized : '';
    }

    final nonEmptyPathSegments =
        uri.pathSegments.where((segment) => segment.trim().isNotEmpty).toList();
    if (nonEmptyPathSegments.isEmpty) {
      return '';
    }

    // Azure blob links need at least "container/blob-name" to be valid.
    if (_isBlobHost(uri.host) && nonEmptyPathSegments.length < 2) {
      return '';
    }

    return MediaUrl.forDisplay(normalized);
  }

  static bool isNetworkImageUrl(String? value) {
    final normalized = sanitizeImageReference(value, allowFileId: false);
    if (normalized.isEmpty) return false;

    final uri = Uri.tryParse(normalized);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  static String normalizeFileId(String value) {
    final normalized = sanitizeImageReference(value);
    if (normalized.isEmpty || isNetworkImageUrl(normalized)) {
      return normalized;
    }

    try {
      final decoded = jsonDecode(normalized);
      if (decoded is Map<String, dynamic>) {
        final extracted = sanitizeImageReference(
          decoded['id']?.toString() ??
              decoded['file_id']?.toString() ??
              decoded['fileId']?.toString(),
        );
        if (extracted.isNotEmpty) {
          return extracted;
        }
      } else if (decoded is Map) {
        final dynamicId =
            decoded['id'] ?? decoded['file_id'] ?? decoded['fileId'];
        final extracted = sanitizeImageReference(dynamicId?.toString());
        if (extracted.isNotEmpty) {
          return extracted;
        }
      }
    } catch (_) {
      // Not JSON payload.
      final extracted = _extractFileIdFromLooseMediaDescriptor(normalized);
      if (extracted.isNotEmpty) {
        return extracted;
      }
      if (normalized.startsWith('{') || normalized.startsWith('[')) {
        return '';
      }
    }

    return normalized;
  }

  static String _extractFileIdFromLooseMediaDescriptor(String value) {
    final quotedMatch = RegExp(
      '''["'](?:id|file_id|fileId)["']\\s*:\\s*["']([^"']+)["']''',
    ).firstMatch(value);
    final quotedCandidate = sanitizeImageReference(quotedMatch?.group(1));
    if (quotedCandidate.isNotEmpty) {
      return quotedCandidate;
    }

    final unquotedMatch = RegExp(
      '''(?:^|[{\\s,])(id|file_id|fileId)\\s*:\\s*([^,\\s}]+)''',
    ).firstMatch(value);
    final unquotedCandidate = sanitizeImageReference(unquotedMatch?.group(2));
    if (unquotedCandidate.isNotEmpty) {
      return unquotedCandidate;
    }

    return '';
  }

  static bool _isBlobHost(String host) {
    final normalized = host.toLowerCase();
    return normalized.contains('blob');
  }

  /// Widths the server can serve as resized WebP variants.
  static const List<int> variantWidths = <int>[480, 720, 1080];

  /// Width the feed requests for post images; the feed prefetch must ask for the same one.
  /// The server keeps the aspect ratio and the feed card is square with `BoxFit.cover`, so a
  /// landscape photo is only as tall as 9/16 of this width: 720 would be upscaled on 2x phones.
  static const int feedImageWidth = 1080;

  /// Width for avatars and small logos (a 40 px avatar at 3x is still well under 480).
  static const int thumbnailImageWidth = 480;

  /// Picks the smallest server variant that covers [logicalWidth] on a 2x
  /// screen, accepting up to ~10% upscaling because a smaller file loads
  /// noticeably faster. Returns the largest one when the width is unknown.
  static int variantWidthFor(double? logicalWidth) {
    if (logicalWidth == null || !logicalWidth.isFinite || logicalWidth <= 0) {
      return variantWidths.last;
    }
    final needed = logicalWidth * 2 * 0.9;
    return variantWidths.firstWhere(
      (width) => width >= needed,
      orElse: () => variantWidths.last,
    );
  }

  /// Resolves a signed URL for a stored image.
  ///
  /// When [width] is one of [variantWidths] the server returns a resized WebP
  /// of that width (and falls back to the original when it cannot make one);
  /// without it the original is returned, which full-screen viewers need.
  Future<ImageModel> getImageFileUrl(
    String containerName,
    String fileId, {
    bool includeMetadata = true,
    int? width,
    // False once the caller no longer shows the picture (its widget is gone):
    // a lookup still waiting for a turn is then dropped, not sent.
    bool Function()? isWanted,
  }) async {
    final normalizedContainerName = containerName.trim();
    final normalizedFileId = normalizeFileId(fileId);

    if (normalizedContainerName.isEmpty || normalizedFileId.isEmpty) {
      return _emptyImageModel;
    }

    if (isNetworkImageUrl(normalizedFileId)) {
      return ImageModel(imageUrl: normalizedFileId);
    }

    final int? variantWidth =
        width != null && variantWidths.contains(width) ? width : null;
    final String baseKey = '$normalizedContainerName/$normalizedFileId';
    final String cacheKey =
        variantWidth == null ? baseKey : '$baseKey@w$variantWidth';

    // An entry whose time has come is asked for again, but kept until the new
    // answer arrives: if the request fails, its URL (signed for an hour) is a
    // better answer than an error.
    final expiry = _imageExpiry[cacheKey];
    final expired = expiry != null && !expiry.isAfter(_now());
    ImageModel? expiredEntry;

    // Check if the image URL is already cached
    if (_imageCache.containsKey(cacheKey)) {
      final cached = _imageCache[cacheKey]!;
      final cachedUrl = sanitizeImageReference(
        cached.imageUrl,
        allowFileId: false,
      );
      if (cachedUrl.isNotEmpty) {
        if (!expired) {
          // Most recently used goes last; the oldest is dropped first.
          _imageCache.remove(cacheKey);
          _imageCache[cacheKey] = cached;
          return cached;
        }
        expiredEntry = cached;
      } else {
        _imageCache.remove(cacheKey);
      }
    }

    final failedUntil = _failedUntil[cacheKey];
    if (failedUntil != null) {
      if (failedUntil.isAfter(_now())) {
        throw Exception('Error fetching image URL: failed a moment ago');
      }
      _failedUntil.remove(cacheKey);
    }

    (_lookupWanted[cacheKey] ??= <bool Function()>[]).add(isWanted ?? () => true);

    final running = _lookupsInFlight[cacheKey];
    if (running != null) return running;

    final lookup = _lookupLimiter.run(
      () => _fetchImageFileUrl(
        normalizedContainerName,
        normalizedFileId,
        cacheKey: cacheKey,
        includeMetadata: includeMetadata,
        variantWidth: variantWidth,
        expiredEntry: expiredEntry,
      ),
      // Dropped only when everyone who asked for this picture has gone.
      stillWanted:
          () => _lookupWanted[cacheKey]?.any((wanted) => wanted()) ?? true,
    );
    _lookupsInFlight[cacheKey] = lookup;
    final asked = Stopwatch()..start();
    try {
      return await lookup;
    } finally {
      if (asked.elapsedMilliseconds > 500) {
        FeedMediaDiagnostics.log(
          'img.lookup.slow',
          'id=${FeedMediaDiagnostics.shortId(normalizedFileId)} ${asked.elapsedMilliseconds}ms queue=${_lookupLimiter.waiting} running=${_lookupLimiter.running}',
        );
      }
      if (identical(_lookupsInFlight[cacheKey], lookup)) {
        _lookupsInFlight.remove(cacheKey);
        _lookupWanted.remove(cacheKey);
      }
    }
  }

  Future<ImageModel> _fetchImageFileUrl(
    String normalizedContainerName,
    String normalizedFileId, {
    required String cacheKey,
    required bool includeMetadata,
    required int? variantWidth,
    ImageModel? expiredEntry,
  }) async {
    final String endpoint = '/multimedia/get-image-url';
    final Map<String, dynamic> queryParams = {
      'container_name': normalizedContainerName,
      'file_id': normalizedFileId,
      if (!includeMetadata) 'include_metadata': false,
      if (variantWidth != null) 'width': variantWidth,
    };

    try {
      // A turn is not held for longer than this: a slow network that answers
      // late would otherwise keep all the turns, and every picture would wait
      // behind them.
      final response = await _apiClient
          .get(endpoint, queryParameters: queryParams)
          .timeout(_lookupTimeout);

      if (response.statusCode == 200) {
        final Map<String, dynamic> responseData =
            response.data is String ? jsonDecode(response.data) : response.data;

        final resolvedImageUrl = sanitizeImageReference(
          responseData['image_url']?.toString(),
          allowFileId: false,
        );
        if (resolvedImageUrl.isEmpty) {
          _failedUntil[cacheKey] = _now().add(_failureRetryDelay);
          return _emptyImageModel;
        }

        final imageModel = ImageModel.fromJson({
          ...responseData,
          'image_url': resolvedImageUrl,
        });

        // Cache the complete ImageModel
        _imageCache.remove(cacheKey);
        _imageCache[cacheKey] = imageModel;
        _evictOldestImages();
        // A missing variant is generated asynchronously. Retry later so the
        // first viewer does not keep using the original for the whole session.
        // A source that already fits the width never gets one: its original is
        // the answer for good (until its URL runs out, see [_urlTtl]), and
        // asking again would only get it again.
        final variantMayCome =
            variantWidth != null &&
            responseData['is_variant'] != true &&
            !_fitsWidth(imageModel, variantWidth);
        _imageExpiry[cacheKey] = _now().add(
          variantMayCome ? _variantFallbackTtl : _urlTtl,
        );

        return imageModel;
      } else {
        throw Exception('Failed to fetch image URL: ${response.statusCode}');
      }
    } catch (e) {
      // The entry that ran out is still signed for a while: it stands in, and
      // the failure is not remembered, so the next read asks again.
      if (expiredEntry != null) {
        return expiredEntry;
      }
      _failedUntil[cacheKey] = _now().add(_failureRetryDelay);
      throw Exception('Error fetching image URL: $e');
    }
  }

  static void _evictOldestImages() {
    while (_imageCache.length > maxCachedImages) {
      final oldest = _imageCache.keys.first;
      _imageCache.remove(oldest);
      _imageExpiry.remove(oldest);
    }
  }

  /// Whether the server has no variant to make for [model] at [width], so its
  /// original is final: the larger side (an EXIF-rotated photo can show wider
  /// than it is stored) is no wider than [width], and both sides are known, the
  /// two things the server needs to skip the resize without opening the file.
  /// Animated or oversized sources are skipped too, but only the server can
  /// tell; those keep the retry.
  static bool _fitsWidth(ImageModel model, int width) {
    final dimensions = model.metadata?.dimensions;
    if (dimensions == null || dimensions.width <= 0 || dimensions.height <= 0) {
      return false;
    }
    return max(dimensions.width, dimensions.height) <= width;
  }

  /// Clear cache for a specific user's profile picture
  static void clearUserCache(String userId) {
    final normalizedUserId = normalizeFileId(userId);
    if (normalizedUserId.isEmpty) return;

    // Also drops the resized variants cached under 'user/<id>@w<width>'.
    final userCacheKey = 'user/$normalizedUserId';
    _imageCache.removeWhere(
      (key, _) => key == userCacheKey || key.startsWith('$userCacheKey@w'),
    );
    _imageExpiry.removeWhere(
      (key, _) => key == userCacheKey || key.startsWith('$userCacheKey@w'),
    );
    _failedUntil.removeWhere(
      (key, _) => key == userCacheKey || key.startsWith('$userCacheKey@w'),
    );
  }

  /// Clear all cached images
  static void clearAllCache() {
    _lookupsInFlight.clear();
    _lookupWanted.clear();
    _imageCache.clear();
    _imageExpiry.clear();
    _failedUntil.clear();
  }

  /// Build image URL synchronously for performance-critical rendering
  /// This method constructs the URL format expected by the backend
  /// Uses environment-configured base URL - throws if not configured
  static String buildImageUrl(
    String containerName,
    String fileId,
    String rendition,
  ) {
    final normalizedContainerName = containerName.trim();
    final normalizedFileId = normalizeFileId(fileId);
    if (normalizedContainerName.isEmpty || normalizedFileId.isEmpty) {
      return '';
    }

    if (isNetworkImageUrl(normalizedFileId)) {
      return normalizedFileId;
    }

    // Check cache first for existing URL (not one whose signature ran out)
    final String cacheKey = '$normalizedContainerName/$normalizedFileId';
    final expiry = _imageExpiry[cacheKey];
    final expired = expiry != null && !expiry.isAfter(clock());
    if (!expired && _imageCache.containsKey(cacheKey)) {
      final cachedUrl = sanitizeImageReference(
        _imageCache[cacheKey]!.imageUrl,
        allowFileId: false,
      );
      if (cachedUrl.isEmpty) {
        _imageCache.remove(cacheKey);
        return '';
      }

      // Apply rendition suffix if needed
      if (rendition != 'sm' && cachedUrl.isNotEmpty) {
        final uri = Uri.parse(cachedUrl);
        final pathWithRendition = '${uri.path}-$rendition';
        return uri.replace(path: pathWithRendition).toString();
      }
      return cachedUrl;
    }

    // Get base URL from environment configuration - required
    try {
      final baseUrl = Environment.instance.imageServiceBaseUrl;
      if (baseUrl.isEmpty) {
        throw const MissingEnvironmentVariablesException(['API_BASE_URL']);
      }
      final normalizedBaseUrl =
          baseUrl.endsWith('/')
              ? baseUrl.substring(0, baseUrl.length - 1)
              : baseUrl;
      return '$normalizedBaseUrl/$normalizedContainerName/$normalizedFileId';
    } on MissingEnvironmentVariablesException {
      rethrow;
    } catch (_) {
      throw Exception(
        'API_BASE_URL not configured. Please set API_BASE_URL in your .env file. '
        'See .env.example for details.',
      );
    }
  }
}
