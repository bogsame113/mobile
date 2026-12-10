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
import 'package:veryfyd/features/post/pages/saved_posts_page.dart';
import 'package:veryfyd/features/post/widgets/post_card_overrides.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _MockPostBloc extends MockBloc<PostEvent, PostState> implements PostBloc {}

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class _MockReactionBloc extends MockBloc<ReactionEvent, ReactionState> implements ReactionBloc {}

class _MockCommentBloc extends MockBloc<CommentEvent, CommentState> implements CommentBloc {}

/// Answers the Saved list with [posts], and holds every unsave until [release] before answering
/// "not saved"; everything else the cards ask for fails like a dropped connection.
class _SavedListApiClient extends ApiClient {
  _SavedListApiClient(this.posts) : super(baseUrl: 'http://127.0.0.1:9/v1');

  final List<Post> posts;
  final List<String> unsaves = [];
  final Completer<void> _release = Completer<void>();

  void release() => _release.complete();

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    if (path != '/post/posts/saved') throw DioException(requestOptions: RequestOptions(path: path));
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

  @override
  Future<Response> delete(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    final unsave = RegExp(r'^/post/posts/([^/]+)/save$').firstMatch(path);
    if (unsave == null) throw DioException(requestOptions: RequestOptions(path: path));
    unsaves.add(path);
    await _release.future;
    return Response<dynamic>(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: {'postId': unsave.group(1), 'isSaved': false},
    );
  }
}

Post _post(String id) => Post(
  id: id,
  title: '',
  content: 'Hello world $id',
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
  isSaved: true,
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

/// Pumps [home] for a signed-in viewer whose Saved list is [saved].
Future<_SavedListApiClient> _pumpApp(WidgetTester tester, Widget home, List<Post> saved) async {
  tester.view.physicalSize = const Size(360, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final getIt = GetIt.instance;
  await getIt.reset();
  addTearDown(getIt.reset);
  final api = _SavedListApiClient(saved);
  getIt.registerSingleton<ApiClient>(api);
  getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());
  final postBloc = _MockPostBloc();
  whenListen(
    postBloc,
    const Stream<PostState>.empty(),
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
        child: MaterialApp(home: home),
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


/// Taps "Remove from Saved" on the first card.
Future<void> _unsaveFirstCard(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_horiz).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.text('Remove from Saved'));
  await _settle(tester); // the sheet closes at once; the request goes on
}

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

  setUp(PostCardOverrides.clear);
  tearDown(PostCardOverrides.clear);

  testWidgets('an unsave answered after its card left the list still drops the post from it', (
    tester,
  ) async {
    final api = await _pumpApp(
      tester,
      const SavedPostsPage(),
      [for (var i = 0; i < 10; i++) _post('p$i')],
    );
    expect(find.byKey(const ValueKey('saved_post_p0')), findsOneWidget);

    await _unsaveFirstCard(tester);
    expect(api.unsaves, ['/post/posts/p0/save']);
    // The user flings the list on while the server thinks: the first card leaves the cache extent
    // and is disposed.
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await _settle(tester);
    expect(
      find.byKey(const ValueKey('saved_post_p0'), skipOffstage: false),
      findsNothing,
      reason: 'the card of the post is gone',
    );

    api.release();
    await _settle(tester);
    await tester.drag(find.byType(ListView), const Offset(0, 6000)); // back to the top
    await _settle(tester);

    expect(
      find.byKey(const ValueKey('saved_post_p0'), skipOffstage: false),
      findsNothing,
      reason: 'the post that was unsaved leaves the Saved list',
    );
    expect(find.byKey(const ValueKey('saved_post_p1')), findsOneWidget);
  });

  testWidgets('an unsave answered after the Saved page was left is kept, not undone', (
    tester,
  ) async {
    final api = await _pumpApp(
      tester,
      Builder(
        builder:
            (context) => TextButton(
              onPressed:
                  () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute<void>(builder: (_) => const SavedPostsPage())),
              child: const Text('Open saved posts'),
            ),
      ),
      [for (var i = 0; i < 3; i++) _post('p$i')],
    );
    await tester.tap(find.text('Open saved posts'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('saved_post_p0')), findsOneWidget);

    await _unsaveFirstCard(tester);
    expect(api.unsaves, ['/post/posts/p0/save']);
    await tester.pageBack(); // the user leaves the page: its cards are disposed with it
    await tester.pump();
    await tester.pump(const Duration(seconds: 2)); // the route is gone once it has slid out
    expect(find.byType(SavedPostsPage, skipOffstage: false), findsNothing);

    api.release();
    // The card of a page that is gone still records the answer. The page must not be told after
    // it was disposed (its setState would throw, which the card takes for a failed request and
    // undoes the unsave).
    await _settle(tester);

    expect(PostCardOverrides.isSaved('p0'), isFalse, reason: 'the server answered: not saved');
    expect(tester.takeException(), isNull);
  });
}
