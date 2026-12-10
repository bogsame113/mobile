import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';

import '../../../core/api/api_client.dart';
import '../../../core/config/environment.dart';
import '../../image/repositories/image_repository.dart';

enum VideoPlaybackStatus { ready, pending, processing, failed, unavailable }

class VideoPlaybackState {
  final VideoPlaybackStatus status;
  final String playbackUrl;
  final String previewUrl;
  final String message;
  final String streamMode;
  final bool shouldPoll;
  final Duration pollInterval;

  const VideoPlaybackState({
    required this.status,
    this.playbackUrl = '',
    this.previewUrl = '',
    this.message = '',
    this.streamMode = '',
    this.shouldPoll = false,
    this.pollInterval = Duration.zero,
  });

  bool get isReady =>
      status == VideoPlaybackStatus.ready && playbackUrl.trim().isNotEmpty;
  bool get isProcessing =>
      status == VideoPlaybackStatus.pending ||
      status == VideoPlaybackStatus.processing;
  bool get isFailed => status == VideoPlaybackStatus.failed;
  bool get hasPreviewPlayback => previewUrl.trim().isNotEmpty;

  VideoPlaybackState copyWith({
    VideoPlaybackStatus? status,
    String? playbackUrl,
    String? previewUrl,
    String? message,
    String? streamMode,
    bool? shouldPoll,
    Duration? pollInterval,
  }) {
    return VideoPlaybackState(
      status: status ?? this.status,
      playbackUrl: playbackUrl ?? this.playbackUrl,
      previewUrl: previewUrl ?? this.previewUrl,
      message: message ?? this.message,
      streamMode: streamMode ?? this.streamMode,
      shouldPoll: shouldPoll ?? this.shouldPoll,
      pollInterval: pollInterval ?? this.pollInterval,
    );
  }

  static const VideoPlaybackState unavailable = VideoPlaybackState(
    status: VideoPlaybackStatus.unavailable,
  );
}

class MultimediaRepository {
  static const Duration _hlsPlaybackCacheTtl = Duration(minutes: 10);

  static final Map<String, _CachedPlaybackState> _hlsPlaybackUrlCache =
      <String, _CachedPlaybackState>{};
  static final Map<String, Future<VideoPlaybackState>> _inFlightPlaybackStates =
      <String, Future<VideoPlaybackState>>{};

  /// What the server last said about a video that is not ready (queued or
  /// processing), kept for the poll interval it gave, else for
  /// [playbackStateRetryDelay]: a card mounted again, or a second card on the
  /// same video, does not ask inside that time. The card's own poll waits for
  /// the interval the server gave, or 1.5 s if it gave none, and runs only
  /// while the card is visible, with `RuntimeFlags.playbackPoll` on, for a
  /// queued or processing answer that says to poll and has a playable preview
  /// URL. The server never answers failed to this call: it queues a failed
  /// transcode again itself and answers pending.
  static final Map<String, _NotReadyState> _notReadyStates =
      <String, _NotReadyState>{};

  /// Clock for the caches; tests replace it.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  final ApiClient _apiClient;

  MultimediaRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  Future<VideoPlaybackState> getVideoPlaybackState(
    String containerName,
    String fileId, {
    bool forceRegenerate = false,
  }) async {
    final normalizedContainerName = containerName.trim();
    final normalizedFileId = ImageRepository.normalizeFileId(fileId);

    if (normalizedContainerName.isEmpty || normalizedFileId.isEmpty) {
      return VideoPlaybackState.unavailable;
    }

    if (_isDirectUrl(normalizedFileId)) {
      return _looksLikeHlsUrl(normalizedFileId)
          ? VideoPlaybackState(
            status: VideoPlaybackStatus.ready,
            playbackUrl: normalizedFileId,
            streamMode: 'hls',
          )
          : const VideoPlaybackState(
            status: VideoPlaybackStatus.unavailable,
            message: 'Video is not available for HLS playback yet.',
          );
    }

    final cacheKey = '$normalizedContainerName/$normalizedFileId';
    final cachedState = _readCachedState(cacheKey);
    if (cachedState != null) {
      return VideoPlaybackState(
        status: VideoPlaybackStatus.ready,
        playbackUrl: cachedState.playbackUrl,
        previewUrl: cachedState.previewUrl,
        streamMode: 'hls',
      );
    }

    // A regenerate request is the user's retry: it always asks.
    final notReadyState = forceRegenerate ? null : _readNotReadyState(cacheKey);
    if (notReadyState != null) {
      return notReadyState;
    }

    final inFlightRequest = _inFlightPlaybackStates[cacheKey];
    if (inFlightRequest != null) {
      return inFlightRequest;
    }

    final request = _fetchVideoPlaybackStateInternal(
      normalizedContainerName,
      normalizedFileId,
      forceRegenerate: forceRegenerate,
    );
    _inFlightPlaybackStates[cacheKey] = request;

    try {
      return await request;
    } finally {
      _inFlightPlaybackStates.remove(cacheKey);
    }
  }

