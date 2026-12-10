import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/feed_video_controller_cache.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart'
    as platform;

class _VideoPlatform extends platform.VideoPlayerPlatform {
  int creations = 0;
  final Set<int> disposed = {};
  final Map<int, StreamController<platform.VideoEvent>> events = {};

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(platform.VideoCreationOptions options) async {
    final id = ++creations;
    // Closed in dispose(playerId).
    // ignore: close_sinks
    final stream = StreamController<platform.VideoEvent>();
    stream.onListen =
        () => stream.add(
          platform.VideoEvent(
            eventType: platform.VideoEventType.initialized,
            duration: const Duration(minutes: 1),
            size: const Size(1280, 720),
          ),
        );
    events[id] = stream;
    return id;
  }

  @override
  Stream<platform.VideoEvent> videoEventsFor(int playerId) =>
      events[playerId]!.stream;
  @override
  Future<void> dispose(int playerId) async {
    disposed.add(playerId);
    unawaited(events.remove(playerId)?.close());
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Widget buildViewWithOptions(platform.VideoViewOptions options) =>
      const SizedBox();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _VideoPlatform videoPlatform;
  late platform.VideoPlayerPlatform previousPlatform;
  late DateTime clock;

  setUp(() {
    previousPlatform = platform.VideoPlayerPlatform.instance;
    videoPlatform = _VideoPlatform();
    platform.VideoPlayerPlatform.instance = videoPlatform;
    clock = DateTime(2026, 1, 1);
    FeedVideoControllerCache.now = () => clock;
  });
  tearDown(() async {
    FeedVideoControllerCache.clear();
    await pumpEventQueue();
    FeedVideoControllerCache.now = DateTime.now;
    platform.VideoPlayerPlatform.instance = previousPlatform;
  });

  // playerId resets once a controller is disposed, so remember it up front.
  final ids = Expando<int>();

  Future<VideoPlayerController> initialized(String name) async {
    final controller = VideoPlayerController.networkUrl(
      Uri.parse('https://cdn.example.com/$name/index.m3u8'),
    );
    await controller.initialize();
    ids[controller] = controller.playerId;
    return controller;
  }

  int idOf(VideoPlayerController controller) => ids[controller]!;

  test(
    'a stored controller is handed back once without reinitializing',
    () async {
      final controller = await initialized('a');
      FeedVideoControllerCache.store('user/a', controller);
      expect(FeedVideoControllerCache.take('user/a'), same(controller));
      expect(FeedVideoControllerCache.take('user/a'), isNull);
      expect(videoPlatform.creations, 1);
      expect(videoPlatform.disposed, isEmpty);
    },
  );

  test(
    'keeps at most three visited controllers and disposes the oldest',
    () async {
      final controllers = [
        for (var i = 0; i < 4; i++) await initialized('v$i'),
      ];
      for (var i = 0; i < 4; i++) {
        FeedVideoControllerCache.store('user/v$i', controllers[i]);
      }
      expect(FeedVideoControllerCache.length, 3);
      await pumpEventQueue();
      expect(videoPlatform.disposed, {idOf(controllers[0])});
      expect(FeedVideoControllerCache.take('user/v0'), isNull);
      expect(FeedVideoControllerCache.take('user/v3'), same(controllers[3]));
    },
  );

  test('re-storing a taken controller refreshes its recency', () async {
    final controllers = [for (var i = 0; i < 3; i++) await initialized('r$i')];
    for (var i = 0; i < 3; i++) {
      FeedVideoControllerCache.store('user/r$i', controllers[i]);
    }
    final first = FeedVideoControllerCache.take('user/r0')!;
    FeedVideoControllerCache.store('user/r0', first);
    final extra = await initialized('r3');
    FeedVideoControllerCache.store('user/r3', extra);
    await pumpEventQueue();
    expect(videoPlatform.disposed, {idOf(controllers[1])});
    expect(FeedVideoControllerCache.take('user/r0'), same(first));
  });

  test('storing the same controller twice does not dispose it', () async {
    final controller = await initialized('same');
    FeedVideoControllerCache.store('user/same', controller);
    FeedVideoControllerCache.store('user/same', controller);
    await pumpEventQueue();
    expect(videoPlatform.disposed, isEmpty);
    expect(FeedVideoControllerCache.length, 1);
  });

  test(
    'warmed controllers have their own budget and cannot evict visited ones',
    () async {
      final visited = [for (var i = 0; i < 3; i++) await initialized('s$i')];
      for (var i = 0; i < 3; i++) {
        FeedVideoControllerCache.store('user/s$i', visited[i]);
      }
      final warmed = [for (var i = 0; i < 3; i++) await initialized('w$i')];
      for (var i = 0; i < 3; i++) {
        FeedVideoControllerCache.store('user/w$i', warmed[i], prewarmed: true);
      }
      // 3 visited + 2 warmed = 5 paused players (the next two videos stay ready).
      expect(FeedVideoControllerCache.length, 5);
      await pumpEventQueue();
      expect(videoPlatform.disposed, {idOf(warmed[0])});
      for (var i = 0; i < 3; i++) {
        expect(FeedVideoControllerCache.take('user/s$i'), same(visited[i]));
      }
    },
  );

  test('entries expire after ten minutes', () async {
    final controller = await initialized('old');
    FeedVideoControllerCache.store('user/old', controller);
    clock = clock.add(const Duration(minutes: 9, seconds: 59));
    expect(FeedVideoControllerCache.take('user/old'), same(controller));
    FeedVideoControllerCache.store('user/old', controller);
    clock = clock.add(const Duration(minutes: 10, seconds: 1));
    expect(FeedVideoControllerCache.take('user/old'), isNull);
    await pumpEventQueue();
    expect(videoPlatform.disposed, {idOf(controller)});
  });

  test('an uninitialized controller is disposed, not pooled', () async {
    final pending = VideoPlayerController.networkUrl(
      Uri.parse('https://cdn.example.com/x/index.m3u8'),
    );
    FeedVideoControllerCache.store('user/x', pending);

    expect(FeedVideoControllerCache.length, 0);
  });

  test(
    'a direct preview controller is pooled, so a played video is not reloaded',
    () async {
      final mp4 = VideoPlayerController.networkUrl(
        Uri.parse('https://cdn.example.com/y.mp4'),
      );
      await mp4.initialize();
      ids[mp4] = mp4.playerId;

      FeedVideoControllerCache.store('user/y', mp4);

      expect(FeedVideoControllerCache.length, 1);
      expect(FeedVideoControllerCache.contains('user/y'), isTrue);
      expect(FeedVideoControllerCache.take('user/y'), same(mp4));
      await pumpEventQueue();
      expect(videoPlatform.disposed, isNot(contains(idOf(mp4))));
    },
  );

  test('memory pressure releases every parked controller', () async {
    final a = await initialized('m1');
    final b = await initialized('m2');
    FeedVideoControllerCache.store('user/m1', a);
    FeedVideoControllerCache.store('user/m2', b);
    expect(FeedVideoControllerCache.length, 2);

    WidgetsBinding.instance.handleMemoryPressure();

    expect(FeedVideoControllerCache.length, 0);
    await pumpEventQueue();
    expect(videoPlatform.disposed, {idOf(a), idOf(b)});
  });

  test('clear disposes every parked controller', () async {
    final a = await initialized('c1');
    final b = await initialized('c2');
    FeedVideoControllerCache.store('user/c1', a);
    FeedVideoControllerCache.store('user/c2', b, prewarmed: true);
    FeedVideoControllerCache.clear();
    expect(FeedVideoControllerCache.length, 0);
    await pumpEventQueue();
    expect(videoPlatform.disposed, {idOf(a), idOf(b)});
  });

  test('a warm-up that finishes after clear is disposed, not parked', () async {
    final warmup = FeedVideoControllerCache.prewarm(
      key: 'user/late',
      videoUrl: 'https://cdn.example.com/late/index.m3u8',
    );
    FeedVideoControllerCache.clear();
    await warmup;
    expect(FeedVideoControllerCache.length, 0);
    expect(videoPlatform.creations, 1);
    await pumpEventQueue();
    expect(videoPlatform.disposed, {1});
  });

  test('prewarm parks an initialized HLS controller for later take', () async {
    await FeedVideoControllerCache.prewarm(
      key: 'user/next',
      videoUrl: 'https://cdn.example.com/next/index.m3u8',
    );
    final controller = FeedVideoControllerCache.take('user/next');
    expect(controller, isNotNull);
    expect(controller!.value.isInitialized, isTrue);
    expect(videoPlatform.creations, 1);
  });
}
