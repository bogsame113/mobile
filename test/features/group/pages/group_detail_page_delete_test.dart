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
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/bloc/comment_state.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/pages/group_detail_page.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_creation_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_creation_event.dart';
import 'package:veryfyd/features/post/bloc/post_creation_state.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/features/post/widgets/post_card_overrides.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _MockPostBloc extends MockBloc<PostEvent, PostState> implements PostBloc {}

class _MockPostCreationBloc extends MockBloc<PostCreationEvent, PostCreationState>
    implements PostCreationBloc {}

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class _MockReactionBloc extends MockBloc<ReactionEvent, ReactionState> implements ReactionBloc {}

class _MockCommentBloc extends MockBloc<CommentEvent, CommentState> implements CommentBloc {}

/// Answers the group (`GET /connection/organizations/g1`) and its posts
/// (`GET /post/posts/groups/g1`), records every DELETE, and fails everything
/// else like a dropped connection: the page treats members, top members and
/// pending posts as empty, and swallows the audit write.
class _GroupPageApiClient extends ApiClient {
  _GroupPageApiClient({required this.group, required this.posts, this.failDelete = false})
    : super(baseUrl: 'http://127.0.0.1:9/v1');

  final Map<String, dynamic> group;
  final List<Post> posts;
  final bool failDelete;
  final List<String> deleted = <String>[];

  Response<dynamic> _ok(String path, Object data) => Response<dynamic>(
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
    if (path == '/connection/organizations/g1') return _ok(path, group);
    if (path == '/post/posts/groups/g1') {
      return _ok(
        path,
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
    throw DioException(requestOptions: RequestOptions(path: path));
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
    deleted.add(path);
    if (failDelete) throw DioException(requestOptions: RequestOptions(path: path));
    return _ok(path, const <String, dynamic>{});
  }
}

/// A public community the viewer moderates but did not create, so
/// `Group.canModerate` is true and `canAdministrate` is false (no connections load).
Map<String, dynamic> _moderatedGroupJson() => <String, dynamic>{
  'id': 'g1',
  'name': 'Test Community',
  'description': '',
  'coverPhotoUrl': '',
  'accessType': 'public',
  'createdAt': '2026-01-01T00:00:00Z',
  'creator': <String, dynamic>{
    'id': 'creator-1',
    'firstName': 'Cora',
    'lastName': 'Creator',
    'email': 'cora@example.com',
    'profilePic': '',
  },
  'memberCount': 3,
  'pendingJoinRequestCount': 0,
  'isCreator': false,
  'isJoined': true,
  'isJoinRequestPending': false,
  'currentUserRole': 'moderator',
};

/// A post by another member (the viewer is `viewer-1`), so the card offers
/// "Delete from Community" rather than the own-post "Delete".
Post _post(String id) => Post(
  id: id,
  title: '',
  content: 'Community post $id',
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

Future<({_GroupPageApiClient api, _MockPostBloc postBloc})> _pumpPage(
  WidgetTester tester,
  List<Post> listed, {
  bool failDelete = false,
}) async {
  // Tall enough that the header and the first card are built without scrolling.
  tester.view.physicalSize = const Size(360, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final getIt = GetIt.instance;
  await getIt.reset();
  addTearDown(getIt.reset);
  final group = _moderatedGroupJson();
  final api = _GroupPageApiClient(group: group, posts: listed, failDelete: failDelete);
  getIt.registerSingleton<ApiClient>(api);
  getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());
  final postBloc = _MockPostBloc();
  whenListen(
    postBloc,
    const Stream<PostState>.empty(),
    initialState: const PostLoadedState(posts: []),
  );
  final postCreationBloc = _MockPostCreationBloc();
  whenListen(
    postCreationBloc,
    const Stream<PostCreationState>.empty(),
    initialState: const PostCreationIdle(),
  );
  final authBloc = _MockAuthBloc();
  whenListen(
    authBloc,
    const Stream<AuthState>.empty(),
    initialState: const AuthAuthenticatedState(
      capabilities: AuthCapabilities(
        canLikeAndShare: true,
        canViewNetworksAndGroups: true,
      ),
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
          BlocProvider<PostCreationBloc>.value(value: postCreationBloc),
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<ReactionBloc>.value(value: reactionBloc),
          BlocProvider<CommentBloc>.value(value: commentBloc),
        ],
        child: MaterialApp(home: GroupDetailPage(group: Group.fromJson(group))),
      ),
    ),
  );
  await _settle(tester);
  return (api: api, postBloc: postBloc);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  final reportException = reportTestException;

  setUpAll(() {
    registerFallbackValue(const PostDeletedExternallyEvent(postId: 'fallback'));
    // Pictures and videos reach for plugins the test has not.
    reportTestException = (details, description) {
      if (details.exception is MissingPluginException) return;
      reportException(details, description);
    };
  });

  tearDownAll(() => reportTestException = reportException);

  setUp(() async {
    PostCardOverrides.clear();
    // The repository caches first pages in a static cache: start every test from the server.
    await PostRepository.clearCache();
  });
  tearDown(PostCardOverrides.clear);

  testWidgets("deleting another member's post from the community tells PostBloc", (
    tester,
  ) async {
    final page = await _pumpPage(tester, [_post('p0')]);
    expect(find.byType(PostCard), findsOneWidget);
    expect(find.text('Community post p0'), findsOneWidget);

    await tester.tap(
      find.descendant(of: find.byType(PostCard), matching: find.byIcon(Icons.more_horiz)).first,
    );
    await _settle(tester);
    await tester.ensureVisible(find.text('Delete from Community'));
    await tester.tap(find.text('Delete from Community'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await _settle(tester);

    expect(page.api.deleted, ['/post/posts/p0'], reason: 'one DELETE, no retry');
    verify(
      () => page.postBloc.add(const PostDeletedExternallyEvent(postId: 'p0')),
    ).called(1);
    expect(find.byType(PostCard), findsNothing, reason: 'the page removes the card itself');
  });

  testWidgets('a failed community delete tells PostBloc nothing and keeps the card', (
    tester,
  ) async {
    final page = await _pumpPage(tester, [_post('p0')], failDelete: true);

    await tester.tap(
      find.descendant(of: find.byType(PostCard), matching: find.byIcon(Icons.more_horiz)).first,
    );
    await _settle(tester);
    await tester.ensureVisible(find.text('Delete from Community'));
    await tester.tap(find.text('Delete from Community'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await _settle(tester);

    expect(page.api.deleted, ['/post/posts/p0'], reason: 'one DELETE, no retry');
    verifyNever(() => page.postBloc.add(any()));
    expect(find.byType(PostCard), findsOneWidget);
    expect(find.textContaining('Failed to delete post'), findsOneWidget);
  });
}
