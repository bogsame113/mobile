import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/widgets.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:video_player/video_player.dart';
import 'feed_media_diagnostics.dart';
import 'media_url.dart';
import 'cdn_video_cache.dart';

class VideoStreamSupport {
  static const Duration _defaultInitializeTimeout = Duration(seconds: 12);
  static const Duration _hlsInitializeTimeout = Duration(seconds: 45);
  static const double _softPlaybackShortestSideThreshold = 540;
  static const double _softPlaybackLongestSideThreshold = 960;
  static const double _softPlaybackPixelCountThreshold = 960 * 540;
  static const String _hlsAcceptHeader =
      'application/vnd.apple.mpegurl,application/x-mpegURL,video/*,*/*;q=0.8';
  static final RegExp _videoTypePattern = RegExp(
    r'''(?:^|[{\s,])(?:type|content_type|contenttype|media_type|mediatype|mime_type|mimetype)\s*[:=]\s*["']?video(?:/|["'\s,}])''',
  );

  static bool isVideoLikeMediaReference(String value) {
    final lower = value.trim().toLowerCase();
    if (lower.isEmpty) return false;

    return _videoTypePattern.hasMatch(lower) ||
        lower.contains('"type":"video"') ||
        lower.contains("'type':'video'") ||
        lower.contains('type: video') ||
        lower.contains('video/mp4') ||
        lower.contains('video/quicktime') ||
        lower.contains('application/vnd.apple.mpegurl') ||
        lower.contains('application/x-mpegurl') ||
        _containsKnownVideoExtension(lower);
  }

  static bool isHlsReference(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri != null) value = CdnVideoCache.instance.originalUri(uri).toString();
    final lower = value.trim().toLowerCase();
    if (lower.isEmpty) return false;

