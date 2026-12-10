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
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/models/auth_models.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/repositories/comment_repository.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/features/post/widgets/post_card_overrides.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/media/repositories/multimedia_repository.dart';

class _MockPostBloc extends MockBloc<PostEvent, PostState>
    implements PostBloc {}

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState>
    implements AuthBloc {}

class _MockCommentRepository extends Mock implements CommentRepository {}

/// Answers the reads a feed card makes on mount like the server does, and
/// records the paths and bodies it is asked to POST.
class _RecordingApiClient extends ApiClient {
  _RecordingApiClient() : super(baseUrl: 'http://127.0.0.1:9/v1');

  final postedPaths = <String>[];
  final postedBodies = <Map<String, dynamic>>[];

  Response<dynamic> _ok(String path, dynamic data) => Response<dynamic>(
    requestOptions: RequestOptions(path: path),
    statusCode: 200,
    data: data,
  );

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    if (path == '/v2/reactions/summary') {
      return _ok(path, const [
        {'reaction_id': 'like', 'emoji': '👍', 'count': 3},
      ]);
    }
    if (path == '/reactions/available') {
      return _ok(path, [
        {'id': 'like', 'name': 'like'},
        {'id': 'love', 'name': 'love'},
      ]);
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
    postedPaths.add(path);
    if (data is Map<String, dynamic>) postedBodies.add({'path': path, ...data});
    final items = data is List ? data : const [];
    if (path == '/reactions/bulk-summary') {
      return _ok(path, [
        for (final item in items)
          {
            'content_type': item['content_type'],
            'content_id': item['content_id'],
            'reactions': const [
              {'reaction_id': 'like', 'emoji': '👍', 'count': 3},
            ],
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
    throw DioException(requestOptions: RequestOptions(path: path));
  }
}

Post _post(String id) {
  return Post(
    id: id,
    title: '',
    content: 'Hello world',
    publishedAt: DateTime(2026, 1, 1),
    totalPostReactions: 3,
    like: 3,
    love: 0,
    funny: 0,
    sad: 0,
    commentsCount: 2,
    tags: const [],
    images: const [],
    privacy: PostPrivacy.public,
    createdAt: DateTime(2026, 1, 1),
    author: Author(
      id: 'author-1',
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

/// Pumps a real verified [PostCard] for a viewer who may share.
Future<_RecordingApiClient> _pump(WidgetTester tester, Post post) async {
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
    const AuthAuthenticatedState(
      capabilities: AuthCapabilities(canLikeAndShare: true),
    ),
  );
  final reactionBloc = ReactionBloc(
    reactionRepository: ReactionRepository(apiClient: api),
  );
  addTearDown(reactionBloc.close);
  final commentBloc = CommentBloc(commentRepository: _MockCommentRepository());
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
          BlocProvider<PostBloc>.value(value: postBloc),
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<ReactionBloc>.value(value: reactionBloc),
          BlocProvider<CommentBloc>.value(value: commentBloc),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PostCard(post: post, isVerified: true),
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return api;
}

/// Long enough for the 40 ms window the reaction reads are batched in, and for what follows it.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

List<String> shareEventPaths(List<String> paths) =>
    paths.where((p) => p.contains('/share-events')).toList();

/// The viewer opens the share sheet of the card and taps [option].
Future<void> _shareVia(WidgetTester tester, String option) async {
  await tester.tap(find.byIcon(Icons.send_rounded));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.tap(find.text(option));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  final reportException = reportTestException;

  setUpAll(() {
    registerFallbackValue(const LoadPostsEvent());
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
    ReactionRepository.clearSummaryCache();
    ImageRepository.clearAllCache();
    MultimediaRepository.clearPlaybackCache();
    PostCardOverrides.clear();
  });

  for (final option in ['Send in Message', 'Share to a Group']) {
    testWidgets('"$option" shows coming soon and records no share event', (
      tester,
    ) async {
      final api = await _pump(tester, _post('p1'));
      await _shareVia(tester, option);

      expect(find.text('Feature coming soon'), findsOneWidget);
      expect(shareEventPaths(api.postedPaths), isEmpty);
    });
  }

  testWidgets('"Copy Link" still records a share event', (tester) async {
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
    final api = await _pump(tester, _post('p1'));
    await _shareVia(tester, 'Copy Link');

    expect(shareEventPaths(api.postedPaths), hasLength(1));
    final shareTypes = api.postedBodies
        .where((b) => (b['path'] as String).contains('/share-events'))
        .map((b) => b['shareType']);
    expect(shareTypes, ['copy_link']);
  });
}