  Future<String?> resolveVideoPlaybackUrl(
    String containerName,
    String fileId, {
    bool forceRegenerate = false,
  }) async {
    final playbackState = await getVideoPlaybackState(
      containerName,
      fileId,
      forceRegenerate: forceRegenerate,
    );
    return playbackState.isReady ? playbackState.playbackUrl : null;
  }

  Future<String?> resolveHlsPlaybackUrl(
    String containerName,
    String fileId, {
    bool forceRegenerate = false,
  }) async {
    final playbackState = await getVideoPlaybackState(
      containerName,
      fileId,
      forceRegenerate: forceRegenerate,
    );
    return playbackState.isReady ? playbackState.playbackUrl : null;
  }

  static void clearPlaybackCache() {
    _hlsPlaybackUrlCache.clear();
    _notReadyStates.clear();
    _inFlightPlaybackStates.clear();
  }

  Future<VideoPlaybackState> _fetchVideoPlaybackStateInternal(
    String containerName,
    String fileId, {
    required bool forceRegenerate,
  }) async {
    final responsePayload = await _requestVideoPlaybackState(
      containerName: containerName,
      fileId: fileId,
      forceRegenerate: forceRegenerate,
    );
    if (responsePayload == null) {
      return const VideoPlaybackState(
        status: VideoPlaybackStatus.unavailable,
        message: 'Unable to determine HLS playback status.',
      );
    }

    final playbackState = _parseVideoPlaybackState(
      responsePayload,
      containerName: containerName,
      fileId: fileId,
    );
    final cacheKey = '$containerName/$fileId';
    if (!playbackState.isReady) {
      _notReadyStates[cacheKey] = (
        state: playbackState,
        at: now(),
        keepFor:
            playbackState.pollInterval > Duration.zero
                ? playbackState.pollInterval
                : playbackStateRetryDelay,
      );
      return playbackState;
    }

    _notReadyStates.remove(cacheKey);
    _hlsPlaybackUrlCache[cacheKey] = _CachedPlaybackState(
      playbackUrl: playbackState.playbackUrl,
      previewUrl: playbackState.previewUrl,
      expiresAt: now().add(_hlsPlaybackCacheTtl),
    );
    return playbackState;
  }

  /// The status call is a POST, which the shared retry interceptor never
  /// repeats. A card that came up while many others were loading (a fast
  /// scroll) would therefore stay on "Unable to determine HLS playback status"
  /// after one dropped request, so transient failures are retried here.
  static const int _maxPlaybackStateAttempts = 3;

  @visibleForTesting
  static Duration playbackStateRetryDelay = const Duration(milliseconds: 600);

  Future<Map<String, dynamic>?> _requestVideoPlaybackState({
    required String containerName,
    required String fileId,
    required bool forceRegenerate,
  }) async {
    for (var attempt = 1; ; attempt++) {
      try {
        final response = await _apiClient.post(
          '/multimedia/video-playback-state',
          data: {
            'container_name': containerName,
            'file_id': fileId,
            'force_regenerate': forceRegenerate,
          },
        );
        return _responseAsMap(response.data);
      } on DioException catch (error) {
        // A regenerate request changes state on the server; never repeat it.
        if (forceRegenerate ||
            attempt >= _maxPlaybackStateAttempts ||
            !_isTransientPlaybackFailure(error)) {
          return null;
        }
      } catch (_) {
        return null;
      }
      await Future<void>.delayed(playbackStateRetryDelay * attempt);
    }
  }

  static bool _isTransientPlaybackFailure(DioException error) {
    final statusCode = error.response?.statusCode;
    if (statusCode != null) {
      return statusCode >= 500 || statusCode == 408 || statusCode == 429;
    }
    return error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.unknown;
  }

