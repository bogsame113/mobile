import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/network/network_error_analyzer.dart';
import 'package:veryfyd/core/services/connection_request_stream_service.dart';
import 'package:veryfyd/core/services/frame_jank_reporter.dart';
import 'package:veryfyd/core/services/global_route_observer.dart';
import 'package:veryfyd/core/services/notification_stream_service.dart';
import 'package:veryfyd/core/services/screen_open_trace.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/bloc/comment_state.dart';
import 'package:veryfyd/features/home/pages/home_page.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';
import 'package:veryfyd/features/home/widgets/bottom_bar.dart';
import 'package:veryfyd/features/notification/bloc/notification_bloc.dart';
import 'package:veryfyd/features/notification/bloc/notification_event.dart';
import 'package:veryfyd/features/notification/bloc/notification_state.dart';
import 'package:veryfyd/features/notification/repositories/notification_repository.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_creation_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_creation_event.dart';
import 'package:veryfyd/features/post/bloc/post_creation_state.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/features/post/widgets/post_card_overrides.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/media/feed_video_aspect_cache.dart';
import 'package:veryfyd/shared/widgets/uniform_media_container.dart';
import 'package:veryfyd/shared/widgets/empty_state_widget.dart';
import 'package:veryfyd/shared/widgets/top_bar.dart';

class _MockPostBloc extends MockBloc<PostEvent, PostState> implements PostBloc {}

class _MockReactionBloc extends MockBloc<ReactionEvent, ReactionState> implements ReactionBloc {}

class _MockNotificationBloc extends MockBloc<NotificationEvent, NotificationState>
    implements NotificationBloc {}

class _MockPostCreationBloc extends MockBloc<PostCreationEvent, PostCreationState>
    implements PostCreationBloc {}

class _MockCommentBloc extends MockBloc<CommentEvent, CommentState> implements CommentBloc {}

class _MockConnectionRequestStreamService extends Mock implements ConnectionRequestStreamService {}

class _MockNotificationStreamService extends Mock implements NotificationStreamService {}

class _MockNotificationRepository extends Mock implements NotificationRepository {}

class _MockTrace extends Mock implements Trace {}

/// Records which pictures the app asks the server for; every request fails.
class _RecordingApiClient extends ApiClient {
  _RecordingApiClient() : super(baseUrl: 'http://127.0.0.1:9/v1');

  final List<String> imageFileIds = [];

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    if (path == '/multimedia/get-image-url') {
      imageFileIds.add(queryParameters?['file_id'] as String);
    }
    return Future.error(DioException(requestOptions: RequestOptions(path: path)));
  }
}

Post _post(String id, {List<String> images = const []}) {
  return Post(
    id: id,
    title: '',
    content: 'Hello world',
    publishedAt: DateTime(2026, 1, 1),
    totalPostReactions: 0,
    like: 0,
    love: 0,
    funny: 0,
    sad: 0,
    commentsCount: 0,
    tags: const [],
    images: images,
    privacy: PostPrivacy.public,
    createdAt: DateTime(2026, 1, 1),
    author: Author(
      id: 'author-$id',
      firstName: 'Jane',
      lastName: 'Doe',
      email: 'jane@example.com',
      profile: Profile(
        id: 'profile-$id',
        userName: 'janedoe',
        profilePic: '',
        aboutMe: '',
        gender: '',
        birthdate: DateTime(2000, 1, 1),
      ),
      educationalBackground: const [],
      contactInformation: const [],
      workplace: const [],
    ),
  );
}

/// The [PostBloc] of the most recent [_pumpHomePage], to see what it was asked.
_MockPostBloc? _lastPostBloc;

List<Post> _posts(int count) => [for (var i = 0; i < count; i++) _post('post-$i')];

