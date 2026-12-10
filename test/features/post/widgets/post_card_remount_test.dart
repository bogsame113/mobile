import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';
import 'package:veryfyd/core/services/reported_content_visibility_service.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/models/auth_models.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/models/comment_model.dart';
import 'package:veryfyd/features/comment/repositories/comment_repository.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/features/post/widgets/post_card_overrides.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';
import 'package:veryfyd/features/reaction/widgets/new_animated_reaction/new_animated_reaction_button.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/media/feed_video_aspect_cache.dart';
import 'package:veryfyd/shared/media/repositories/multimedia_repository.dart';
import 'package:veryfyd/shared/widgets/uniform_media_container.dart';

class _MockPostBloc extends MockBloc<PostEvent, PostState> implements PostBloc {}

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class _MockCommentRepository extends Mock implements CommentRepository {}

/// Answers the reads a feed card makes on mount like the server does, and records every request.
class _RecordingApiClient extends ApiClient {
  _RecordingApiClient() : super(baseUrl: 'http://127.0.0.1:9/v1');

  final List<String> requests = [];

  Iterable<String> get reactionRequests => requests.where((r) => r.contains('/reactions'));

  int get availableReactionReads => requests.where((r) => r == 'GET /reactions/available').length;

  int get pictureReads => requests.where((r) => r == 'GET /multimedia/get-image-url').length;

  int get videoStateReads =>
      requests.where((r) => r == 'POST /multimedia/video-playback-state').length;

  /// What POST /reactions/toggle answers; a test sets it to hold the answer back.
  Future<Map<String, dynamic>> Function() toggleAnswer =
      () async => {
        'action': 'added',
        'message': 'Reaction added',
        'reaction': {'reaction_id': 'like'},
      };

  /// What the reaction reads answer for every post: three likes, unless a test says otherwise.
  List<Map<String, dynamic>> summary = const [
    {'reaction_id': 'like', 'emoji': '👍', 'count': 3},
  ];

  /// Holds the save and pin requests back until it completes; they then fail like a dropped
  /// connection.
  Future<void> saveOrPinAnswer = Future<void>.value();

  Response<dynamic> _ok(String path, dynamic data) =>
      Response<dynamic>(requestOptions: RequestOptions(path: path), statusCode: 200, data: data);

  bool _isSaveOrPin(String path) => path.endsWith('/save') || path.endsWith('/pin');

  Future<Response> _failSaveOrPin(String path) async {
    await saveOrPinAnswer;
    throw DioException(requestOptions: RequestOptions(path: path));
  }

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    requests.add('GET $path');
    if (path == '/v2/reactions/summary') return _ok(path, summary);
    if (path == '/reactions/available') {
      return _ok(path, [
        {'id': 'like', 'name': 'like'},
        {'id': 'love', 'name': 'love'},
      ]);
    }
    if (path == '/multimedia/get-image-url' && queryParameters?['file_id'] == 'no-answer') {
      throw DioException(requestOptions: RequestOptions(path: path));
    }
    if (path == '/multimedia/get-image-url') {
      // A 200 px picture asked at 480 or 1080 px: the server has no variant to make for it and
      // answers the original, with the stored size and without is_variant.
      return _ok(path, {
        'image_url': 'https://acct.blob.core.windows.net/user/${queryParameters?['file_id']}.jpg',
        'metadata': {
          'dimensions': {'width': 200, 'height': 200, 'aspect_ratio': '1:1'},
        },
      });
    }
    throw DioException(requestOptions: RequestOptions(path: path));
  }

  @override
  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    requests.add('POST $path');
    if (path == '/reactions/toggle') return _ok(path, await toggleAnswer());
    if (_isSaveOrPin(path)) return _failSaveOrPin(path);
    final items = data is List ? data : const [];
    if (path == '/reactions/bulk-summary') {
      return _ok(path, [
        for (final item in items)
          {
            'content_type': item['content_type'],
            'content_id': item['content_id'],
            'reactions': summary,
          },
      ]);
    }
    if (path == '/reactions/user-reactions-bulk') {
      return _ok(path, [
        for (final item in items)
          {
            'content_type': item['content_type'],
            'content_id': item['content_id'],
            'user_reaction': null,
          },
      ]);
    }
    if (path == '/multimedia/video-playback-state') {
      // A video the server is still transcoding.
      return _ok(path, {
        'status': 'processing',
        'message': 'Video is being processed',
        'should_poll': true,
        'poll_interval_ms': 1500,
      });
    }
    throw DioException(requestOptions: RequestOptions(path: path));
  }

  @override
  Future<Response> delete(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    requests.add('DELETE $path');
    if (_isSaveOrPin(path)) return _failSaveOrPin(path);
    throw DioException(requestOptions: RequestOptions(path: path));
  }
}

