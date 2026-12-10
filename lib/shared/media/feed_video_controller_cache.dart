import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:veryfyd/shared/media/feed_video_aspect_cache.dart';
import 'package:veryfyd/shared/media/video_init_gate.dart';
import 'package:veryfyd/shared/media/video_pool_release.dart';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:video_player/video_player.dart';

class _CachedFeedVideoController {
  final VideoPlayerController controller;
  final DateTime storedAt;
  final bool prewarmed;

  const _CachedFeedVideoController({
    required this.controller,
    required this.storedAt,
    required this.prewarmed,
  });
}

/// Bounded pool of initialized, paused feed controllers keyed by media.
///
/// Controllers scrolled out of the feed are parked here (see
/// `_FacebookStyleSingleMediaState._disposeVideo`) so scrolling back adopts
/// them instead of repeating the playlist fetch and decoder init. [take] hands
/// out exclusive ownership. Upcoming videos warmed by [prewarm] have their own
/// small budget so they cannot evict videos the user has already seen.
class FeedVideoControllerCache {
  static const int _maxEntries = 3;
  // The next two videos of the feed are kept ready (initialized and paused),
  // not only the next one: a scroll that passes one video lands on the next
  // already able to play. One more paused player than before (see the budget
  // in the cache test); the memory guard below still releases them all under
  // pressure.
  static const int _maxPrewarmedEntries = 2;
  static const Duration _maxAge = Duration(minutes: 10);
  static final LinkedHashMap<String, _CachedFeedVideoController> _entries =
      LinkedHashMap<String, _CachedFeedVideoController>();
  static final Map<String, Future<void>> _inFlightWarmups =
      <String, Future<void>>{};
  static int _generation = 0;

  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  @visibleForTesting
  static int get length => _entries.length;

  /// Disposes every parked controller (logout / account switch) and discards
  /// warm-ups that are still initializing.
  static void clear() {
    _generation++;
    _inFlightWarmups.clear();
    final controllers = _entries.values
        .map((entry) => entry.controller)
        .toList(growable: false);
    _entries.clear();
    controllers.forEach(_disposeQuietly);
  }

  /// Whether a parked controller is available for [key] (it is not removed).
  static bool contains(String key) {
    _evictExpiredEntries();
    return _entries.containsKey(key);
  }

  static VideoPlayerController? take(String key) {
    _evictExpiredEntries();
    final cached = _entries.remove(key);
    if (cached == null) return null;
    if (!_isReusable(cached.controller)) {
      _disposeQuietly(cached.controller);
      return null;
    }
    return cached.controller;
  }

  static void store(
    String key,
    VideoPlayerController controller, {
    bool prewarmed = false,
  }) {
    // Any initialized source is worth keeping, HLS or the direct preview that
    // plays while HLS is still being prepared; otherwise a video that was
    // already played would load again on the next visit.
    if (!_isReusable(controller)) {
      _disposeQuietly(controller);
      return;
    }
    _PoolMemoryGuard.ensureRegistered();

    _evictExpiredEntries();
    final previous = _entries.remove(key)?.controller;
    if (!identical(previous, controller)) _disposeQuietly(previous);
    _entries[key] = _CachedFeedVideoController(
      controller: controller,
      storedAt: now(),
      prewarmed: prewarmed,
    );
    _trimOverflow();
  }

  static Future<void> prewarm({
    required String key,
    required String videoUrl,
    bool mixWithOthers = true,
  }) async {
    if (key.trim().isEmpty ||
        videoUrl.trim().isEmpty ||
        !VideoStreamSupport.isHlsReference(videoUrl)) {
      return;
    }
    _evictExpiredEntries();
    if (_entries.containsKey(key)) return;

    final existingWarmup = _inFlightWarmups[key];
    if (existingWarmup != null) {
      await existingWarmup;
      return;
    }

    final videoUri = VideoStreamSupport.tryParsePlayableVideoUri(videoUrl);
    if (videoUri == null) return;

    final warmup = _prewarmInternal(
      key,
      videoUri,
      mixWithOthers: mixWithOthers,
      generation: _generation,
    );
    _inFlightWarmups[key] = warmup;

    try {
      await warmup;
    } finally {
      // A clear() can start a new generation for the same key while this old
      // warm-up is still finishing. Only remove the future we registered.
      if (identical(_inFlightWarmups[key], warmup)) {
        _inFlightWarmups.remove(key);
      }
    }
  }