  VideoPlaybackState _parseVideoPlaybackState(
    Map<String, dynamic> payload, {
    required String containerName,
    required String fileId,
  }) {
    final status = _statusFromString(_readString(payload, const ['status']));
    final previewUrl = _extractPreviewUrl(payload);
    final streamMode = _readString(payload, const [
      'stream_mode',
      'streamMode',
    ]);
    final shouldPoll = _readBool(payload, const ['should_poll', 'shouldPoll']);
    final pollIntervalMs = _readInt(payload, const [
      'poll_interval_ms',
      'pollIntervalMs',
    ]);
    if (status == VideoPlaybackStatus.ready) {
      final playlistUrl = _extractPlaylistUrl(
        payload,
        containerName: containerName,
        fileId: fileId,
      );
      if (playlistUrl != null && playlistUrl.isNotEmpty) {
        return VideoPlaybackState(
          status: VideoPlaybackStatus.ready,
          playbackUrl: playlistUrl,
          previewUrl: previewUrl,
          message: _readString(payload, const ['message']),
          streamMode: streamMode.isNotEmpty ? streamMode : 'hls',
          shouldPoll: shouldPoll,
          pollInterval:
              pollIntervalMs > 0
                  ? Duration(milliseconds: pollIntervalMs)
                  : Duration.zero,
        );
      }
      return const VideoPlaybackState(
        status: VideoPlaybackStatus.unavailable,
        message: 'HLS playlist is ready but no playback URL was returned.',
      );
    }

    final message = _readString(payload, const ['message']);
    return VideoPlaybackState(
      status: status,
      previewUrl: previewUrl,
      message: message.isNotEmpty ? message : _defaultMessageForStatus(status),
      streamMode: streamMode,
      shouldPoll: shouldPoll,
      pollInterval:
          pollIntervalMs > 0
              ? Duration(milliseconds: pollIntervalMs)
              : Duration.zero,
    );
  }

