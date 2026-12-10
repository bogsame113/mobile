import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/theme_service.dart';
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

class _MockPostBloc extends MockBloc<PostEvent, PostState>
    implements PostBloc {}

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState>
    implements AuthBloc {}

class _MockCommentRepository extends Mock implements CommentRepository {}

/// Every request fails: the card under test needs none of them.
class _OfflineApiClient extends ApiClient {
  _OfflineApiClient() : super(baseUrl: 'http://127.0.0.1:9/v1');

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async => throw DioException(requestOptions: RequestOptions(path: path));

  @override
  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async => throw DioException(requestOptions: RequestOptions(path: path));
}

Post _post(String content, {int commentsCount = 0}) => Post(
  id: 'p1',
  title: '',
  content: content,
  publishedAt: DateTime(2026, 1, 1),
  totalPostReactions: 0,
  like: 0,
  love: 0,
  funny: 0,
  sad: 0,
  commentsCount: commentsCount,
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
      id: 'profile-1',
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

/// About 200 characters: four lines on a wide screen, a dozen on a narrow one
/// (the test font is as wide as it is tall).
final _medium = List.filled(33, 'lorem').join(' ');

/// Long enough to overflow five lines on any screen.
final _long = List.filled(400, 'lorem').join(' ');

Future<ValueNotifier<Post>> _pump(WidgetTester tester, Post first) async {
  SharedPreferences.setMockInitialValues({});
  final getIt = GetIt.instance;
  await getIt.reset();
  addTearDown(getIt.reset);
  final api = _OfflineApiClient();
  getIt.registerSingleton<ApiClient>(api);
  getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());

  final postBloc = _MockPostBloc();
  whenListen(
    postBloc,
    const Stream<PostState>.empty(),
    initialState: const PostLoadedState(posts: []),
  );
  final reactionBloc = ReactionBloc(
    reactionRepository: ReactionRepository(apiClient: api),
  );
  addTearDown(reactionBloc.close);
  final commentBloc = CommentBloc(commentRepository: _MockCommentRepository());
  addTearDown(commentBloc.close);
  final authBloc = _MockAuthBloc();
  when(() => authBloc.state).thenReturn(AuthInitialState());
  final users =
      UserProvider()..setUser(
        UserFullProfile(
          id: 'viewer-1',
          workplaces: [],
          educationalBackgrounds: [],
          contactInformations: [],
        ),
      );
  final post = ValueNotifier<Post>(first);
  addTearDown(post.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeService>.value(value: ThemeService.instance),
        ChangeNotifierProvider<UserProvider>.value(value: users),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<PostBloc>.value(value: postBloc),
          BlocProvider<ReactionBloc>.value(value: reactionBloc),
          BlocProvider<CommentBloc>.value(value: commentBloc),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<Post>(
              valueListenable: post,
              builder:
                  (_, post, _) => SingleChildScrollView(
                    child: Column(children: [PostCard(post: post)]),
                  ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  return post;
}

void main() {
  setUp(() {
    PostCardOverrides.clear();
    ReactionRepository.clearSummaryCache();
  });
  tearDown(() {
    PostCardOverrides.clear();
    ReactionRepository.clearSummaryCache();
  });

  // The card remembers whether its caption overflows, so a rebuild that changes
  // neither the text nor the width does not lay the text out
  // again. The answer must still follow both.
  group('See more follows the caption and the width', () {
    final seeMore = find.text('See more');

    void size(WidgetTester tester, double width) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets('a long caption is cut, and stays cut when the card rebuilds', (
      tester,
    ) async {
      size(tester, 360);
      final post = await _pump(tester, _post(_long));
      expect(seeMore, findsOneWidget);

      // Same caption, another count: the card is built again.
      post.value = _post(_long, commentsCount: 5);
      await tester.pump();
      expect(seeMore, findsOneWidget);
    });

    testWidgets('a new caption is measured, not answered from the old one', (
      tester,
    ) async {
      size(tester, 360);
      final post = await _pump(tester, _post(_long));
      expect(seeMore, findsOneWidget);

      post.value = _post('Short caption');
      await tester.pump();
      expect(seeMore, findsNothing);

      post.value = _post(_long);
      await tester.pump();
      expect(seeMore, findsOneWidget);
    });

    testWidgets('the same caption is measured again at another width', (
      tester,
    ) async {
      size(tester, 1000);
      await _pump(tester, _post(_medium));
      expect(seeMore, findsNothing);

      size(tester, 360);
      await tester.pump();
      await tester.pump();
      expect(seeMore, findsOneWidget);

      size(tester, 1000);
      await tester.pump();
      await tester.pump();
      expect(seeMore, findsNothing);
    });
  });
}