  static Future<void> _prewarmInternal(
    String key,
    Uri videoUri, {
    required bool mixWithOthers,
    required int generation,
  }) async {
    try {
      // Warm-ups queue behind visible playback; one that went stale while it
      // waited (logout, account switch) never creates a player.
      final controller = await VideoInitGate.runWarmup(
        () => VideoStreamSupport.createAndInitializeNetworkController(
          videoUri,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: mixWithOthers),
        ),
        shouldRun: () => generation == _generation,
      );
      if (controller == null) return;

      controller
        ..setLooping(false)
        ..setVolume(0)
        ..pause();

      // Its shape is known now: the post block can be that shape before the
      // card is built. The key is 'container/mediaId'.
      final size = controller.value.size;
      final slash = key.indexOf('/');
      if (slash >= 0 && size.width > 0 && size.height > 0) {
        FeedVideoAspectCache.put(
          key.substring(slash + 1),
          size.width / size.height,
        );
      }

      if (generation != _generation) {
        _disposeQuietly(controller);
        return;
      }
      store(key, controller, prewarmed: true);
    } catch (_) {
      // Best-effort only. Visible playback should still proceed normally.
    }
  }

  static void _trimOverflow() {
    for (final prewarmed in const [true, false]) {
      final keys = _entries.entries
          .where((entry) => entry.value.prewarmed == prewarmed)
          .map((entry) => entry.key)
          .toList(growable: false);
      final limit = prewarmed ? _maxPrewarmedEntries : _maxEntries;
      for (var i = 0; i < keys.length - limit; i++) {
        _disposeQuietly(_entries.remove(keys[i])?.controller);
      }
    }
  }

  static void _evictExpiredEntries() {
    final current = now();
    final expiredKeys = _entries.entries
        .where((entry) => current.difference(entry.value.storedAt) > _maxAge)
        .map((entry) => entry.key)
        .toList(growable: false);

    for (final key in expiredKeys) {
      _disposeQuietly(_entries.remove(key)?.controller);
    }
  }

  /// Initialized and not in an error state: a player the system has
  /// reclaimed (for example after a long time in the background) is dropped
  /// instead of being handed out.
  static bool _isReusable(VideoPlayerController controller) {
    try {
      final value = controller.value;
      return value.isInitialized && !value.hasError;
    } catch (_) {
      return false;
    }
  }

  static void _disposeQuietly(VideoPlayerController? controller) {
    if (controller == null) return;
    try {
      controller.pause();
    } catch (_) {}
    try {
      controller.dispose();
    } catch (_) {}
  }
}

/// Gives parked players back when the system is short of memory.
///
/// Every parked player keeps a native decoder and its buffers alive. Under
/// memory pressure, or when the app is going away, they are released rather
/// than risk the system killing the app; the next visit simply loads again.
class _PoolMemoryGuard with WidgetsBindingObserver {
  _PoolMemoryGuard._();

  static final _PoolMemoryGuard _instance = _PoolMemoryGuard._();
  static bool _registered = false;

  static void ensureRegistered() {
    VideoPoolRelease.register(FeedVideoControllerCache.clear);
    if (_registered) return;
    try {
      WidgetsBinding.instance.addObserver(_instance);
      _registered = true;
    } catch (_) {
      // No binding yet (very early start, some tests): try again next time.
    }
  }

  @override
  void didHaveMemoryPressure() {
    FeedVideoControllerCache.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      FeedVideoControllerCache.clear();
    }
  }
}