  static VideoPlaybackStatus _statusFromString(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'ready':
      case 'completed':
        return VideoPlaybackStatus.ready;
      case 'pending':
      case 'queued':
        return VideoPlaybackStatus.pending;
      case 'processing':
        return VideoPlaybackStatus.processing;
      case 'failed':
        return VideoPlaybackStatus.failed;
      default:
        return VideoPlaybackStatus.unavailable;
    }
  }

  static String _defaultMessageForStatus(VideoPlaybackStatus status) {
    switch (status) {
      case VideoPlaybackStatus.pending:
        return 'Video is queued for streaming.';
      case VideoPlaybackStatus.processing:
        return 'Video is still processing for streaming.';
      case VideoPlaybackStatus.failed:
        return 'Video streaming preparation failed.';
      case VideoPlaybackStatus.ready:
        return '';
      case VideoPlaybackStatus.unavailable:
        return 'Video is not available for HLS playback yet.';
    }
  }

  String? _extractPlaylistUrl(
    Map<String, dynamic> payload, {
    required String containerName,
    required String fileId,
  }) {
    final canonicalPlaylistUrl = _buildPlaylistApiUrl(
      containerName: containerName,
      fileId: fileId,
    );
    final raw = _readString(payload, const [
      'playback_url',
      'playbackUrl',
      'playlist_url',
      'playlistUrl',
    ]);
    if (raw.isNotEmpty) {
      final normalizedRawPlaylistUrl = _normalizePlaylistUrl(
        raw,
        canonicalPlaylistUrl: canonicalPlaylistUrl,
      );
      if (normalizedRawPlaylistUrl != null &&
          normalizedRawPlaylistUrl.isNotEmpty) {
        return normalizedRawPlaylistUrl;
      }
    }

    final hasPlaylistSignal = _hasPlaylistSignal(payload);
    if (hasPlaylistSignal &&
        canonicalPlaylistUrl != null &&
        canonicalPlaylistUrl.isNotEmpty) {
      return canonicalPlaylistUrl;
    }

    final status = _readString(payload, const ['status']).toUpperCase();
    if (status == 'COMPLETED') {
      return canonicalPlaylistUrl;
    }

    return null;
  }

  String _extractPreviewUrl(Map<String, dynamic> payload) {
    final raw = _readString(payload, const [
      'preview_url',
      'previewUrl',
      'source_url',
      'sourceUrl',
    ]);
    if (raw.isEmpty) {
      return '';
    }

    final sanitized = ImageRepository.sanitizeImageReference(
      raw,
      allowFileId: false,
    );
    return sanitized;
  }

  String? _normalizePlaylistUrl(
    String rawPlaylistUrl, {
    required String? canonicalPlaylistUrl,
  }) {
    if (rawPlaylistUrl.startsWith('/')) {
      final resolvedRelative = _resolveRelativeApiUrl(rawPlaylistUrl);
      if (resolvedRelative != null && resolvedRelative.isNotEmpty) {
        return resolvedRelative;
      }
    }

    final sanitized = ImageRepository.sanitizeImageReference(
      rawPlaylistUrl,
      allowFileId: false,
    );
    if (sanitized.isEmpty) {
      return null;
    }

    final playlistUri = Uri.tryParse(sanitized);
    if (playlistUri == null || playlistUri.host.isEmpty) {
      return sanitized;
    }

    if (_shouldKeepRawPlaylistUri(playlistUri)) {
      return sanitized;
    }

    if (_looksLikeBrokenApiPlaylistUri(playlistUri) &&
        canonicalPlaylistUrl != null &&
        canonicalPlaylistUrl.isNotEmpty) {
      return canonicalPlaylistUrl;
    }

    return sanitized;
  }

  bool _shouldKeepRawPlaylistUri(Uri playlistUri) {
    if (_isBlobHost(playlistUri.host)) {
      return true;
    }

    final apiUri = Uri.tryParse(Environment.instance.apiBaseUrl);
    final apiOrigin = _normalizedOrigin(apiUri);
    final playlistOrigin = _normalizedOrigin(playlistUri);
    final path = playlistUri.path.toLowerCase();

    if (apiOrigin.isNotEmpty &&
        playlistOrigin == apiOrigin &&
        path.endsWith('/multimedia/hls/playlist.m3u8')) {
      return true;
    }

    for (final key in playlistUri.queryParameters.keys) {
      final normalizedKey = key.trim().toLowerCase();
      if (normalizedKey.contains('token') ||
          normalizedKey.contains('sig') ||
          normalizedKey == 'exp' ||
          normalizedKey.contains('expires')) {
        return true;
      }
    }

    return false;
  }

  bool _looksLikeBrokenApiPlaylistUri(Uri playlistUri) {
    final path = playlistUri.path.toLowerCase();
    final hasPlaylistEndpointShape =
        path.endsWith('/playlist.m3u8') &&
        (path.contains('/hls/') || path.contains('/multimedia/'));
    if (!hasPlaylistEndpointShape) {
      return false;
    }

    final apiUri = Uri.tryParse(Environment.instance.apiBaseUrl);
    final apiOrigin = _normalizedOrigin(apiUri);
    final playlistOrigin = _normalizedOrigin(playlistUri);

    if (playlistOrigin.isEmpty) return false;
    final hasExpectedGatewayPath = path.endsWith(
      '/multimedia/hls/playlist.m3u8',
    );
    if (apiOrigin.isNotEmpty &&
        playlistOrigin == apiOrigin &&
        hasExpectedGatewayPath) {
      return false;
    }

    return playlistUri.queryParameters.containsKey('container_name') &&
        playlistUri.queryParameters.containsKey('file_id');
  }

  static String _normalizedOrigin(Uri? uri) {
    if (uri == null || uri.host.trim().isEmpty) {
      return '';
    }

    final host = uri.host.trim().toLowerCase();
    final scheme = uri.scheme.trim().toLowerCase();
    final port =
        uri.hasPort
            ? uri.port
            : (scheme == 'https'
                ? 443
                : scheme == 'http'
                ? 80
                : 0);
    return '$scheme://$host:$port';
  }

  static bool _isBlobHost(String host) {
    final normalizedHost = host.trim().toLowerCase();
    return normalizedHost.contains('blob');
  }

  static bool _hasPlaylistSignal(Map<String, dynamic> payload) {
    final rawPlaylistUrl = payload['playlist_url']?.toString().trim() ?? '';
    if (rawPlaylistUrl.isNotEmpty) {
      return true;
    }

    final playlistBlobName = _readString(payload, const [
      'playlist_blob_name',
      'playlistBlobName',
    ]);
    if (playlistBlobName.isNotEmpty) {
      return true;
    }

    final hlsPrefix = _readString(payload, const ['hls_prefix', 'hlsPrefix']);
    if (hlsPrefix.isNotEmpty) {
      return true;
    }

    final status = _readString(payload, const ['status']).toUpperCase();
    return status == 'COMPLETED';
  }

  String? _resolveRelativeApiUrl(String relativePath) {
    final normalizedRelativePath = relativePath.trim();
    if (normalizedRelativePath.isEmpty ||
        !normalizedRelativePath.startsWith('/')) {
      return null;
    }

    try {
      final apiBaseUri = Uri.tryParse(Environment.instance.apiBaseUrl);
      if (apiBaseUri == null || apiBaseUri.host.isEmpty) {
        return null;
      }
      return apiBaseUri
          .resolveUri(Uri.parse(normalizedRelativePath))
          .toString();
    } catch (_) {
      return null;
    }
  }

  String? _buildPlaylistApiUrl({
    required String containerName,
    required String fileId,
  }) {
    try {
      final apiBaseUri = Uri.tryParse(Environment.instance.apiBaseUrl);
      if (apiBaseUri == null || apiBaseUri.host.isEmpty) {
        return null;
      }

      final basePathSegments =
          apiBaseUri.pathSegments
              .where((segment) => segment.trim().isNotEmpty)
              .toList();

      final playlistUri = apiBaseUri.replace(
        pathSegments: <String>[
          ...basePathSegments,
          'multimedia',
          'hls',
          'playlist.m3u8',
        ],
        queryParameters: {'container_name': containerName, 'file_id': fileId},
      );
      return playlistUri.toString();
    } catch (_) {
      return null;
    }
  }

  _CachedPlaybackState? _readCachedState(String cacheKey) {
    final cached = _hlsPlaybackUrlCache[cacheKey];
    if (cached == null) {
      return null;
    }
    if (now().isAfter(cached.expiresAt)) {
      _hlsPlaybackUrlCache.remove(cacheKey);
      return null;
    }
    return cached;
  }

  VideoPlaybackState? _readNotReadyState(String cacheKey) {
    final cached = _notReadyStates[cacheKey];
    if (cached == null) {
      return null;
    }
    // A clock moved backwards (negative age) counts as expired.
    final age = now().difference(cached.at);
    if (age >= Duration.zero && age < cached.keepFor) {
      return cached.state;
    }
    _notReadyStates.remove(cacheKey);
    return null;
  }

  static bool _isDirectUrl(String value) {
    return value.startsWith('http://') || value.startsWith('https://');
  }

  static bool _looksLikeHlsUrl(String value) {
    final normalized = value.trim().toLowerCase();
    return normalized.contains('.m3u8');
  }

  static String _readString(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value == null) {
        continue;
      }

      final normalized = value.toString().trim();
      if (normalized.isNotEmpty && normalized.toLowerCase() != 'null') {
        return normalized;
      }
    }
    return '';
  }

  static bool _readBool(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is bool) {
        return value;
      }
      if (value == null) {
        continue;
      }

      final normalized = value.toString().trim().toLowerCase();
      if (normalized == 'true') return true;
      if (normalized == 'false') return false;
    }
    return false;
  }

  static int _readInt(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is int) {
        return value;
      }
      if (value == null) {
        continue;
      }

      final parsed = int.tryParse(value.toString().trim());
      if (parsed != null) {
        return parsed;
      }
    }
    return 0;
  }

  static Map<String, dynamic> _responseAsMap(dynamic rawData) {
    if (rawData is Map<String, dynamic>) {
      return rawData;
    }

    if (rawData is Map) {
      return rawData.map((key, value) => MapEntry(key.toString(), value));
    }

    if (rawData is String) {
      final trimmed = rawData.trim();
      if (trimmed.isEmpty) {
        return <String, dynamic>{};
      }

      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        if (decoded is Map) {
          return decoded.map((key, value) => MapEntry(key.toString(), value));
        }
      } catch (_) {
        return <String, dynamic>{};
      }
    }

    return <String, dynamic>{};
  }
}

typedef _NotReadyState = ({
  VideoPlaybackState state,
  DateTime at,
  Duration keepFor,
});

class _CachedPlaybackState {
  final String playbackUrl;
  final String previewUrl;
  final DateTime expiresAt;

  const _CachedPlaybackState({
    required this.playbackUrl,
    required this.previewUrl,
    required this.expiresAt,
  });
}