/// Pumps the real [HomePage] showing [posts], or starting from [initialState]
/// when that is given, and returns a function that emits a further [PostBloc]
/// state.
Future<void Function(PostState)> _pumpHomePage(
  WidgetTester tester, {
  required List<Post> posts,
  PostState? initialState,
  bool hasMore = false,
  ApiClient? apiClient,
  List<NavigatorObserver> navigatorObservers = const [],
}) async {
  tester.view.physicalSize = const Size(360, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  final getIt = GetIt.instance;
  await getIt.reset();
  addTearDown(getIt.reset);
  getIt.registerLazySingleton<ApiClient>(
    () => apiClient ?? ApiClient(baseUrl: 'http://127.0.0.1:9/v1'),
  );
  getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());
  final connectionRequests = _MockConnectionRequestStreamService();
  when(() => connectionRequests.startStream()).thenAnswer((_) async {});
  when(() => connectionRequests.countStream).thenAnswer((_) => const Stream<int>.empty());
  getIt.registerSingleton<ConnectionRequestStreamService>(connectionRequests);
  getIt.registerSingleton<NotificationStreamService>(_MockNotificationStreamService());
  getIt.registerSingleton<NotificationRepository>(_MockNotificationRepository());

  final postStates = StreamController<PostState>.broadcast();
  addTearDown(postStates.close);
  final postBloc = _MockPostBloc();
  _lastPostBloc = postBloc;
  whenListen(
    postBloc,
    postStates.stream,
    initialState: initialState ?? PostLoadedState(posts: posts),
  );
  when(() => postBloc.hasMore).thenReturn(hasMore);
  when(() => postBloc.isFetching).thenReturn(false);

  final reactionBloc = _MockReactionBloc();
  whenListen(
    reactionBloc,
    const Stream<ReactionState>.empty(),
    initialState: ReactionInitialState(),
  );
  final notificationBloc = _MockNotificationBloc();
  whenListen(
    notificationBloc,
    const Stream<NotificationState>.empty(),
    initialState: NotificationInitialState(),
  );
  final postCreationBloc = _MockPostCreationBloc();
  whenListen(
    postCreationBloc,
    const Stream<PostCreationState>.empty(),
    initialState: const PostCreationIdle(),
  );
  final commentBloc = _MockCommentBloc();
  whenListen(commentBloc, const Stream<CommentState>.empty(), initialState: CommentInitialState());

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeService>.value(value: ThemeService.instance),
        ChangeNotifierProvider<UserProvider>(create: (_) => UserProvider()),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<PostBloc>.value(value: postBloc),
          BlocProvider<ReactionBloc>.value(value: reactionBloc),
          BlocProvider<NotificationBloc>.value(value: notificationBloc),
          BlocProvider<PostCreationBloc>.value(value: postCreationBloc),
          BlocProvider<CommentBloc>.value(value: commentBloc),
        ],
        child: MaterialApp(navigatorObservers: navigatorObservers, home: const HomePage()),
      ),
    ),
  );
  await _settle(tester);
  return postStates.add;
}

/// The page runs repeating animations, so pumpAndSettle never returns.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _scrollFeedDown(WidgetTester tester) async {
  await tester.drag(find.byType(ListView).first, const Offset(0, -300));
  await _settle(tester);
}

/// The page throttles header changes by wall-clock time, which pumping does
/// not advance.
Future<void> _waitOutThrottle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
}

/// Height the header (top bar and feed tabs) and the bottom nav take up on
/// screen; both collapse to zero when hidden.
double _shownHeight(WidgetTester tester, Type bar) {
  final clip = find.ancestor(of: find.byType(bar), matching: find.byType(ClipRect)).first;
  return tester.getSize(clip).height;
}

