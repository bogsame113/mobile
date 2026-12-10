import 'dart:async';
import 'dart:ui' as ui;
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/shared/media/feed_video_aspect_cache.dart';
import 'package:veryfyd/shared/media/feed_video_controller_cache.dart';
import 'package:veryfyd/shared/media/feed_video_focus.dart';
import 'package:veryfyd/shared/widgets/facebook_style_media_container.dart';
import 'package:veryfyd/shared/widgets/video_poster.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart'
    as platform;
import 'package:visibility_detector/visibility_detector.dart';

class _ApiClient extends Mock implements ApiClient {}

class _VideoPlatform extends platform.VideoPlayerPlatform {
  int creations = 0;
  final Set<int> disposed = {};
  final Map<int, StreamController<platform.VideoEvent>> events = {};
  bool autoInitialize = true;
  final Set<int> played = {};
  Size videoSize = const Size(1280, 720);
  void finishInitialization(int id) {
    events[id]!.add(
      platform.VideoEvent(
        eventType: platform.VideoEventType.initialized,
        duration: const Duration(minutes: 1),
        size: videoSize,
      ),
    );
  }

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(platform.VideoCreationOptions options) async {
    final id = ++creations;
    // Player event streams are closed in dispose(playerId).
    // ignore: close_sinks
    final stream = StreamController<platform.VideoEvent>();
    stream.onListen = () {
      if (autoInitialize) finishInitialization(id);
    };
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
  Future<void> play(int playerId) async {
    played.add(playerId);
  }

  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Widget buildViewWithOptions(platform.VideoViewOptions options) =>
      const ColoredBox(color: Colors.blue);
}

void main() {
  late _VideoPlatform videoPlatform;
  late platform.VideoPlayerPlatform previousPlatform;
  late _ApiClient apiClient;
  setUp(() {
    apiClient = _ApiClient();
    GetIt.instance.registerSingleton<ApiClient>(apiClient);
    previousPlatform = platform.VideoPlayerPlatform.instance;
    videoPlatform = _VideoPlatform();
    platform.VideoPlayerPlatform.instance = videoPlatform;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    FeedVideoFocus.instance.reset();
    FeedVideoAspectCache.clear();
  });
  tearDown(() async {
    platform.VideoPlayerPlatform.instance = previousPlatform;
    await GetIt.instance.reset();
  });

  void visibility(WidgetTester tester, double fraction, {int index = 0}) {
    final detector = tester.widget<VisibilityDetector>(
      find.byType(VisibilityDetector, skipOffstage: false).at(index),
    );
    detector.onVisibilityChanged!(
      VisibilityInfo(
        key: detector.key!,
        size: const Size(400, 400),
        visibleBounds: Rect.fromLTWH(0, 0, 400, 400 * fraction),
      ),
    );
  }

  for (final size in [const Size(1280, 720), const Size(720, 1280)]) {
    testWidgets('whole feed video and poster preserve $size', (tester) async {
      videoPlatform.videoSize = size;
      const url = 'https://cdn.example.com/whole/index.m3u8';
      final controller = VideoPlayerController.networkUrl(Uri.parse(url));
      final ready = controller.initialize();
      await tester.pump();
      await ready;
      FeedVideoControllerCache.store('user/$url', controller);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: 320,
                child: FacebookStyleMediaContainer(
                  imageFileIds: [url],
                  mediaHeight: 400,
                  showWholeMedia: true,
                  padding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      visibility(tester, 1);
      await tester.pump();
      await tester.pump(); // Apply the decoded video's proportions.
      final player = find.byType(VideoPlayer);
      final fitted = find.ancestor(
        of: player,
        matching: find.byType(FittedBox),
      );
      expect(tester.widget<FittedBox>(fitted).fit, BoxFit.contain);
      expect(
        tester.getSize(player).aspectRatio,
        closeTo(size.aspectRatio, 0.0001),
      );
      final frame = tester.getSize(fitted);
      expect(frame.aspectRatio, closeTo(size.aspectRatio, 0.0001));
      expect(find.byType(VideoPoster), findsOneWidget);
      expect(
        tester.widget<VideoPoster>(find.byType(VideoPoster)).fit,
        BoxFit.contain,
      );
      await tester.pumpWidget(const SizedBox());
      unawaited(FeedVideoControllerCache.take('user/$url')?.dispose());
      await tester.pump();
    });
  }

  String imageDescriptor(String url, double aspect) => jsonEncode({
    'file_id': url,
    'type': 'image',
    'metadata': {
      'dimensions': {'aspect_ratio': aspect},
    },
  });

  testWidgets(
    'a video taller than the scroll viewport can autoplay and pause',
    (tester) async {
      videoPlatform.videoSize = const Size(320, 1280);
      const url = 'https://cdn.example.com/tall/index.m3u8';
      final controller = VideoPlayerController.networkUrl(Uri.parse(url));
      final ready = controller.initialize();
      await tester.pump();
      await ready;
      FeedVideoControllerCache.store('user/$url', controller);
      final descriptor = jsonEncode({
        'file_id': url,
        'type': 'video',
        'width': 320,
        'height': 1280,
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: 320,
                height: 300,
                child: SingleChildScrollView(
                  child: FacebookStyleMediaContainer(
                    imageFileIds: [descriptor],
                    showWholeMedia: true,
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final detector = tester.widget<VisibilityDetector>(
        find.byType(VisibilityDetector),
      );
      void report(double visibleHeight) => detector.onVisibilityChanged!(
        VisibilityInfo(
          key: detector.key!,
          size: const Size(320, 1280),
          visibleBounds: Rect.fromLTWH(0, 0, 320, visibleHeight),
        ),
      );
      report(
        250,
      ); // Less than 20% of the video, but most of its 300px viewport.
      await tester.pump();
      expect(find.byType(VideoPlayer), findsOneWidget);
      expect(controller.value.isPlaying, isTrue);
      report(50);
      await tester.pump();
      expect(controller.value.isPlaying, isFalse);
      await tester.pumpWidget(const SizedBox());
      unawaited(FeedVideoControllerCache.take('user/$url')?.dispose());
      await tester.pump();
    },
  );

  testWidgets(
    'whole media carousel resizes to each selected image without bars',
    (tester) async {
      final first = imageDescriptor('https://cdn.example.com/wide.jpg', 16 / 9);
      final second = imageDescriptor(
        'https://cdn.example.com/tall.jpg',
        9 / 16,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: 320,
                child: FacebookStyleMediaContainer(
                  imageFileIds: [first, second],
                  showWholeMedia: true,
                  padding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.getSize(find.byType(PageView)), const Size(320, 180));
      await tester.drag(find.byType(PageView), const Offset(-320, 0));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(PageView)).height,
        closeTo(320 * 16 / 9, 0.001),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('image dimensions discovered by decoding resize a single frame', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: 320,
              child: FacebookStyleMediaContainer(
                imageFileIds: ['https://cdn.example.com/unknown.jpg'],
                showWholeMedia: true,
                padding: EdgeInsets.zero,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final cached = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    // Use the widget's real decoded-image path with an in-memory 1x1 PNG.
    final provider = MemoryImage(
      Uint8List.fromList(
        base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=',
        ),
      ),
    );
    final element = tester.element(find.byType(CachedNetworkImage));
    final decodedWidget = cached.imageBuilder!(element, provider);
    // Mount alongside the feed; its callback still updates the owning frame.
    final overlay = OverlayEntry(
      builder:
          (_) => Positioned(
            left: 0,
            top: 0,
            width: 1,
            height: 1,
            child: decodedWidget,
          ),
    );
    Overlay.of(element).insert(overlay);
    await tester.pump();
    await tester.runAsync(() async => precacheImage(provider, element));
    await tester.pump();
    await tester.pump();
    expect(
      tester.getSize(find.byType(CachedNetworkImage)),
      const Size(320, 320),
    );
    overlay.remove();
    overlay.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  for (final whole in [true, false]) {
    testWidgets('feed image honors showWholeMedia=$whole in a carousel', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FacebookStyleMediaContainer(
              imageFileIds: const [
                'https://cdn.example.com/first.jpg',
                'https://cdn.example.com/second.jpg',
              ],
              showWholeMedia: whole,
            ),
          ),
        ),
      );
      await tester.pump();
      for (final image in tester.widgetList<CachedNetworkImage>(
        find.byType(CachedNetworkImage),
      )) {
        expect(image.fit, whole ? BoxFit.contain : BoxFit.cover);
      }
      expect(find.byType(CachedNetworkImage), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'covered feed video keeps its controller and resumes without reinitializing',
    (tester) async {
      const url = 'https://cdn.example.com/return/index.m3u8';
      final controller = VideoPlayerController.networkUrl(Uri.parse(url));
      final ready = controller.initialize();
      await tester.pump();
      await ready;
      FeedVideoControllerCache.store('user/$url', controller);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(
            body: FacebookStyleMediaContainer(
              imageFileIds: [url],
              mediaHeight: 400,
            ),
          ),
        ),
      );
      await tester.pump();
      visibility(tester, 1);
      await tester.pump();
      expect(
        tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller,
        same(controller),
      );

      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Fullscreen')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      visibility(tester, 0);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(VideoPlayer, skipOffstage: false), findsOneWidget);
      expect(videoPlatform.disposed, isEmpty);

      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      visibility(tester, 1);
      await tester.pump();
      expect(
        tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller,
        same(controller),
      );
      expect(videoPlatform.creations, 1);
      expect(controller.value.isPlaying, isTrue);
      await tester.pumpWidget(const SizedBox());
      final cached = FeedVideoControllerCache.take('user/$url');
      unawaited(cached?.dispose());
      await tester.pump();
    },
  );

  testWidgets(
    'scrolling a video offscreen on the current route releases its surface',
    (tester) async {
      const url = 'https://cdn.example.com/offscreen/index.m3u8';
      final controller = VideoPlayerController.networkUrl(Uri.parse(url));
      final ready = controller.initialize();
      await tester.pump();
      await ready;
      FeedVideoControllerCache.store('user/$url', controller);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: FacebookStyleMediaContainer(
              imageFileIds: [url],
              mediaHeight: 400,
            ),
          ),
        ),
      );
      await tester.pump();
      visibility(tester, 1);
      await tester.pump();
      visibility(tester, 0);
      expect(controller.value.isPlaying, isFalse);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(VideoPlayer), findsNothing);
      await tester.pumpWidget(const SizedBox());
      unawaited(FeedVideoControllerCache.take('user/$url')?.dispose());
      await tester.pump();
    },
  );

  testWidgets(
    'video scrolled out of the list and back is adopted without a new player',
    (tester) async {
      const url = 'https://cdn.example.com/roundtrip/index.m3u8';
      final controller = VideoPlayerController.networkUrl(Uri.parse(url));
      final ready = controller.initialize();
      await tester.pump();
      await ready;
      FeedVideoControllerCache.store('user/$url', controller);
      Widget feed({required bool mounted}) => MaterialApp(
        home: Scaffold(
          body:
              mounted
                  ? const FacebookStyleMediaContainer(
                    imageFileIds: [url],
                    mediaHeight: 400,
                  )
                  : const SizedBox(),
        ),
      );

      await tester.pumpWidget(feed(mounted: true));
      await tester.pump();
      visibility(tester, 1);
      await tester.pump();
      expect(
        tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller,
        same(controller),
      );

      // The list item leaves the tree: the controller is parked, not disposed.
      await tester.pumpWidget(feed(mounted: false));
      await tester.pump();
      expect(videoPlatform.disposed, isEmpty);
      expect(controller.value.isPlaying, isFalse);

      await tester.pumpWidget(feed(mounted: true));
      await tester.pump();
      visibility(tester, 1);
      await tester.pump();
      expect(
        tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller,
        same(controller),
      );
      expect(videoPlatform.creations, 1);
      expect(videoPlatform.disposed, isEmpty);
      expect(controller.value.isPlaying, isTrue);
      await tester.pumpWidget(const SizedBox());
      FeedVideoControllerCache.clear();
      await tester.pump();
    },
  );

  testWidgets('original and shared copies of a video play one at a time', (
    tester,
  ) async {
    const url = 'https://cdn.example.com/shared/index.m3u8';
    final original = VideoPlayerController.networkUrl(Uri.parse(url));
    final shared = VideoPlayerController.networkUrl(Uri.parse(url));
    final initialized = Future.wait([
      original.initialize(),
      shared.initialize(),
    ]);
    await tester.pump();
    await initialized;
    FeedVideoControllerCache.store('user/$url', original);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    late StateSetter rebuild;
    var showShared = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return SingleChildScrollView(
                controller: scroll,
                child: Column(
                  children: [
                    const FacebookStyleMediaContainer(
                      key: ValueKey('original'),
                      imageFileIds: [url],
                      mediaHeight: 200,
                    ),
                    if (showShared)
                      const FacebookStyleMediaContainer(
                        key: ValueKey('shared'),
                        imageFileIds: [url],
                        mediaHeight: 200,
                        autoplayVisibilityThreshold: 0.12,
                      ),
                    const SizedBox(height: 1000),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    visibility(tester, 1);
    await tester.pump();
    FeedVideoControllerCache.store('user/$url', shared);
    rebuild(() {
      showShared = true;
    });
    await tester.pump();
    await tester.pump();
    visibility(tester, 1, index: 1);
    await tester.pump();
    final detectors =
        tester
            .widgetList<VisibilityDetector>(find.byType(VisibilityDetector))
            .toList();
    expect(detectors[0].key, isNot(detectors[1].key));
    // Both are fully visible; only one plays, and on a tie the one that is
    // already playing keeps focus.
    expect(original.value.isPlaying, isTrue);
    expect(shared.value.isPlaying, isFalse);
    visibility(tester, 0, index: 1);
    expect(shared.value.isPlaying, isFalse);
    expect(original.value.isPlaying, isTrue);
    visibility(tester, 1, index: 1);
    await tester.pump();
    expect(original.value.isPlaying, isTrue);
    expect(shared.value.isPlaying, isFalse);
    scroll.jumpTo(500);
    await tester.pump();
    expect(original.value.isPlaying, isFalse);
    expect(shared.value.isPlaying, isFalse);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpWidget(const SizedBox());
    unawaited(FeedVideoControllerCache.take('user/$url')?.dispose());
    await tester.pump();
  });

  testWidgets(
    'video finishing initialization after scrolling away stays paused',
    (tester) async {
      videoPlatform.autoInitialize = false;
      when(() => apiClient.post(any(), data: any(named: 'data'))).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(
            path: '/multimedia/video-playback-state',
          ),
          statusCode: 200,
          data: {
            'status': 'processing',
            'preview_url': 'https://cdn.example.com/late.mp4',
            'should_poll': false,
          },
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: FacebookStyleMediaContainer(
              imageFileIds: ['late.mp4'],
              mediaHeight: 200,
              autoplayVisibilityThreshold: 0.12,
            ),
          ),
        ),
      );
      await tester.pump();
      visibility(tester, 1);
      await tester.pump();
      // A player is only created once the card has stayed visible briefly.
      expect(videoPlatform.creations, 0);
      await tester.pump(const Duration(milliseconds: 200));
      expect(videoPlatform.creations, 1);
      visibility(tester, 0);
      videoPlatform.finishInitialization(1);
      await tester.pump();
      final controller =
          tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller;
      expect(controller.value.isPlaying, isFalse);
      expect(videoPlatform.played, isEmpty);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets('only the most visible of two videos plays', (tester) async {
    const urlA = 'https://cdn.example.com/focus-a/index.m3u8';
    const urlB = 'https://cdn.example.com/focus-b/index.m3u8';
    final a = VideoPlayerController.networkUrl(Uri.parse(urlA));
    final b = VideoPlayerController.networkUrl(Uri.parse(urlB));
    final initialized = Future.wait([a.initialize(), b.initialize()]);
    await tester.pump();
    await initialized;
    FeedVideoControllerCache.store('user/$urlA', a);
    FeedVideoControllerCache.store('user/$urlB', b);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                FacebookStyleMediaContainer(
                  imageFileIds: [urlA],
                  mediaHeight: 200,
                ),
                FacebookStyleMediaContainer(
                  imageFileIds: [urlB],
                  mediaHeight: 200,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // A is well visible, B only just crosses the autoplay threshold.
    visibility(tester, 0.9, index: 0);
    await tester.pump();
    visibility(tester, 0.7, index: 1);
    await tester.pump();
    expect(a.value.isPlaying, isTrue);
    expect(b.value.isPlaying, isFalse);

    // B becomes the most visible: it takes over and A pauses.
    visibility(tester, 0.4, index: 0);
    visibility(tester, 0.95, index: 1);
    await tester.pump();
    expect(b.value.isPlaying, isTrue);
    expect(a.value.isPlaying, isFalse);

    // A video that is only slightly visible never steals focus.
    visibility(tester, 0.62, index: 0);
    await tester.pump();
    expect(b.value.isPlaying, isTrue);
    expect(a.value.isPlaying, isFalse);

    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpWidget(const SizedBox());
    unawaited(FeedVideoControllerCache.take('user/$urlA')?.dispose());
    unawaited(FeedVideoControllerCache.take('user/$urlB')?.dispose());
    await tester.pump();
  });

  testWidgets('a video scrolled past quickly never creates a player', (
    tester,
  ) async {
    videoPlatform.autoInitialize = false;
    when(() => apiClient.post(any(), data: any(named: 'data'))).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(
          path: '/multimedia/video-playback-state',
        ),
        statusCode: 200,
        data: {
          'status': 'processing',
          'preview_url': 'https://cdn.example.com/flung.mp4',
          'should_poll': false,
        },
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FacebookStyleMediaContainer(
            imageFileIds: ['flung.mp4'],
            mediaHeight: 200,
            autoplayVisibilityThreshold: 0.12,
          ),
        ),
      ),
    );
    await tester.pump();
    visibility(tester, 1);
    await tester.pump(const Duration(milliseconds: 60));
    visibility(tester, 0);
    await tester.pump(const Duration(milliseconds: 500));

    expect(videoPlatform.creations, 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets(
    'feed image retains its cached widget across fullscreen navigation',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(
            body: FacebookStyleMediaContainer(
              imageFileIds: ['https://cdn.example.com/photo.jpg'],
            ),
          ),
        ),
      );
      await tester.pump();
      final imageElement = tester.element(find.byType(CachedNetworkImage));
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Fullscreen')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        tester.element(find.byType(CachedNetworkImage)),
        same(imageElement),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a playing video keeps the same player view as its value ticks', (
    tester,
  ) async {
    const url = 'https://cdn.example.com/stable-view/index.m3u8';
    final controller = VideoPlayerController.networkUrl(Uri.parse(url));
    final ready = controller.initialize();
    await tester.pump();
    await ready;
    FeedVideoControllerCache.store('user/$url', controller);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FacebookStyleMediaContainer(
            imageFileIds: [url],
            mediaHeight: 400,
          ),
        ),
      ),
    );
    await tester.pump();
    visibility(tester, 1);
    await tester.pump();

    final playerState = tester.state(find.byType(VideoPlayer));
    // Every change of the controller's value (position, buffering) rebuilds the
    // surface; the player view under it must be the same one each time.
    for (final seconds in [1, 2, 3]) {
      await controller.seekTo(Duration(seconds: seconds));
      await tester.pump();
      expect(tester.state(find.byType(VideoPlayer)), same(playerState));
    }

    await tester.pumpWidget(const SizedBox());
    FeedVideoControllerCache.clear();
    await tester.pump();
  });

  testWidgets(
    'only the video waiting to play carries a loader over its poster',
    (tester) async {
      videoPlatform.autoInitialize = false;
      when(() => apiClient.post(any(), data: any(named: 'data'))).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(
            path: '/multimedia/video-playback-state',
          ),
          statusCode: 200,
          data: {
            'status': 'processing',
            'preview_url': 'https://cdn.example.com/loader.mp4',
            'should_poll': false,
          },
        ),
      );
      final loader = find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_VeryfydVideoLoader',
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: FacebookStyleMediaContainer(
              imageFileIds: ['loader.mp4'],
              mediaHeight: 200,
            ),
          ),
        ),
      );
      await tester.pump();
      // Not in focus: the poster alone, nothing is being loaded.
      expect(loader, findsNothing);

      visibility(tester, 1);
      await tester.pump(const Duration(milliseconds: 60));
      expect(loader, findsOneWidget);

      // Scrolled away before its player was created: the loader goes with it.
      visibility(tester, 0);
      await tester.pump(const Duration(milliseconds: 500));
      expect(loader, findsNothing);
      expect(videoPlatform.creations, 0);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets('a video tells its card its shape when its player is up', (
    tester,
  ) async {
    const url = 'https://cdn.example.com/shape/index.m3u8';
    final controller = VideoPlayerController.networkUrl(Uri.parse(url));
    final ready = controller.initialize();
    await tester.pump();
    await ready;
    FeedVideoControllerCache.store('user/$url', controller);
    final shapes = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FacebookStyleMediaContainer(
            imageFileIds: const [url],
            mediaHeight: 400,
            showWholeMedia: true,
            onVideoAspect: shapes.add,
          ),
        ),
      ),
    );
    await tester.pump();
    visibility(tester, 1);
    await tester.pump();

    // The test player is 1280 x 720.
    expect(shapes, [closeTo(16 / 9, 0.001)]);

    await tester.pumpWidget(const SizedBox());
    FeedVideoControllerCache.clear();
    await tester.pump();
  });

  testWidgets('a video is shown whole and keeps its block size', (
    tester,
  ) async {
    const url = 'https://cdn.example.com/whole/index.m3u8';
    final controller = VideoPlayerController.networkUrl(Uri.parse(url));
    final ready = controller.initialize();
    await tester.pump();
    await ready;
    FeedVideoControllerCache.store('user/$url', controller);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FacebookStyleMediaContainer(
            imageFileIds: [url],
            mediaHeight: 400,
            showWholeMedia: true,
          ),
        ),
      ),
    );
    await tester.pump();
    final blockBefore = tester.getSize(find.byType(ClipRRect).first);
    visibility(tester, 1);
    await tester.pump();

    final fit = tester.widget<FittedBox>(
      find.descendant(
        of: find.byType(FacebookStyleMediaContainer),
        matching: find.byType(FittedBox),
      ),
    );
    expect(fit.fit, BoxFit.contain);
    expect(tester.getSize(find.byType(ClipRRect).first), blockBefore);
    expect(blockBefore.height, 400);

    await tester.pumpWidget(const SizedBox());
    FeedVideoControllerCache.clear();
    await tester.pump();
  });

  testWidgets('a picture with no known shape is measured from the picture itself', (
    tester,
  ) async {
    const url = 'https://cdn.example.com/measured.jpg';
    FeedVideoAspectCache.clear();
    addTearDown(FeedVideoAspectCache.clear);
    final bytes = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 60, 30),
        Paint()..color = const Color(0xFF000000),
      );
      final image = await recorder.endRecording().toImage(60, 30);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    });
    final previous = feedPictureProvider;
    feedPictureProvider = (_) => MemoryImage(bytes!);
    addTearDown(() => feedPictureProvider = previous);

    final shapes = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FacebookStyleMediaContainer(
            imageFileIds: const [url],
            mediaHeight: 400,
            showWholeMedia: true,
            onVideoAspect: shapes.add,
          ),
        ),
      ),
    );
    for (var i = 0; i < 20 && shapes.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(shapes, [2.0]);
    expect(FeedVideoAspectCache.get(url), 2.0);
    expect(
      tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).fit,
      BoxFit.contain,
      reason: 'a landscape picture is shown whole once its shape is known',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a landscape picture is shown whole in the feed block, a portrait one fills it', (
    tester,
  ) async {
    const url = 'https://cdn.example.com/whole.jpg';
    FeedVideoAspectCache.clear();
    addTearDown(FeedVideoAspectCache.clear);

    Future<BoxFit> fitOf({double? aspect, bool whole = true}) async {
      FeedVideoAspectCache.clear();
      if (aspect != null) FeedVideoAspectCache.put(url, aspect);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FacebookStyleMediaContainer(
              imageFileIds: const [url],
              mediaHeight: 400,
              showWholeMedia: whole,
            ),
          ),
        ),
      );
      await tester.pump();
      return tester
          .widget<CachedNetworkImage>(find.byType(CachedNetworkImage))
          .fit!;
    }

    expect(await fitOf(aspect: 1.5), BoxFit.contain);
    expect(await fitOf(aspect: 1.0), BoxFit.contain);
    expect(await fitOf(aspect: 0.6), BoxFit.cover);
    expect(await fitOf(), BoxFit.cover, reason: 'shape not known yet');
    expect(await fitOf(aspect: 1.5, whole: false), BoxFit.cover);
    await tester.pumpWidget(const SizedBox());
  });
}