    return lower.contains('application/vnd.apple.mpegurl') ||
        lower.contains('application/x-mpegurl') ||
        _matchesExtension(lower, '.m3u8');
  }

  static Uri? tryParsePlayableVideoUri(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;

    Uri? parsed = Uri.tryParse(trimmed);
    final hasValidNetworkScheme =
        parsed != null &&
        (parsed.scheme == 'http' || parsed.scheme == 'https') &&
        parsed.host.isNotEmpty;
    if (hasValidNetworkScheme) {
      return CdnVideoCache.instance.originalUri(parsed);
    }

    parsed = Uri.tryParse(Uri.encodeFull(trimmed));
    final hasValidEncodedNetworkScheme =
        parsed != null &&
        (parsed.scheme == 'http' || parsed.scheme == 'https') &&
        parsed.host.isNotEmpty;
    return hasValidEncodedNetworkScheme ? parsed : null;
  }

  static Duration initializeTimeoutFor(String value) {
    return isHlsReference(value)
        ? _hlsInitializeTimeout
        : _defaultInitializeTimeout;
  }

  static VideoFormat? inferFormatHint(String value) {
    return isHlsReference(value) ? VideoFormat.hls : null;
  }

  static bool isLikelyLowResolutionDimensions(double width, double height) {
    if (!width.isFinite || !height.isFinite) return false;

    final safeWidth = width.abs();
    final safeHeight = height.abs();
    if (safeWidth <= 0 || safeHeight <= 0) {
      return false;
    }

    final shortestSide = math.min(safeWidth, safeHeight);
    final longestSide = math.max(safeWidth, safeHeight);
    final pixelCount = safeWidth * safeHeight;

    return shortestSide < _softPlaybackShortestSideThreshold ||
        longestSide < _softPlaybackLongestSideThreshold ||
        pixelCount < _softPlaybackPixelCountThreshold;
  }

  static bool isLikelyLowResolutionPlayback(VideoPlayerValue value) {
    final size = value.size;
    return isLikelyLowResolutionDimensions(size.width, size.height);
  }

  static int estimatedPixelCount(double width, double height) {
    if (!width.isFinite || !height.isFinite) return 0;
    final safeWidth = width.abs();
    final safeHeight = height.abs();
    if (safeWidth <= 0 || safeHeight <= 0) {
      return 0;
    }
    return (safeWidth * safeHeight).round();
  }

  static int playbackPixelCount(VideoPlayerValue value) {
    final size = value.size;
    return estimatedPixelCount(size.width, size.height);
  }

  static bool shouldPromoteCandidatePlayback({
    required VideoPlayerValue candidate,
    required VideoPlayerValue baseline,
  }) {
    final candidatePixels = playbackPixelCount(candidate);
    final baselinePixels = playbackPixelCount(baseline);
    if (candidatePixels <= 0) return false;
    if (baselinePixels <= 0) return true;

    final candidateSoft = isLikelyLowResolutionPlayback(candidate);
    final baselineSoft = isLikelyLowResolutionPlayback(baseline);
    if (baselineSoft && !candidateSoft) {
      return true;
    }
    if (candidateSoft && !baselineSoft) {
      return false;
    }

    if (candidatePixels >= (baselinePixels * 1.35)) {
      return true;
    }

    final baselineSize = baseline.size;
    final candidateSize = candidate.size;
    final baselineShortest = math.min(
      baselineSize.width.abs(),
      baselineSize.height.abs(),
    );
    final candidateShortest = math.min(
      candidateSize.width.abs(),
      candidateSize.height.abs(),
    );
    final baselineLongest = math.max(
      baselineSize.width.abs(),
      baselineSize.height.abs(),
    );
    final candidateLongest = math.max(
      candidateSize.width.abs(),
      candidateSize.height.abs(),
    );

    return candidateShortest > (baselineShortest * 1.2) &&
        candidateLongest > (baselineLongest * 1.1);
  }

  static BoxFit preferredFeedBoxFitForDimensions(
    double width,
    double height, {
    bool preserveAspectRatio = false,
  }) {
    if (preserveAspectRatio) {
      return BoxFit.contain;
    }

    if (!width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
      return BoxFit.cover;
    }

    final aspectRatio = width / height;
    if (aspectRatio >= 1.0) {
      return BoxFit.contain;
    }

    if (isLikelyLowResolutionDimensions(width, height)) {
      return BoxFit.contain;
    }

    return BoxFit.cover;
  }

  static Future<Map<String, String>> buildHttpHeaders(Uri videoUri) async {
    final headers = <String, String>{'Accept': _hlsAcceptHeader};
    if (!_isApiHost(videoUri)) return headers;

    try {
      final prefs = await SharedPreferences.getInstance();
      final accessToken = prefs.getString('access_token')?.trim() ?? '';
      if (accessToken.isNotEmpty) {
        headers['Cookie'] = 'access_token=$accessToken';
      }
    } catch (_) {
      // Best effort only; playback can still work without auth headers.
    }

    return headers;
  }

  /// Saves the first part (about half, at most 10 MB) of an upcoming video
  /// on the device, so it starts from there when it is opened. Best effort:
  /// it never throws and never creates a player.
  static Future<void> prefetchStart(
    Uri videoUri, {
    bool Function()? shouldContinue,
  }) async {
    try {
      final uri = Uri.parse(MediaUrl.forDisplay(videoUri.toString()));
      await CdnVideoCache.instance.prefetchStart(
        uri,
        await buildHttpHeaders(uri),
        isHls: isHlsReference(uri.toString()),
        shouldContinue: shouldContinue,
      );
    } catch (_) {}
  }

  static Future<VideoPlayerController> createAndInitializeNetworkController(
    Uri videoUri, {
    required VideoPlayerOptions videoPlayerOptions,
  }) async {
    videoUri = Uri.parse(MediaUrl.forDisplay(videoUri.toString()));
    final httpHeaders = await buildHttpHeaders(videoUri);
    final timeout = initializeTimeoutFor(videoUri.toString());
    final formatHint = inferFormatHint(videoUri.toString());
    final isLikelyHls = isHlsReference(videoUri.toString());
    Uri playbackUri = videoUri;
    try {
      playbackUri = await CdnVideoCache.instance.playbackUri(
        videoUri,
        httpHeaders,
        isHls: isLikelyHls,
      );
    } catch (_) {
      // Cache setup failure must not prevent ordinary network playback.
    }

    Future<VideoPlayerController> createController(VideoFormat? hint) async {
      final controller = VideoPlayerController.networkUrl(
        playbackUri,
        videoPlayerOptions: videoPlayerOptions,
        httpHeaders: httpHeaders,
        formatHint: hint,
      );

      final took = Stopwatch()..start();
      final viaProxy = playbackUri != videoUri;
      try {
        await controller.initialize().timeout(timeout);
        FeedMediaDiagnostics.log(
          'net.init.ok',
          'host=${videoUri.host} hls=$isLikelyHls proxy=$viaProxy hint=${hint?.name} ${took.elapsedMilliseconds}ms',
        );
        return controller;
      } catch (error) {
        FeedMediaDiagnostics.log(
          'net.init.failed',
          'host=${videoUri.host} hls=$isLikelyHls proxy=$viaProxy hint=${hint?.name} ${took.elapsedMilliseconds}ms/${timeout.inSeconds}s error=${error.runtimeType}',
        );
        controller.dispose();
        rethrow;
      }
    }

    try {
      return await createController(formatHint);
    } catch (error) {
      if (playbackUri != videoUri) {
        playbackUri = videoUri;
        try {
          return await createController(formatHint);
        } catch (_) {
          if (formatHint == null) rethrow;
          return createController(null);
        }
      }
      if (formatHint == null) rethrow;
      return createController(null);
    }
  }

  static bool _containsKnownVideoExtension(String lower) {
    return _matchesExtension(lower, '.mp4') ||
        _matchesExtension(lower, '.m3u8') ||
        _matchesExtension(lower, '.webm') ||
        _matchesExtension(lower, '.mov') ||
        _matchesExtension(lower, '.m4v') ||
        _matchesExtension(lower, '.avi') ||
        _matchesExtension(lower, '.mkv');
  }

  static bool _matchesExtension(String lower, String extension) {
    return lower.endsWith(extension) ||
        lower.contains('$extension?') ||
        lower.contains('$extension#');
  }

  static bool _isApiHost(Uri videoUri) {
    final videoHost = videoUri.host.trim().toLowerCase();
    if (videoHost.isEmpty) return false;

    try {
      final apiUri = Uri.tryParse(Environment.instance.apiBaseUrl);
      final apiHost = apiUri?.host.trim().toLowerCase() ?? '';
      return apiHost.isNotEmpty && apiHost == videoHost;
    } catch (_) {
      return false;
    }
  }


}