void main() {
  setUpAll(() {
    registerFallbackValue(const LoadPopularPostsEvent(showLoading: true, reset: true));
    registerFallbackValue(const LoadPostsEvent());
  });

  testWidgets('the feeds bar offers Recent, Popular and Communities, not Connections', (
    tester,
  ) async {
    await _pumpHomePage(tester, posts: _posts(2));

    expect(find.byType(Tab), findsNWidgets(3));
    expect(find.byIcon(Icons.access_time_rounded), findsOneWidget);
    expect(find.byIcon(Icons.local_fire_department_rounded), findsOneWidget);
    expect(find.byIcon(Icons.groups_rounded), findsWidgets);
    expect(find.byIcon(Icons.people_outline_rounded), findsNothing);
  });

  testWidgets('the second tab is the Popular feed, the third the Communities', (tester) async {
    await _pumpHomePage(tester, posts: _posts(2));

    await tester.tap(find.byIcon(Icons.local_fire_department_rounded));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await _settle(tester);

    verify(() => _lastPostBloc!.add(any(that: isA<LoadPopularPostsEvent>()))).called(1);
  });

  testWidgets('empty Recent page can continue loading remaining communities', (tester) async {
    final emit = await _pumpHomePage(tester, posts: [], hasMore: true);
    final bloc = BlocProvider.of<PostBloc>(tester.element(find.byType(HomePage)));
    clearInteractions(bloc);
    expect(find.text('Load more posts'), findsOneWidget);
    await tester.tap(find.text('Load more posts'));
    verify(() => bloc.add(any(that: isA<LoadPostsEvent>().having((event) => event.reset, 'reset', false)))).called(1);
    emit(PostLoadedState(posts: [_post('later-community')]));
    await _settle(tester);
    expect(find.byType(PostCard), findsOneWidget);
  });
  testWidgets('community cover state survives feed rebuilds while its card stays mounted', (
    tester,
  ) async {
    final posts = _posts(12).map((post) => post.copyWith(
      groupId: 'community',
      group: PostGroupSummary(id: 'community', name: 'Community', isPublic: true,
        coverPhotoUrl: 'cover-${post.id}'),
    )).toList();
    final emit = await _pumpHomePage(tester, posts: posts);
    final cover = find.byWidgetPredicate((widget) => widget is AppImage && widget.fileId == 'cover-post-0',
      skipOffstage: false);
    final originalState = tester.state(cover);
    final image = tester.widget<AppImage>(cover);
    expect(image.width, 44);
    expect(image.height, 44);
    expect(image.fadeInDuration, Duration.zero);
    expect(image.fadeOutDuration, Duration.zero);
    // A card scrolled past the viewport and cacheExtent is disposed, not kept alive, so the cover
    // keeps its state only while its card stays within that range.
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await _settle(tester);
    emit(PostLoadedState(posts: [...posts]));
    await _settle(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, 300));
    await _settle(tester);
    expect(tester.state(cover), same(originalState));
  });
  testWidgets('keeps the header and bottom nav after scrolling a two-post feed', (tester) async {
    await _pumpHomePage(tester, posts: _posts(2));
    final headerHeight = _shownHeight(tester, TopBar);
    final bottomNavHeight = _shownHeight(tester, BottomBar);
    expect(headerHeight, greaterThan(0));
    expect(bottomNavHeight, greaterThan(0));

    await tester.drag(find.byType(ListView).first, const Offset(0, -300));

    // Checked on every frame: hiding and then recovering would still flicker.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(_shownHeight(tester, TopBar), headerHeight);
      expect(_shownHeight(tester, BottomBar), bottomNavHeight);
    }
  });

  testWidgets('still hides the header and bottom nav when scrolling down a long feed', (
    tester,
  ) async {
    await _pumpHomePage(tester, posts: _posts(12));

    await _scrollFeedDown(tester);

    expect(_shownHeight(tester, TopBar), 0);
    expect(_shownHeight(tester, BottomBar), 0);
  });

  testWidgets('hiding the header does not rebuild the page', (tester) async {
    await _pumpHomePage(tester, posts: _posts(12));
    var pageRebuilds = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is HomePage) pageRebuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    await _scrollFeedDown(tester);

    expect(_shownHeight(tester, TopBar), 0);
    expect(_shownHeight(tester, BottomBar), 0);
    expect(pageRebuilds, 0);
  });

  testWidgets('keeps the feed viewport steady throughout a drag and fling', (tester) async {
    await _pumpHomePage(tester, posts: _posts(40));
    final feed = find.byType(ListView).first;
    final viewportSize = tester.getSize(feed);
    final viewportOrigin = tester.getTopLeft(feed);
    final gesture = await tester.startGesture(tester.getCenter(feed));
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 16));
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: feed, matching: find.byType(Scrollable)).first,
    );
    final previousOffset = scrollable.position.pixels;
    await gesture.moveBy(const Offset(0, -80));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getSize(feed), viewportSize);
      expect(tester.getTopLeft(feed), viewportOrigin);
    }
    expect(scrollable.position.pixels, greaterThan(previousOffset + 60));
    await gesture.up();
    await _settle(tester);

    await _waitOutThrottle(tester);
    final flingSize = tester.getSize(feed);
    final flingOrigin = tester.getTopLeft(feed);
    await tester.fling(feed, const Offset(0, 150), 2000);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (scrollable.position.isScrollingNotifier.value) {
        expect(tester.getSize(feed), flingSize);
        expect(tester.getTopLeft(feed), flingOrigin);
      }
    }
    await _settle(tester);
  });

  testWidgets('spins the create button when scrolling hides the header', (tester) async {
    await _pumpHomePage(tester, posts: _posts(12));
    double spinTurns() => tester.widget<AnimatedRotation>(find.byType(AnimatedRotation)).turns;
    final turnsBefore = spinTurns();

    await _scrollFeedDown(tester);

    expect(spinTurns(), turnsBefore + 1);
  });

  testWidgets('shows them again when scrolling back up a long feed', (tester) async {
    await _pumpHomePage(tester, posts: _posts(12));
    await _scrollFeedDown(tester);
    expect(_shownHeight(tester, BottomBar), 0);
    await _waitOutThrottle(tester);

    await tester.drag(find.byType(ListView).first, const Offset(0, 100));
    await _settle(tester);

    expect(_shownHeight(tester, TopBar), greaterThan(0));
    expect(_shownHeight(tester, BottomBar), greaterThan(0));
  });

  testWidgets('stays hidden during a slow scroll further down a long feed', (tester) async {
    await _pumpHomePage(tester, posts: _posts(12));
    await _scrollFeedDown(tester);
    expect(_shownHeight(tester, BottomBar), 0);
    await _waitOutThrottle(tester);

    final gesture = await tester.startGesture(tester.getCenter(find.byType(ListView).first));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await _settle(tester);

    expect(_shownHeight(tester, TopBar), 0);
    expect(_shownHeight(tester, BottomBar), 0);
  });

  testWidgets('stays hidden when more posts are appended while scrolled down', (tester) async {
    final emitPostState = await _pumpHomePage(tester, posts: _posts(12));
    await _scrollFeedDown(tester);
    expect(_shownHeight(tester, BottomBar), 0);

    emitPostState(PostLoadedState(posts: _posts(20)));
    await _settle(tester);

    expect(_shownHeight(tester, TopBar), 0);
    expect(_shownHeight(tester, BottomBar), 0);
  });

  testWidgets('stays hidden while scrolling a long feed of multi-image posts', (tester) async {
    await _pumpHomePage(
      tester,
      posts: [
        for (var i = 0; i < 30; i++) _post('post-$i', images: ['image-$i-a', 'image-$i-b']),
      ],
    );

    // Each post's image pager is itself a scrollable sitting at offset 0.
    for (var i = 0; i < 5; i++) {
      await _scrollFeedDown(tester);
      expect(_shownHeight(tester, TopBar), 0);
      expect(_shownHeight(tester, BottomBar), 0);
    }
  });

  testWidgets('shows them again when a long feed shrinks to fit the screen while hidden', (
    tester,
  ) async {
    final emitPostState = await _pumpHomePage(tester, posts: _posts(12));
    await _scrollFeedDown(tester);
    expect(_shownHeight(tester, BottomBar), 0);

    emitPostState(PostLoadedState(posts: _posts(2)));
    await _settle(tester);

    expect(_shownHeight(tester, TopBar), greaterThan(0));
    expect(_shownHeight(tester, BottomBar), greaterThan(0));
  });

  for (final emptyState in const <PostState>[
    PostLoadedState(posts: []),
    PostDeletedState(deletedPostId: 'post-0', updatedPosts: []),
  ]) {
    testWidgets('shows them again when the feed becomes empty while hidden '
        '(${emptyState.runtimeType})', (tester) async {
      final emitPostState = await _pumpHomePage(tester, posts: _posts(12));
      await _scrollFeedDown(tester);
      expect(_shownHeight(tester, BottomBar), 0);

      emitPostState(emptyState);
      await _settle(tester);

      expect(_shownHeight(tester, TopBar), greaterThan(0));
      expect(_shownHeight(tester, BottomBar), greaterThan(0));
    });
  }

  testWidgets('shows them again when the feed becomes empty during a fling', (tester) async {
    final emitPostState = await _pumpHomePage(tester, posts: _posts(40));
    await _scrollFeedDown(tester);
    await tester.fling(find.byType(ListView).first, const Offset(0, -400), 8000);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_shownHeight(tester, BottomBar), 0);
    await _waitOutThrottle(tester);

    emitPostState(const PostLoadedState(posts: []));
    await _settle(tester);

    expect(find.byType(EmptyStateWidget), findsOneWidget);
    expect(_shownHeight(tester, TopBar), greaterThan(0));
    expect(_shownHeight(tester, BottomBar), greaterThan(0));
  });

  testWidgets('shows them when a scroll hides them just after the feed became empty', (
    tester,
  ) async {
    final emitPostState = await _pumpHomePage(tester, posts: _posts(12));
    final headerHeight = _shownHeight(tester, TopBar);
    // Start a drag with moves too small to hide the header.
    final gesture = await tester.startGesture(tester.getCenter(find.byType(ListView).first));
    for (var i = 0; i < 3; i++) {
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_shownHeight(tester, TopBar), headerHeight);

    // The empty state arrives, then the old list reports one more scroll
    // before the frame that replaces it.
    emitPostState(const PostLoadedState(posts: []));
    await tester.idle();
    await gesture.moveBy(const Offset(0, -60));
    await _settle(tester);
    await gesture.up();
    await _settle(tester);

    expect(find.byType(EmptyStateWidget), findsOneWidget);
    expect(_shownHeight(tester, TopBar), greaterThan(0));
    expect(_shownHeight(tester, BottomBar), greaterThan(0));
  });
  testWidgets('a post with a picture shows its header, the picture, the caption and the actions in turn', (
    tester,
  ) async {
    final post = _post('media', images: ['https://cdn.example.com/photo.jpg']).copyWith(
      publishedAt: DateTime.now().subtract(const Duration(hours: 2, minutes: 5)),
    );
    await _pumpHomePage(tester, posts: [post]);

    expect(find.text('2 hours ago · Public'), findsOneWidget);
    expect(find.text('Hello world'), findsOneWidget);
    // the caption no longer starts with the author's @handle
    expect(find.textContaining('@janedoe'), findsNothing);
    expect(find.byIcon(Icons.chat_bubble_outline_rounded), findsOneWidget);
    expect(find.byIcon(Icons.send_rounded), findsOneWidget);
    // header above the picture, caption and actions below it
    final header = tester.getTopLeft(find.text('2 hours ago · Public')).dy;
    final caption = tester.getTopLeft(find.text('Hello world')).dy;
    final actions = tester.getTopLeft(find.byIcon(Icons.chat_bubble_outline_rounded)).dy;
    expect(caption, greaterThan(header + 100));
    expect(actions, greaterThan(caption));
  });

  testWidgets('a long caption is cut to two lines and opens in place with See more', (tester) async {
    final post = _post('long', images: ['https://cdn.example.com/photo.jpg']).copyWith(
      content: List.filled(8, 'A long sentence about the day.').join(' '),
    );
    await _pumpHomePage(tester, posts: [post]);

    expect(find.text('See more'), findsOneWidget);
    expect(find.text('See less'), findsNothing);
    await tester.tap(find.text('See more'));
    await tester.pump();
    expect(find.text('See less'), findsOneWidget);
    expect(find.text('See more'), findsNothing);
    await tester.ensureVisible(find.text('See less'));
    await tester.pump();
    await tester.tap(find.text('See less'));
    await tester.pump();
    expect(find.text('See more'), findsOneWidget);
  });

  group('the feed keeps its scroll position', () {
    double feedOffset(WidgetTester tester) =>
        tester.widget<ListView>(find.byType(ListView).first).controller!.offset;

    final transitions = <String, PostState Function(List<Post>)>{
      'while refreshing': (posts) => PostRefreshingState(posts: posts),
      'while a network error shows the cached posts':
          (posts) => PostNetworkErrorState(
            errorInfo: const NetworkErrorInfo(
              type: NetworkErrorType.noInternet,
              userFriendlyMessage: 'No internet connection',
              technicalMessage: 'offline',
              isRetryable: true,
            ),
            cachedPosts: posts,
          ),
    };

    for (final entry in transitions.entries) {
      testWidgets(entry.key, (tester) async {
        final posts = _posts(20);
        final emit = await _pumpHomePage(tester, posts: posts);
        await _scrollFeedDown(tester);
        final scrolled = feedOffset(tester);
        expect(scrolled, greaterThan(100));

        emit(entry.value(posts));
        await _settle(tester);
        expect(feedOffset(tester), scrolled);

        emit(PostLoadedState(posts: [...posts, _post('post-20')]));
        await _settle(tester);
        expect(feedOffset(tester), scrolled);
      });
    }
  });

  testWidgets('only the first picture of an upcoming post is looked up ahead of time', (
    tester,
  ) async {
    ImageRepository.clearAllCache();
    addTearDown(ImageRepository.clearAllCache);
    final api = _RecordingApiClient();
    await _pumpHomePage(
      tester,
      posts: [
        for (var i = 0; i < 8; i++) _post('post-$i', images: ['image-$i-a', 'image-$i-b']),
      ],
      apiClient: api,
    );

    final asked = api.imageFileIds.toSet();
    expect(asked, isNotEmpty);
    expect(asked.where((id) => id.endsWith('-b')), isEmpty);
  });

  group('the block of a video post', () {
    const video = '{"id":"landscape-video","type":"video"}';

    double blockHeight(WidgetTester tester) =>
        tester.getSize(find.byType(UniformMediaContainer).first).height;

    setUp(FeedVideoAspectCache.clear);
    tearDown(FeedVideoAspectCache.clear);

    testWidgets('is the standard tall frame while the video shape is unknown', (
      tester,
    ) async {
      await _pumpHomePage(tester, posts: [_post('v', images: [video])]);

      // 360 wide, less the card margin, at 4:5.
      expect(blockHeight(tester), closeTo(336 / 0.8, 1));
    });

    testWidgets('takes the shape of a landscape video, shown whole', (tester) async {
      FeedVideoAspectCache.put('landscape-video', 16 / 9);
      await _pumpHomePage(tester, posts: [_post('v', images: [video])]);

      expect(blockHeight(tester), closeTo(336 / (16 / 9), 1));
    });

    testWidgets('takes the shape of a landscape video whose shape the post gives', (
      tester,
    ) async {
      const described = '{"id":"landscape-video","type":"video","aspect_ratio":1.7778}';
      await _pumpHomePage(tester, posts: [_post('v', images: [described])]);

      expect(blockHeight(tester), closeTo(336 / 1.7778, 1));
    });

    testWidgets('is square for a square video', (tester) async {
      FeedVideoAspectCache.put('landscape-video', 1.0);
      await _pumpHomePage(tester, posts: [_post('v', images: [video])]);

      expect(blockHeight(tester), closeTo(336, 1));
    });

    testWidgets('is the standard frame for a portrait picture, its own shape for a landscape one', (
      tester,
    ) async {
      // Portrait: the standard 4:5 frame, whatever the shape. Landscape and
      // square: the shape of the picture, held to 1.91:1 at the widest.
      final expected = {0.5: 336 / 0.8, 1.0: 336.0, 1.78: 336 / 1.78, 2.5: 336 / 1.91};
      for (final entry in expected.entries) {
        final picture = '{"id":"picture","type":"image","aspect_ratio":${entry.key}}';
        await _pumpHomePage(tester, posts: [_post('p', images: [picture])]);

        expect(blockHeight(tester), closeTo(entry.value, 1), reason: 'ratio ${entry.key}');
      }
    });

    testWidgets('keeps the standard frame for a portrait video', (tester) async {
      FeedVideoAspectCache.put('landscape-video', 9 / 16);
      await _pumpHomePage(tester, posts: [_post('v', images: [video])]);

      expect(blockHeight(tester), closeTo(336 / 0.8, 1));
    });
  });

  testWidgets('a route pushed over the feed and popped again does not rebuild the feed', (
    tester,
  ) async {
    await _pumpHomePage(tester, posts: _posts(6));
    var rebuilds = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is HomePage || element.widget is PostCard) rebuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('over'))));
    await _settle(tester);
    navigator.pop();
    await _settle(tester);

    expect(rebuilds, 0);
  });

  testWidgets('the feed counts its frames as feed while on top and other while covered', (
    tester,
  ) async {
    final reporter = FrameJankReporter(sink: (screen, stats) async {}, refreshRate: () => 60);
    FrameJankReporter.instance = reporter;
    addTearDown(() => FrameJankReporter.instance = null);
    await _pumpHomePage(tester, posts: _posts(2), navigatorObservers: [globalRouteObserver]);
    expect(reporter.screen, 'feed');

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('over'))));
    await _settle(tester);
    expect(reporter.screen, 'other');

    navigator.pop();
    await _settle(tester);
    expect(reporter.screen, 'feed');
  });

  testWidgets('scrolled-away post cards are released instead of kept alive', (tester) async {
    await _pumpHomePage(tester, posts: _posts(60));
    expect(find.byType(PostCard, skipOffstage: false), findsWidgets);

    for (var i = 0; i < 25; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -800));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await _settle(tester);

    final liveCards = tester.widgetList(find.byType(PostCard, skipOffstage: false)).length;
    expect(
      liveCards,
      lessThan(40),
      reason: 'cards outside the viewport and cacheExtent must be disposed, not kept alive',
    );
  });

  testWidgets('a post card keeps its stored comment count when the viewer becomes known', (
    tester,
  ) async {
    PostCardOverrides.setCommentsCount('post-0', 7);
    addTearDown(PostCardOverrides.clear);
    await _pumpHomePage(tester, posts: _posts(2));
    final users = Provider.of<UserProvider>(tester.element(find.byType(HomePage)), listen: false);
    void signInAs(String id) => users.setUser(
      UserFullProfile(id: id, workplaces: [], educationalBackgrounds: [], contactInformations: []),
    );

    // A card mounted after the user signed in starts without a viewer, like this one.
    signInAs('viewer-1');
    await _settle(tester);
    expect(PostCardOverrides.commentsCount('post-0'), 7, reason: 'the first viewer is no switch');

    signInAs('viewer-2');
    await _settle(tester);
    expect(PostCardOverrides.commentsCount('post-0'), isNull, reason: 'a new viewer starts clean');
  });

  test('the feed opens warm only when posts are already loaded, cold otherwise', () {
    expect(feedOpenStart(PostInitialState()), 'cold');
    expect(feedOpenStart(PostLoadingState()), 'cold');
    expect(feedOpenStart(const PostLoadedState(posts: [])), 'cold');
    expect(feedOpenStart(PostLoadedState(posts: _posts(1))), 'warm');
  });

  group('the screen_open trace of the feed', () {
    late _MockTrace trace;

    setUp(() {
      trace = _MockTrace();
      when(() => trace.start()).thenAnswer((_) async {});
      when(() => trace.stop()).thenAnswer((_) async {});
      ScreenOpenTrace.newTraceForTesting = (screen) => trace;
      addTearDown(() => ScreenOpenTrace.newTraceForTesting = null);
    });

    const offline = NetworkErrorInfo(
      type: NetworkErrorType.noInternet,
      userFriendlyMessage: 'No internet connection',
      technicalMessage: 'offline',
      isRetryable: true,
    );

    testWidgets('posts on the first load: one start, one stop, attribute screen', (tester) async {
      await _pumpHomePage(tester, posts: _posts(3));

      verifyInOrder([
        () => trace.start(),
        () => trace.putAttribute('screen', 'feed'),
        () => trace.putAttribute('start', 'warm'),
        () => trace.stop(),
      ]);
      verifyNoMoreInteractions(trace);
    });

    testWidgets('posts after the skeleton are a cold open with one stop', (tester) async {
      final emit = await _pumpHomePage(tester, posts: const [], initialState: PostLoadingState());
      verifyNever(() => trace.stop());

      emit(PostLoadedState(posts: _posts(3)));
      await _settle(tester);

      verifyInOrder([
        () => trace.start(),
        () => trace.putAttribute('screen', 'feed'),
        () => trace.putAttribute('start', 'cold'),
        () => trace.stop(),
      ]);
      verifyNoMoreInteractions(trace);
    });

    testWidgets('a network error that shows cached posts is a feed with content: one stop', (
      tester,
    ) async {
      await _pumpHomePage(
        tester,
        posts: const [],
        initialState: PostNetworkErrorState(errorInfo: offline, cachedPosts: _posts(2)),
      );

      verify(() => trace.stop()).called(1);
    });

    final settledWithoutPosts = <String, ({PostState state, bool hasMore})>{
      'an empty feed': (state: const PostLoadedState(posts: []), hasMore: false),
      'an empty feed with more to load': (state: const PostLoadedState(posts: []), hasMore: true),
      'an error': (state: const PostErrorState(message: 'boom'), hasMore: false),
      'a network error without cached posts': (
        state: const PostNetworkErrorState(errorInfo: offline),
        hasMore: false,
      ),
    };

    /// The full-screen network error does not fit 360 px in the test font; let
    /// that layout complaint pass, and every other error through.
    void ignoreOverflows() {
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed')) return;
        original?.call(details);
      };
      addTearDown(() => FlutterError.onError = original);
    }

    /// The posts come half a minute later, or after a retry: too late to be an open.
    Future<void> expectLatePostsRecordNothing(
      WidgetTester tester,
      void Function(PostState) emit,
    ) async {
      await tester.pump(const Duration(seconds: 30));
      emit(PostLoadedState(posts: _posts(3)));
      await _settle(tester);

      expect(find.byType(PostCard), findsWidgets);
      verify(() => trace.start()).called(1);
      verifyNever(() => trace.stop());
    }

    for (final entry in settledWithoutPosts.entries) {
      testWidgets('${entry.key} on the first load drops the trace for good', (tester) async {
        ignoreOverflows();
        final emit = await _pumpHomePage(
          tester,
          posts: const [],
          hasMore: entry.value.hasMore,
          initialState: entry.value.state,
        );

        await expectLatePostsRecordNothing(tester, emit);
      });

      // The way the bloc really goes: the skeleton first, the settled state after it.
      testWidgets('${entry.key} after the skeleton drops the trace for good', (tester) async {
        ignoreOverflows();
        final emit = await _pumpHomePage(
          tester,
          posts: const [],
          hasMore: entry.value.hasMore,
          initialState: PostLoadingState(),
        );

        emit(entry.value.state);
        await _settle(tester);

        await expectLatePostsRecordNothing(tester, emit);
      });
    }

    testWidgets('an empty Community tab after the skeleton drops the trace for good', (
      tester,
    ) async {
      final emit = await _pumpHomePage(tester, posts: const [], initialState: PostLoadingState());
      final communities = find.descendant(
        of: find.byType(Tab),
        matching: find.byIcon(Icons.groups_rounded),
      );
      await tester.tap(communities);
      await _settle(tester);

      emit(const PostLoadedState(posts: []));
      await _settle(tester);
      expect(find.text('No community posts'), findsOneWidget);

      await expectLatePostsRecordNothing(tester, emit);
    });

    // Not settled yet, as far as the page can tell: the posts that come end the trace.
    final stillLoading = <String, PostState>{
      'a refresh with no posts': const PostRefreshingState(posts: []),
      'a retry with an empty cache': const PostRetryingState(previousError: offline),
    };

    for (final entry in stillLoading.entries) {
      testWidgets('${entry.key} after the skeleton keeps the trace: one stop', (tester) async {
        final emit = await _pumpHomePage(tester, posts: const [], initialState: PostLoadingState());

        emit(entry.value);
        await _settle(tester);
        verifyNever(() => trace.stop());

        emit(PostLoadedState(posts: _posts(3)));
        await _settle(tester);

        verify(() => trace.start()).called(1);
        verify(() => trace.stop()).called(1);
      });
    }
  });
}
