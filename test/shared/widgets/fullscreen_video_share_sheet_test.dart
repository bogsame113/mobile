import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/data/models/auth_models.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/repositories/comment_repository.dart';
import 'package:veryfyd/features/notification/bloc/notification_bloc.dart';
import 'package:veryfyd/features/notification/bloc/notification_event.dart';
import 'package:veryfyd/features/notification/bloc/notification_state.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/media/feed_video_focus.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';
import 'package:veryfyd/shared/widgets/fullscreen_video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart'
    as platform;
import 'package:mocktail/mocktail.dart';

class _MockCommentRepository extends Mock implements CommentRepository {}

class _MockNotificationBloc
    extends MockBloc<NotificationEvent, NotificationState>
    implements NotificationBloc {}

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState>
    implements AuthBloc {}

/// Records every POST and answers every request with an empty 200.
class _RecordingApiClient extends ApiClient {
  _RecordingApiClient() : super(baseUrl: 'http://127.0.0.1:9/v1');

  final List<({String path, dynamic data})> posts = [];

  Response<dynamic> _ok(String path) => Response<dynamic>(
    requestOptions: RequestOptions(path: path),
    statusCode: 200,
    data: const <String, dynamic>{},
  );

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async => _ok(path);

  @override
  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    posts.add((path: path, data: data));
    return _ok(path);
  }
}

class _VideoPlatform extends platform.VideoPlayerPlatform {
  final Map<int, StreamController<platform.VideoEvent>> events = {};
  int creations = 0;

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
      const ColoredBox(color: Colors.blue);
}

void main() {
  late _RecordingApiClient api;
  late platform.VideoPlayerPlatform previousPlatform;

  List<String?> shareTypes() =>
      api.posts
          .where((p) => p.path.contains('/share-events'))
          .map((p) => (p.data as Map)['shareType'] as String?)
          .toList();

  // PostRepository's static cache starts a periodic cleanup timer when first
  // touched; create it here, outside a test's fake clock, so no test owns it.
  setUpAll(() async {
    try {
      await PostRepository(
        apiClient: _RecordingApiClient(),
      ).getPopularPostsPaginated(1, 1);
    } catch (_) {}
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = _RecordingApiClient();
    GetIt.instance.registerSingleton<ApiClient>(api);
    GetIt.instance.registerLazySingleton<ImageRepository>(
      () => ImageRepository(),
    );
    previousPlatform = platform.VideoPlayerPlatform.instance;
    platform.VideoPlayerPlatform.instance = _VideoPlatform();
    FeedVideoFocus.instance.reset();
  });

  tearDown(() async {
    platform.VideoPlayerPlatform.instance = previousPlatform;
    await GetIt.instance.reset();
  });

  /// Mounts the fullscreen player for a viewer who may share and opens the
  /// share sheet from the action rail.
  Future<void> openShareSheet(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final authBloc = _MockAuthBloc();
    when(() => authBloc.state).thenReturn(
      const AuthAuthenticatedState(
        capabilities: AuthCapabilities(canLikeAndShare: true),
      ),
    );
    final reactionBloc = ReactionBloc(
      reactionRepository: ReactionRepository(apiClient: api),
    );
    addTearDown(reactionBloc.close);
    final commentBloc = CommentBloc(
      commentRepository: _MockCommentRepository(),
    );
    addTearDown(commentBloc.close);
    final notificationBloc = _MockNotificationBloc();
    whenListen(
      notificationBloc,
      const Stream<NotificationState>.empty(),
      initialState: NotificationInitialState(),
    );
    final users =
        UserProvider()..setUser(
          UserFullProfile(
            id: 'viewer-1',
            workplaces: [],
            educationalBackgrounds: [],
            contactInformations: [],
          ),
        );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeService>.value(
            value: ThemeService.instance,
          ),
          ChangeNotifierProvider<UserProvider>.value(value: users),
        ],
        child: MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: authBloc),
            BlocProvider<ReactionBloc>.value(value: reactionBloc),
            BlocProvider<CommentBloc>.value(value: commentBloc),
            BlocProvider<NotificationBloc>.value(value: notificationBloc),
          ],
          child: const MaterialApp(
            home: FullScreenVideoPlayer(
              videoUrl: 'https://cdn.test/v.mp4',
              videoFeedItems: [VideoFeedItem(fileId: 'f1', postId: 'p1')],
              hydrateWithGlobalFeed: false,
              currentVideoFileId: 'f1',
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.tap(find.byIcon(Icons.send_rounded).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Taps [option] in the open sheet, then lets the overlay notice expire.
  Future<void> choose(WidgetTester tester, String option) async {
    await tester.tap(find.text(option));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> expireNotice(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
  }

  for (final option in ['Send in Message', 'Share to a Group']) {
    testWidgets('"$option" shows coming soon and records no share event', (
      tester,
    ) async {
      await openShareSheet(tester);
      await choose(tester, option);

      expect(find.text('Feature coming soon'), findsOneWidget);
      expect(shareTypes(), isEmpty);
      await expireNotice(tester);
    });
  }

  testWidgets('"Copy Link" records exactly the copy_link share event', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await openShareSheet(tester);
    await choose(tester, 'Copy Link');

    expect(shareTypes(), ['copy_link']);
    await expireNotice(tester);
  });
}