Post _post(
  String id, {
  int commentsCount = 2,
  int reactions = 3,
  bool isSaved = false,
  bool isPinned = false,
  String authorId = 'author-1',
  String profilePic = '',
  List<String> images = const [],
  UserReaction? reaction,
}) {
  return Post(
    id: id,
    title: '',
    content: 'Hello world',
    publishedAt: DateTime(2026, 1, 1),
    totalPostReactions: reactions,
    like: reactions,
    love: 0,
    funny: 0,
    sad: 0,
    commentsCount: commentsCount,
    tags: const [],
    images: images,
    privacy: PostPrivacy.public,
    createdAt: DateTime(2026, 1, 1),
    isSaved: isSaved,
    isPinned: isPinned,
    currentUserReaction: reaction,
    author: Author(
      id: authorId,
      firstName: 'Jane',
      lastName: 'Doe',
      email: 'jane@example.com',
      profile: Profile(
        id: 'profile-$id',
        userName: 'janedoe',
        profilePic: profilePic,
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

UserReaction _reaction(String reactionId) => UserReaction(
  id: 'ur-1',
  userId: 'viewer-1',
  contentType: 'post',
  contentId: 'p1',
  reactionId: reactionId,
  reactionName: reactionId,
  emoji: '',
  createdAt: DateTime(2026, 1, 1),
);

class _Rig {
  _Rig(this.api, this.shown, this.users, this.reactionBloc, this.commentBloc, this.comments);

  final _RecordingApiClient api;

  /// The cards on screen; an empty list is a feed scrolled far away from them.
  final ValueNotifier<List<Post>> shown;
  final UserProvider users;
  final ReactionBloc reactionBloc;
  final CommentBloc commentBloc;

  /// What the comment bloc reads from and writes to the server.
  final _MockCommentRepository comments;

  /// The viewer picks [reactionId] on [postId]; the server answers with what [toggleAnswer] says.
  void toggleReaction(String postId, String reactionId) => reactionBloc.add(
    NewToggleReactionEvent(contentType: 'post', contentId: postId, reactionId: reactionId),
  );

  /// The comment screen of [postId] is opened and [loaded] comments are on it.
  void openComments(String postId, {required int loaded}) {
    when(
      () => comments.getPostComments(postId),
    ).thenAnswer((_) async => [for (var i = 0; i < loaded; i++) _comment('$postId-c$i', postId)]);
    commentBloc.add(LoadPostCommentsEvent(postId: postId));
  }

  /// The viewer writes a comment on [postId], which the server accepts.
  void addComment(String postId) {
    when(
      () => comments.addComment(
        postId: postId,
        content: any(named: 'content'),
        imageFileId: any(named: 'imageFileId'),
        mentionedUserIds: any(named: 'mentionedUserIds'),
      ),
    ).thenAnswer((_) async => _comment('$postId-new', postId));
    commentBloc.add(AddCommentEvent(postId: postId, content: 'Nice'));
  }
}

Comment _comment(String id, String postId) => Comment(
  id: id,
  content: 'Comment $id',
  createdAt: DateTime(2026, 1, 1),
  postId: postId,
  author: _post(postId).author,
);

/// Pumps real [PostCard]s for a signed-in viewer with the real [ReactionBloc] and [CommentBloc],
/// the app's reaction reads answered by a recording client.
Future<_Rig> _pump(WidgetTester tester, {List<Post> posts = const []}) async {
  tester.view.physicalSize = const Size(360, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final getIt = GetIt.instance;
  await getIt.reset();
  addTearDown(getIt.reset);
  final api = _RecordingApiClient();
  getIt.registerSingleton<ApiClient>(api);
  getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());

  final postBloc = _MockPostBloc();
  whenListen(
    postBloc,
    const Stream<PostState>.empty(),
    initialState: const PostLoadedState(posts: []),
  );
  final authBloc = _MockAuthBloc();
  when(() => authBloc.state).thenReturn(
    const AuthAuthenticatedState(capabilities: AuthCapabilities(canLikeAndShare: true)),
  );
  // The real bloc, so the available reactions are asked for as the app asks for them.
  final reactionBloc = ReactionBloc(reactionRepository: ReactionRepository(apiClient: api));
  addTearDown(reactionBloc.close);
  final comments = _MockCommentRepository();
  final commentBloc = CommentBloc(commentRepository: comments);
  addTearDown(commentBloc.close);

  final users =
      UserProvider()..setUser(
        UserFullProfile(
          id: 'viewer-1',
          workplaces: [],
          educationalBackgrounds: [],
          contactInformations: [],
        ),
      );
  final shown = ValueNotifier<List<Post>>(posts);
  addTearDown(shown.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeService>.value(value: ThemeService.instance),
        ChangeNotifierProvider<UserProvider>.value(value: users),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<PostBloc>.value(value: postBloc),
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<ReactionBloc>.value(value: reactionBloc),
          BlocProvider<CommentBloc>.value(value: commentBloc),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<List<Post>>(
              valueListenable: shown,
              builder:
                  (_, posts, _) => SingleChildScrollView(
                    child: Column(children: [for (final post in posts) PostCard(post: post)]),
                  ),
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return _Rig(api, shown, users, reactionBloc, commentBloc, comments);
}

/// Long enough for the 40 ms window the reaction reads are batched in, and for what follows it.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The feed scrolled far away from every card, then back to [posts]: new States are mounted.
Future<void> _remount(WidgetTester tester, _Rig rig, List<Post> posts) async {
  rig.shown.value = const [];
  await _settle(tester);
  expect(find.byType(PostCard), findsNothing);
  rig.shown.value = posts;
  await _settle(tester);
}

Future<void> _openOptions(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_horiz).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

String? _shownReaction(WidgetTester tester) =>
    tester
        .widget<NewAnimatedReactionButton>(find.byType(NewAnimatedReactionButton).first)
        .currentReactionId;

/// The number next to the reaction button of the first card.
String? _shownReactionCount(WidgetTester tester) {
  final row =
      find
          .ancestor(of: find.byType(NewAnimatedReactionButton).first, matching: find.byType(Row))
          .first;
  return tester.widgetList<Text>(find.descendant(of: row, matching: find.byType(Text))).last.data;
}

void main() {
  final reportException = reportTestException;

  setUpAll(() {
    registerFallbackValue(const LoadPostsEvent());
    registerFallbackValue(Uri());
    // Pictures and videos reach for plugins (cache directory, player) the test has not.
    reportTestException = (details, description) {
      if (details.exception is MissingPluginException) return;
      reportException(details, description);
    };
  });

  tearDownAll(() => reportTestException = reportException);

  setUp(() {
    PostCardOverrides.clear();
    ReactionRepository.clearSummaryCache();
    ImageRepository.clearAllCache();
    MultimediaRepository.clearPlaybackCache();
  });

  tearDown(() {
    ReactionRepository.now = DateTime.now;
    ImageRepository.clock = DateTime.now;
    MultimediaRepository.now = DateTime.now;
    ReactionRepository.clearSummaryCache();
    ImageRepository.clearAllCache();
    MultimediaRepository.clearPlaybackCache();
    PostCardOverrides.clear();
  });

  group('what the user left on a post survives the card scrolling away and back', () {
    testWidgets('pin, saved state and comment count show on a re-mounted card', (tester) async {
      PostCardOverrides.setSaved('p1', true);
      PostCardOverrides.setPinned('p1', true);
      PostCardOverrides.setCommentsCount('p1', 7);
      final rig = await _pump(tester, posts: [_post('p1')]);

      await _remount(tester, rig, [_post('p1')]);

      expect(find.text('Pinned post'), findsOneWidget);
      expect(find.text('7'), findsOneWidget);
      await _openOptions(tester);
      expect(find.text('Remove from Saved'), findsOneWidget);
    });

    testWidgets('a comment the viewer added shows on a live card and on its next mount', (
      tester,
    ) async {
      final rig = await _pump(tester, posts: [_post('p1')]);
      expect(find.text('2'), findsWidgets);

      rig.openComments('p1', loaded: 4);
      rig.addComment('p1');
      await _settle(tester);
      expect(find.text('5'), findsOneWidget);

      await _remount(tester, rig, [_post('p1')]);

      expect(find.text('5'), findsOneWidget);
    });

    testWidgets('a comment added while no card of the post is mounted shows when one is', (
      tester,
    ) async {
      final rig = await _pump(tester, posts: [_post('p1')]);
      rig.shown.value = const []; // the card scrolled away, say to the fullscreen video feed
      await _settle(tester);

      rig.openComments('p1', loaded: 4);
      rig.addComment('p1');
      await _settle(tester);
      expect(PostCardOverrides.commentsCount('p1'), 5, reason: 'no card is listening');

      rig.shown.value = [_post('p1')];
      await _settle(tester);

      expect(find.text('5'), findsOneWidget);
    });

    testWidgets('a comment the viewer hid while no card was mounted is taken off the next mount', (
      tester,
    ) async {
      final rig = await _pump(tester, posts: [_post('p-hidden')]);
      rig.shown.value = const [];
      await _settle(tester);

      rig.openComments('p-hidden', loaded: 5);
      await _settle(tester);
      rig.commentBloc.add(
        const HideReportedCommentEvent(
          userId: 'viewer-1',
          postId: 'p-hidden',
          commentId: 'p-hidden-c0',
        ),
      );
      await _settle(tester);
      expect(PostCardOverrides.commentsCount('p-hidden'), 5, reason: 'the count of the server');

      rig.shown.value = [_post('p-hidden')];
      await _settle(tester);

      expect(find.text('4'), findsOneWidget, reason: 'the 5 comments, less the one they hid');
    });

    testWidgets('a reaction on a post that had none shows its count on the next mount', (
      tester,
    ) async {
      final post = _post('p1', reactions: 0);
      final rig = await _pump(tester, posts: [post]);
      expect(_shownReactionCount(tester), '0');

      // The server counts the viewer's like once the toggle is answered.
      rig.api.summary = const [
        {'reaction_id': 'like', 'emoji': '👍', 'count': 1},
      ];
      rig.toggleReaction('p1', 'like');
      await _settle(tester);
      expect(_shownReactionCount(tester), '1');

      await _remount(tester, rig, [post]);

      expect(_shownReactionCount(tester), '1', reason: 'not the 0 the post was loaded with');
    });

    testWidgets('a changed reaction shows on the next mount, not the one the post loaded with', (
      tester,
    ) async {
      final post = _post('p1', reaction: _reaction('like'));
      final rig = await _pump(tester, posts: [post]);
      expect(_shownReaction(tester), 'like');

      // What the server answers to POST /reactions/toggle when the viewer switches reaction.
      rig.api.toggleAnswer =
          () async => {
            'action': 'updated',
            'message': 'Reaction updated',
            'reaction': {'reaction_id': 'love'},
          };
      rig.toggleReaction('p1', 'love');
      await _settle(tester);
      expect(_shownReaction(tester), 'love', reason: 'the live card keeps the new reaction');
      expect(PostCardOverrides.reaction('p1'), 'love');

      await _remount(tester, rig, [post]);

      expect(_shownReaction(tester), 'love');
    });

    for (final removed in [false, true]) {
      testWidgets('a reaction the server answers after the card scrolled away is recorded '
          '(${removed ? 'removed' : 'changed'})', (tester) async {
        final post = _post('p1', reaction: _reaction('like'));
        final rig = await _pump(tester, posts: [post]);
        final answer = Completer<Map<String, dynamic>>();
        rig.api.toggleAnswer = () => answer.future;

        rig.toggleReaction('p1', removed ? 'like' : 'love');
        await _settle(tester);
        rig.shown.value = const []; // scrolled away while the request is on its way
        await _settle(tester);
        expect(PostCardOverrides.hasReaction('p1'), isFalse, reason: 'nothing known yet');
        answer.complete(
          removed
              ? {'action': 'removed', 'message': 'Reaction removed', 'reaction': null}
              : {
                'action': 'updated',
                'message': 'Reaction updated',
                'reaction': {'reaction_id': 'love'},
              },
        );
        await _settle(tester);
        expect(PostCardOverrides.hasReaction('p1'), isTrue, reason: 'no card is listening');

        rig.shown.value = [post];
        await _settle(tester);

        expect(
          _shownReaction(tester),
          removed ? isNull : 'love',
          reason: 'not the like of the model',
        );
      });
    }

    testWidgets('a removed reaction stays removed on the next mount', (tester) async {
      final post = _post('p1', reaction: _reaction('like'));
      final rig = await _pump(tester, posts: [post]);

      rig.api.toggleAnswer =
          () async => {'action': 'removed', 'message': 'Reaction removed', 'reaction': null};
      rig.toggleReaction('p1', 'like');
      await _settle(tester);
      expect(PostCardOverrides.hasReaction('p1'), isTrue);
      expect(PostCardOverrides.reaction('p1'), isNull);

      await _remount(tester, rig, [post]);

      expect(_shownReaction(tester), isNull, reason: 'not the like the post model still holds');
    });
  });

  group('a new post model only replaces what the user left when it disagrees', () {
    testWidgets('comment count', (tester) async {
      PostCardOverrides.setCommentsCount('p1', 7);
      final rig = await _pump(tester, posts: [_post('p1', commentsCount: 2)]);
      expect(find.text('7'), findsOneWidget);

      // Another screen (the post detail after a comment) updates its own copy to the same count.
      rig.shown.value = [_post('p1', commentsCount: 7)];
      await _settle(tester);
      expect(PostCardOverrides.commentsCount('p1'), 7);

      // Someone else commented too: the model now says more than the viewer left.
      rig.shown.value = [_post('p1', commentsCount: 9)];
      await _settle(tester);
      expect(PostCardOverrides.commentsCount('p1'), isNull);
      expect(find.text('9'), findsOneWidget);
    });

    testWidgets(
      'comment count: the counts compared are the server counts, hidden ones not taken off',
      (tester) async {
        // The viewer hid one comment on this post: every count they see is the server's minus one.
        ReportedContentVisibilityService.instance.hideComment(
          'viewer-1',
          'hidden-comment',
          postId: 'p-adjusted',
        );
        PostCardOverrides.setCommentsCount('p-adjusted', 7); // what the server held at the comment
        final rig = await _pump(tester, posts: [_post('p-adjusted', commentsCount: 2)]);
        expect(find.text('6'), findsOneWidget);

        // The server has caught up: 7, the same count, so the stored one stays.
        rig.shown.value = [_post('p-adjusted', commentsCount: 7)];
        await _settle(tester);
        expect(PostCardOverrides.commentsCount('p-adjusted'), 7);
        expect(find.text('6'), findsOneWidget);

        // Someone commented: 9, which this viewer sees as 8.
        rig.shown.value = [_post('p-adjusted', commentsCount: 9)];
        await _settle(tester);
        expect(PostCardOverrides.commentsCount('p-adjusted'), isNull);
        expect(find.text('8'), findsOneWidget);
      },
    );

    testWidgets('saved and pinned', (tester) async {
      PostCardOverrides.setSaved('p1', true);
      PostCardOverrides.setPinned('p1', true);
      final rig = await _pump(tester, posts: [_post('p1')]);

      rig.shown.value = [_post('p1', isSaved: true, isPinned: true)];
      await _settle(tester);
      expect(PostCardOverrides.isSaved('p1'), isTrue);
      expect(PostCardOverrides.isPinned('p1'), isTrue);

      rig.shown.value = [_post('p1')];
      await _settle(tester);
      expect(PostCardOverrides.isSaved('p1'), isNull);
      expect(PostCardOverrides.isPinned('p1'), isNull);
    });

    testWidgets('a card reused for another post leaves that post pinned override alone', (
      tester,
    ) async {
      PostCardOverrides.setPinned('p2', true);
      final rig = await _pump(tester, posts: [_post('p1', isPinned: true)]);

      rig.shown.value = [_post('p2')];
      await _settle(tester);

      expect(PostCardOverrides.isPinned('p2'), isTrue);
    });
  });

  group('a save or pin that fails', () {
    testWidgets('save goes back to what it was before the tap, not to the post model', (
      tester,
    ) async {
      // Another screen stored "saved", the model has not caught up; the tap removes it and fails.
      PostCardOverrides.setSaved('p1', true);
      await _pump(tester, posts: [_post('p1')]);
      await _openOptions(tester);
      await tester.tap(find.text('Remove from Saved'));
      await _settle(tester);

      expect(PostCardOverrides.isSaved('p1'), isTrue);
    });

    testWidgets('pin goes back to what it was before the tap, not to the post model', (
      tester,
    ) async {
      PostCardOverrides.setPinned('p1', true);
      await _pump(tester, posts: [_post('p1', authorId: 'viewer-1')]);
      await _openOptions(tester);
      await tester.tap(find.text('Unpin Post'));
      await _settle(tester);

      expect(PostCardOverrides.isPinned('p1'), isTrue);
    });

    for (final pin in [false, true]) {
      testWidgets('with nothing stored before the tap, nothing is stored after the failure '
          '(${pin ? 'pin' : 'save'})', (tester) async {
        await _pump(tester, posts: [_post('p1', authorId: 'viewer-1')]);
        await _openOptions(tester);
        await tester.tap(find.text(pin ? 'Pin Post' : 'Save Post'));
        await _settle(tester);

        expect(PostCardOverrides.length, 0, reason: 'no value of the model is written back');
      });
    }

    for (final pin in [false, true]) {
      testWidgets('does not put the old account value back once the session ended '
          '(${pin ? 'pin' : 'save'})', (tester) async {
        // The account that is leaving had the post pinned or saved. The tap removes it, and its
        // request is the one that fails (the 401 that ends the session fails it too).
        if (pin) {
          PostCardOverrides.setPinned('p1', true);
        } else {
          PostCardOverrides.setSaved('p1', true);
        }
        final rig = await _pump(tester, posts: [_post('p1', authorId: 'viewer-1')]);
        final answer = Completer<void>();
        rig.api.saveOrPinAnswer = answer.future;
        await _openOptions(tester);
        await tester.tap(find.text(pin ? 'Unpin Post' : 'Remove from Saved'));
        await _settle(tester);

        SessionCleanup.run(); // the session ends while the request is on its way
        answer.complete();
        await _settle(tester);

        expect(PostCardOverrides.length, 0, reason: 'nothing of the old account comes back');
      });
    }

    for (final pin in [false, true]) {
      testWidgets(
        'is rolled back even when the card scrolled away first (${pin ? 'pin' : 'save'})',
        (tester) async {
          final rig = await _pump(tester, posts: [_post('p1', authorId: 'viewer-1')]);
          final answer = Completer<void>();
          rig.api.saveOrPinAnswer = answer.future;
          await _openOptions(tester);
          await tester.tap(find.text(pin ? 'Pin Post' : 'Save Post'));
          await _settle(tester);
          final shownNow =
              pin ? PostCardOverrides.isPinned('p1') : PostCardOverrides.isSaved('p1');
          expect(shownNow, isTrue, reason: 'shown at once, before the server answers');

          rig.shown.value = const []; // scrolled away while the request is on its way
          await _settle(tester);
          answer.complete();
          await _settle(tester);

          final afterFailure =
              pin ? PostCardOverrides.isPinned('p1') : PostCardOverrides.isSaved('p1');
          expect(afterFailure, isNull, reason: 'nothing was stored before the tap');
          expect(PostCardOverrides.length, 0);
        },
      );
    }
  });

  group('requests when a card is mounted again', () {
    testWidgets('none of any kind within 60 s, and the available reactions are read once', (
      tester,
    ) async {
      var clock = DateTime(2026, 10, 26, 12);
      ReactionRepository.now = () => clock;
      final rig = await _pump(tester, posts: [_post('p1'), _post('p2')]);
      expect(rig.api.reactionRequests, isNotEmpty, reason: 'the first mount does ask');
      final firstMount = rig.api.requests.length;

      clock = clock.add(const Duration(seconds: 59));
      await _remount(tester, rig, [_post('p1'), _post('p2')]);

      expect(rig.api.requests.skip(firstMount), isEmpty, reason: 'no request of any kind');
      expect(rig.api.availableReactionReads, 1, reason: 'one read for the whole scenario');
    });

    testWidgets(
      'after 60 s one batched request of each kind, plus the latest-reactors read per card',
      (tester) async {
        var clock = DateTime(2026, 10, 26, 12);
        ReactionRepository.now = () => clock;
        final rig = await _pump(tester, posts: [_post('p1'), _post('p2')]);

        final firstMount = rig.api.requests.length;
        clock = clock.add(const Duration(seconds: 61));
        await _remount(tester, rig, [_post('p1'), _post('p2')]);

        final again = rig.api.requests.skip(firstMount).toList();
        expect(again.where((r) => r == 'POST /reactions/bulk-summary'), hasLength(1));
        expect(again.where((r) => r == 'POST /reactions/user-reactions-bulk'), hasLength(1));
        expect(again.where((r) => r == 'GET /v2/reactions/summary'), hasLength(2));
        expect(again, hasLength(4), reason: 'nothing else: the available reactions are kept');
        expect(rig.api.availableReactionReads, 1, reason: 'one read per session, not per mount');
      },
    );

    testWidgets('the author picture of a source with no wider variant is kept for the session', (
      tester,
    ) async {
      var clock = DateTime(2026, 10, 26, 12);
      ReactionRepository.now = () => clock;
      ImageRepository.clock = () => clock;
      final rig = await _pump(tester, posts: [_post('p1', profilePic: 'pic-1')]);
      expect(rig.api.pictureReads, isPositive, reason: 'the first mount does ask');
      final firstMount = rig.api.requests.length;

      // Past the 30 s a missing variant is given to be made, inside the 60 s of the reactions.
      clock = clock.add(const Duration(seconds: 59));
      await _remount(tester, rig, [_post('p1', profilePic: 'pic-1')]);

      expect(rig.api.requests.skip(firstMount), isEmpty, reason: 'no request of any kind');
    });

    testWidgets('a processing video is asked about again only when its poll interval has passed', (
      tester,
    ) async {
      var passed = Duration.zero;
      MultimediaRepository.now = () => DateTime.now().add(passed);
      final video = _post('p1', images: const ['{"id":"vid-0","type":"video"}']);
      final rig = await _pump(tester, posts: [video]);
      expect(rig.api.videoStateReads, 1, reason: 'the first mount asks once');
      final firstMount = rig.api.requests.length;

      await _remount(tester, rig, [video]);

      expect(rig.api.requests.skip(firstMount), isEmpty, reason: 'no request of any kind');

      passed = const Duration(seconds: 2); // the server asked to wait 1.5 s
      await _remount(tester, rig, [video]);

      expect(rig.api.videoStateReads, 2, reason: 'by now the transcode may be done');
    });
  });

  group('media block shape', () {
    // The card is 360 px wide: the block is 336 px wide before its shape is applied.
    Future<double> blockHeight(WidgetTester tester) async {
      await tester.pump();
      // The block eases to its shape (240 ms).
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));
      return tester.getSize(find.byType(UniformMediaContainer)).height;
    }

    setUp(FeedVideoAspectCache.clear);

    testWidgets('takes the shape the post gives for its landscape picture, with no bars at the sides', (
      tester,
    ) async {
      await _pump(
        tester,
        posts: [_post('p1', images: const ['{"id":"pic-1","type":"image","width":1600,"height":900}'])],
      );

      expect(await blockHeight(tester), closeTo(336 * 9 / 16, 0.5));
    });

    testWidgets('takes the shape of a picture when it is learned, and keeps it on the next mount', (
      tester,
    ) async {
      // The picture answers 200 x 200: a square block, not the standard 4:5 one.
      final rig = await _pump(tester, posts: [_post('p1', images: const ['pic-1'])]);
      expect(await blockHeight(tester), closeTo(336, 0.5));

      await _remount(tester, rig, [_post('p1', images: const ['pic-1'])]);
      expect(
        tester.getSize(find.byType(UniformMediaContainer)).height,
        closeTo(336, 0.5),
        reason: 'already that shape on the first frame of the new card',
      );
    });

    testWidgets('a shape remembered from before is used when the picture says nothing', (
      tester,
    ) async {
      FeedVideoAspectCache.put('no-answer', 1.5);
      await _pump(tester, posts: [_post('p1', images: const ['no-answer'])]);

      expect(await blockHeight(tester), closeTo(336 / 1.5, 0.5));
    });

    testWidgets('a block that changes shape eases to it, it does not jump', (tester) async {
      final rig = await _pump(tester, posts: [_post('p1', images: const ['pic-1'])]);
      final before = await blockHeight(tester);
      expect(before, closeTo(336, 0.5));

      rig.shown.value = [
        _post('p1', images: const ['{"id":"pic-2","type":"image","width":1600,"height":900}']),
      ];
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final midway = tester.getSize(find.byType(UniformMediaContainer)).height;

      expect(midway, lessThan(before), reason: 'on its way');
      expect(midway, greaterThan(336 * 9 / 16 + 1), reason: 'not there yet');
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.getSize(find.byType(UniformMediaContainer)).height,
        closeTo(336 * 9 / 16, 0.5),
      );
    });

    testWidgets('a portrait picture keeps the standard 4:5 block, however tall', (tester) async {
      await _pump(
        tester,
        posts: [_post('p1', images: const ['{"id":"tall","type":"image","width":100,"height":1000}'])],
      );

      expect(await blockHeight(tester), closeTo(336 / 0.8, 0.5));
    });

    testWidgets('a wide picture is held to a 1.91:1 block', (tester) async {
      await _pump(
        tester,
        posts: [_post('p1', images: const ['{"id":"wide","type":"image","width":3000,"height":100}'])],
      );

      expect(await blockHeight(tester), closeTo(336 / 1.91, 0.5));
    });

    testWidgets('a portrait picture learned later does not change the block', (tester) async {
      FeedVideoAspectCache.put('no-answer', 0.6);
      await _pump(tester, posts: [_post('p1', images: const ['no-answer'])]);

      expect(await blockHeight(tester), closeTo(336 / 0.8, 0.5));
    });
  });
}
