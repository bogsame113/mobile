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
import 'package:veryfyd/data/models/auth_models.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/bloc/comment_state.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/pages/hashtag_posts_page.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/widgets/post_card_overrides.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _MockPostBloc extends MockBloc<PostEvent, PostState> implements PostBloc {}

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class _MockReactionBloc extends MockBloc<ReactionEvent, ReactionState> implements ReactionBloc {}

class _MockCommentBloc extends MockBloc<CommentEvent, CommentState> implements CommentBloc {}

/// Answers the hashtag list (`GET /post/posts`) with [posts] and counts those calls; everything
/// else the cards ask for fails like a dropped connection.
class _HashtagListApiClient extends ApiClient {
  _HashtagListApiClient(this.posts) : super(baseUrl: 'http://127.0.0.1:9/v1');

  final List<Post> posts;
  int listCalls = 0;

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    if (path != '/post/posts') throw DioException(requestOptions: RequestOptions(path: path));
    listCalls++;
    return Response<dynamic>(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data:
          PaginatedPostsResponse(
            items: posts,
            currentPage: 1,
            pageSize: 10,
            totalCount: posts.length,
            totalPages: 1,
            hasPreviousPage: false,
            hasNextPage: false,
          ).toJson(),
    );
  }

  @override
  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async => throw DioException(requestOptions: RequestOptions(path: path));
}

Post _post(String id, {String? content}) => Post(
  id: id,
  title: '',
  content: content ?? 'Original text $id #flutter',
  publishedAt: DateTime(2026, 1, 1),
  totalPostReactions: 0,
  like: 0,
  love: 0,
  funny: 0,
  sad: 0,
  commentsCount: 0,
  tags: const [],
  images: const [],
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

/// Pumps the `#flutter` hashtag page for a signed-in viewer. The page lists [listed]; states
/// added to [postStates] reach it as PostBloc states.
Future<_HashtagListApiClient> _pumpPage(
  WidgetTester tester,
  List<Post> listed,
  StreamController<PostState> postStates,
) async {
  tester.view.physicalSize = const Size(360, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final getIt = GetIt.instance;
  await getIt.reset();
  addTearDown(getIt.reset);
  final api = _HashtagListApiClient(listed);
  getIt.registerSingleton<ApiClient>(api);
  getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());
  final postBloc = _MockPostBloc();
  whenListen(
    postBloc,
    postStates.stream,
    initialState: const PostLoadedState(posts: []),
  );
  final authBloc = _MockAuthBloc();
  whenListen(
    authBloc,
    const Stream<AuthState>.empty(),
    initialState: const AuthAuthenticatedState(
      capabilities: AuthCapabilities(canLikeAndShare: true),
    ),
  );
  final reactionBloc = _MockReactionBloc();
  whenListen(
    reactionBloc,
    const Stream<ReactionState>.empty(),
    initialState: ReactionInitialState(),
  );
  final commentBloc = _MockCommentBloc();
  whenListen(commentBloc, const Stream<CommentState>.empty(), initialState: CommentInitialState());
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
        child: const MaterialApp(home: HashtagPostsPage(hashtag: 'flutter')),
      ),
    ),
  );
  await _settle(tester);
  return api;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Finder _text(String text) => find.textContaining(text, findRichText: true);

void main() {
  final reportException = reportTestException;

  setUpAll(() {
    // Pictures and videos reach for plugins the test has not.
    reportTestException = (details, description) {
      if (details.exception is MissingPluginException) return;
      reportException(details, description);
    };
  });

  tearDownAll(() => reportTestException = reportException);

  setUp(() async {
    PostCardOverrides.clear();
    // The repository caches the first page in a static cache: start every test from the server.
    await PostRepository.clearCache();
  });
  tearDown(PostCardOverrides.clear);

  testWidgets('an edit saved elsewhere shows its new text on the hashtag page without a reload', (
    tester,
  ) async {
    final postStates = StreamController<PostState>.broadcast();
    addTearDown(postStates.close);
    final api = await _pumpPage(tester, [_post('p0'), _post('p1')], postStates);
    expect(_text('Original text p0'), findsOneWidget);
    expect(api.listCalls, 1);

    postStates.add(
      PostUpdatedState(updatedPost: _post('p0', content: 'Edited text p0 #flutter')),
    );
    await _settle(tester);

    expect(_text('Edited text p0'), findsOneWidget);
    expect(_text('Original text p0'), findsNothing);
    expect(_text('Original text p1'), findsOneWidget, reason: 'other posts are untouched');
    expect(api.listCalls, 1, reason: 'the edit is applied in place, with no new request');
  });

  testWidgets('a post deleted elsewhere leaves the hashtag page', (tester) async {
    final postStates = StreamController<PostState>.broadcast();
    addTearDown(postStates.close);
    await _pumpPage(tester, [_post('p0'), _post('p1')], postStates);
    expect(find.byKey(const ValueKey('hashtag_post_p0')), findsOneWidget);

    postStates.add(const PostDeletedState(deletedPostId: 'p0', updatedPosts: []));
    await _settle(tester);

    expect(find.byKey(const ValueKey('hashtag_post_p0')), findsNothing);
    expect(find.byKey(const ValueKey('hashtag_post_p1')), findsOneWidget);
  });

  testWidgets('an edit of a post not on the hashtag page adds nothing to it', (tester) async {
    final postStates = StreamController<PostState>.broadcast();
    addTearDown(postStates.close);
    final api = await _pumpPage(tester, [_post('p0')], postStates);

    postStates.add(
      PostUpdatedState(updatedPost: _post('other', content: 'Unrelated post #flutter')),
    );
    await _settle(tester);

    expect(find.byKey(const ValueKey('hashtag_post_other')), findsNothing);
    expect(_text('Unrelated post'), findsNothing);
    expect(find.byKey(const ValueKey('hashtag_post_p0')), findsOneWidget);
    expect(api.listCalls, 1);
  });
}
