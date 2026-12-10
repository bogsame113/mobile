# Group-page delete reaches the home feed — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix Bug Rank #16 (Task #2559): a post a moderator deletes from a group page leaves the home feed at once and stays out of later feed pages, instead of lingering until the next reload.

**Architecture:** `GroupDetailPage._deleteCommunityPost` deletes through `PostRepository` directly, so `PostBloc` never learns about it. Add a `PostDeletedExternallyEvent` to `PostBloc` that does the post-delete bookkeeping (`_successfullyDeletedPostIds`, `_recentlyCreatedPosts`, `PostDeletedState`) without a network call, and have the group page send it after its repository delete succeeds. Every surface that already handles `PostDeletedState` (home feed, hashtag page, user posts, profile collection, post detail) then reacts as it does for a card-menu delete.

**Tech Stack:** Flutter/Dart, flutter_bloc, bloc_test (`blocTest`, `MockBloc`, `whenListen`), mocktail, get_it.

**Spec:** `docs/superpowers/specs/2026-11-09-group-delete-home-feed-design.md`

## Global Constraints

- Mobile only. No backend change, no new request, no new `RuntimeFlags` key.
- Branch `bugfix/2559-group-delete-home-feed` from `origin/QA-branch` (`9efb46a`), already created locally with the spec and this plan on it, uncommitted. One PR into `QA-branch` with `workItemRefs` `[{"id": "2559"}]`.
- Line numbers below are at `9efb46a`. Edit by the quoted code, not by number.
- Always pass `--no-pub` to `flutter test` / `flutter analyze` (without it they rewrite `pubspec.lock`).
- Do not run `dart format` on these files: the local Dart formatter disagrees with the repo's style. Keep the code exactly as written here.
- Commits, pushes and the PR only with Ryan's explicit OK for that exact action. No AI attribution trailer or footer in commits or the PR.
- Remove only what this change orphans (repo `CLAUDE.md` "Surgical Changes"). `_onDeletePost` keeps its behaviour exactly.

## Review Focus

- The new event makes no repository call → bloc test 1 verifies `repo.deletePost` is never called; widget test counts exactly one DELETE.
- A non-loaded bloc records the id and emits nothing → bloc test 3.
- The group page's audit write, snackbars and `catch` block are untouched → the diff in `_deleteCommunityPost` is one `if (mounted)` block plus a comment.
- The event reaches `PostBloc` only after the DELETE succeeded; on failure the page's `catch` runs as before and the bloc hears nothing.

## File Structure

- Modify: `lib/features/post/bloc/post_event.dart` — append `PostDeletedExternallyEvent`.
- Modify: `lib/features/post/bloc/post_bloc.dart` — register the handler; split the bookkeeping out of `_onDeletePost` into `_applyPostDeleted`; add `_onPostDeletedExternally`.
- Modify: `test/features/post/bloc/post_bloc_test.dart` — three `blocTest`s appended to the `'Post deletion'` group.
- Modify: `lib/features/group/pages/group_detail_page.dart` — two imports; one block in `_deleteCommunityPost`.
- Create: `test/features/group/pages/group_detail_page_delete_test.dart` — one widget test; harness copies `test/features/post/pages/hashtag_posts_page_post_updates_test.dart` (fake `ApiClient` in GetIt, `MockBloc`s).

---

### Task 1: `PostBloc` learns about a delete made outside it

**Files:**
- Modify: `lib/features/post/bloc/post_event.dart` (append at end of file)
- Modify: `lib/features/post/bloc/post_bloc.dart:132` (handler registration), `:504-535` (`_onDeletePost`)
- Test: `test/features/post/bloc/post_bloc_test.dart:477-594` (`'Post deletion'` group)

**Interfaces:**
- Consumes: `PostDeletedState({required String deletedPostId, required List<Post> updatedPosts})` (lib/features/post/bloc/post_state.dart:210), `_successfullyDeletedPostIds` (Set<String>), `_recentlyCreatedPosts` (Map<String, _RecentlyCreatedPost>).
- Produces: `class PostDeletedExternallyEvent extends PostEvent { final String postId; const PostDeletedExternallyEvent({required this.postId}); }` in `post_event.dart`. Task 2 sends it.

- [ ] **Step 1: Write the failing bloc tests**

In `test/features/post/bloc/post_bloc_test.dart`, inside `group('Post deletion', () {`, after the `'overlapping successful deletes compose from the latest visible list'` test (it ends with `isEmpty,\n        ),\n      ],\n    );`) and before the group's closing `});`, add:

```dart

    blocTest<PostBloc, PostState>(
      'a delete made outside the bloc leaves the visible list without a repository call',
      setUp: () {
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [
                    buildPost(id: 'gone', authorId: 'author-1'),
                    buildPost(id: 'keep-me', authorId: 'author-1'),
                  ],
                  hasNextPage: false,
                ));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const PostDeletedExternallyEvent(postId: 'gone'));
      },
      skip: 2,
      expect: () => [
        isA<PostDeletedState>()
            .having(
              (state) => state.posts.map((post) => post.id),
              'visible post ids after the external delete',
              ['keep-me'],
            )
            .having(
              (state) => state.deletedPostId,
              'deleted post id',
              'gone',
            ),
      ],
      verify: (_) => verifyNever(() => repo.deletePost(any())),
    );

    blocTest<PostBloc, PostState>(
      'a post deleted outside the bloc stays out of the next load',
      setUp: () {
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [
                    buildPost(id: 'gone', authorId: 'author-1'),
                    buildPost(id: 'keep-me', authorId: 'author-1'),
                  ],
                  hasNextPage: false,
                ));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const PostDeletedExternallyEvent(postId: 'gone'));
        await bloc.stream.firstWhere((state) => state is PostDeletedState);
        bloc.add(const LoadPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere(
          (state) => state is PostLoadedState && state is! PostDeletedState,
        );
      },
      verify: (bloc) => expect(
        (bloc.state as PostLoadedState).posts.map((post) => post.id),
        ['keep-me'],
        reason: 'the server still returns the post; the bloc filters it',
      ),
    );

    blocTest<PostBloc, PostState>(
      'a delete made outside the bloc before any load emits nothing and still filters the load',
      setUp: () {
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [
                    buildPost(id: 'gone', authorId: 'author-1'),
                    buildPost(id: 'keep-me', authorId: 'author-1'),
                  ],
                  hasNextPage: false,
                ));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const PostDeletedExternallyEvent(postId: 'gone'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const LoadPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
      },
      expect: () => isNot(contains(isA<PostDeletedState>())),
      verify: (bloc) => expect(
        (bloc.state as PostLoadedState).posts.map((post) => post.id),
        ['keep-me'],
      ),
    );
```

`skip: 2` matches the two states the existing deletion tests skip for the same `LoadPostsEvent(reset: true, showLoading: false)` call.

- [ ] **Step 2: Run the bloc tests to verify they fail**

Run: `flutter test --no-pub test/features/post/bloc/post_bloc_test.dart`
Expected: compile error, `PostDeletedExternallyEvent` is undefined.

- [ ] **Step 3: Add the event**

Append to the end of `lib/features/post/bloc/post_event.dart`:

```dart

/// A post deleted outside this bloc, through the repository directly (the
/// group page's moderator delete). The bloc records it so the home feed
/// drops the post and later pages leave it out; no request is made.
class PostDeletedExternallyEvent extends PostEvent {
  final String postId;

  const PostDeletedExternallyEvent({required this.postId});

  @override
  List<Object?> get props => [postId];
}
```

- [ ] **Step 4: Register the handler and split the bookkeeping**

In `lib/features/post/bloc/post_bloc.dart`, after the line

```dart
    on<DeletePostEvent>(_onDeletePost);
```

add

```dart
    on<PostDeletedExternallyEvent>(_onPostDeletedExternally);
```

Then replace the success half of `_onDeletePost`. The current code is:

```dart
    try {
      await _postRepository.deletePost(event.postId);
      _successfullyDeletedPostIds.add(event.postId);
      _recentlyCreatedPosts.remove(event.postId);

      final currentPosts =
          state is PostLoadedState
              ? (state as PostLoadedState).posts
              : postsBeforeDelete;
      final updatedPosts =
          currentPosts.where((post) => post.id != event.postId).toList();

      emit(
        PostDeletedState(
          deletedPostId: event.postId,
          updatedPosts: updatedPosts,
        ),
      );
    } catch (e) {
```

Change it to:

```dart
    try {
      await _postRepository.deletePost(event.postId);

      final currentPosts =
          state is PostLoadedState
              ? (state as PostLoadedState).posts
              : postsBeforeDelete;
      _applyPostDeleted(event.postId, currentPosts, emit);
    } catch (e) {
```

Leave the `catch` block and `postsBeforeDelete` as they are. Then, directly after `_onDeletePost`'s closing `}` and before `bool _isSuccessfullyDeleted(Post post) =>`, add:

```dart
  /// Bookkeeping for a post that is gone on the server: keep it out of later
  /// pages, forget it as a just-created post, and drop it from the visible
  /// list.
  void _applyPostDeleted(
    String postId,
    List<Post> currentPosts,
    Emitter<PostState> emit,
  ) {
    _successfullyDeletedPostIds.add(postId);
    _recentlyCreatedPosts.remove(postId);
    emit(
      PostDeletedState(
        deletedPostId: postId,
        updatedPosts: currentPosts.where((post) => post.id != postId).toList(),
      ),
    );
  }

  void _onPostDeletedExternally(
    PostDeletedExternallyEvent event,
    Emitter<PostState> emit,
  ) {
    final current = state;
    if (current is! PostLoadedState) {
      // Nothing is on screen to update; the next load filters the id.
      _successfullyDeletedPostIds.add(event.postId);
      _recentlyCreatedPosts.remove(event.postId);
      return;
    }
    _applyPostDeleted(event.postId, current.posts, emit);
  }
```

- [ ] **Step 5: Run the bloc tests to verify they pass**

Run: `flutter test --no-pub test/features/post/bloc/post_bloc_test.dart`
Expected: all tests in the file pass, the three new ones included. The three pre-existing deletion tests must still pass unchanged.

- [ ] **Step 6: Analyze**

Run: `flutter analyze --no-pub --fatal-infos --fatal-warnings lib/features/post/bloc/post_event.dart lib/features/post/bloc/post_bloc.dart test/features/post/bloc/post_bloc_test.dart`
Expected: `No issues found!`

No commit here: the branch is committed once, in Task 3, with Ryan's OK.

---

### Task 2: Group page tells `PostBloc` after its delete

**Files:**
- Modify: `lib/features/group/pages/group_detail_page.dart:29-30` (imports), `:522-540` (`_deleteCommunityPost`)
- Create: `test/features/group/pages/group_detail_page_delete_test.dart`

**Interfaces:**
- Consumes: `PostDeletedExternallyEvent({required String postId})` from Task 1; `PostBloc` is a global `BlocProvider` (lib/main.dart:817), reachable as `context.read<PostBloc>()`; `PostCard`'s "Delete from Community" entry (lib/features/post/widgets/post_card.dart:4273) and its confirm dialog's `Delete` button (:4476) call `onCommunityPostDeleted`.
- Produces: nothing used elsewhere.

- [ ] **Step 1: Write the failing widget test**

Create `test/features/group/pages/group_detail_page_delete_test.dart`:

```dart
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
  _GroupPageApiClient({required this.group, required this.posts})
    : super(baseUrl: 'http://127.0.0.1:9/v1');

  final Map<String, dynamic> group;
  final List<Post> posts;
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
  List<Post> listed,
) async {
  // Tall enough that the header and the first card are built without scrolling.
  tester.view.physicalSize = const Size(360, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final getIt = GetIt.instance;
  await getIt.reset();
  addTearDown(getIt.reset);
  final group = _moderatedGroupJson();
  final api = _GroupPageApiClient(group: group, posts: listed);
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
}
```

If the page shows "Unable to load this community" instead of the card, the fake answered a path differently from what the page asked: print `path` in `_GroupPageApiClient.get` and match the two served paths exactly (`GroupRepository.getGroupById` at lib/features/group/repositories/group_repository.dart:781, `getGroupPosts` at :821). If the card shows but no "Delete from Community" entry, check that `Group.fromJson(_moderatedGroupJson()).canModerate` is true (`CommunityRole.fromString` at lib/features/group/models/community_role.dart:8) and that the viewer id differs from the author id.

- [ ] **Step 2: Run the widget test to verify it fails**

Run: `flutter test --no-pub test/features/group/pages/group_detail_page_delete_test.dart`
Expected: the test reaches the `verify(...)` and fails with mocktail's "No matching calls" for `add(PostDeletedExternallyEvent(postId: p0))`. The DELETE assertion before it passes (the page already deletes). If it fails earlier, fix the harness per the notes under Step 1 before going on: this step is red for the right reason only when the `verify` is what fails.

- [ ] **Step 3: Send the event from the group page**

In `lib/features/group/pages/group_detail_page.dart`, after the import line

```dart
import 'package:veryfyd/features/post/bloc/post_creation_state.dart';
```

add

```dart
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
```

Then in `_deleteCommunityPost`, the current code is:

```dart
  Future<void> _deleteCommunityPost(Post post) async {
    try {
      await PostRepository().deletePost(post.id);
      await _recordCommunityModerationAudit(
        actionType: 'post_deleted',
        post: post,
      );
```

Change it to:

```dart
  Future<void> _deleteCommunityPost(Post post) async {
    try {
      await PostRepository().deletePost(post.id);
      // The delete bypassed PostBloc, so tell it: the home feed drops the
      // post now and keeps it out of later pages (#2559).
      if (mounted) {
        context.read<PostBloc>().add(
          PostDeletedExternallyEvent(postId: post.id),
        );
      }
      await _recordCommunityModerationAudit(
        actionType: 'post_deleted',
        post: post,
      );
```

Everything after that line (the `if (!mounted) return;`, `_handlePostDeleted`, both snackbars, the `catch`) stays as it is.

- [ ] **Step 4: Run the widget test to verify it passes**

Run: `flutter test --no-pub test/features/group/pages/group_detail_page_delete_test.dart`
Expected: 1 test passes.

- [ ] **Step 5: Analyze**

Run: `flutter analyze --no-pub --fatal-infos --fatal-warnings lib/features/group/pages/group_detail_page.dart test/features/group/pages/group_detail_page_delete_test.dart`
Expected: `No issues found!`. The page file starts with `// ignore_for_file: use_build_context_synchronously`, so the `context.read` after the `await` raises nothing; an `unused_import` on `post_event.dart` means the event was not added.

- [ ] **Step 6: Fallback, only if the harness cannot be made to render the card**

If after two honest attempts at Step 1's notes the page still does not render a `PostCard` with the "Delete from Community" entry, delete `test/features/group/pages/group_detail_page_delete_test.dart`, keep Steps 3 and 5, and record in the PR description (Task 3) that the page change is covered by a device reproduction: open a community you moderate, delete another member's post, return to Home (Recent or Community tab), and the post is gone without a refresh. The bloc tests from Task 1 stand regardless.

---

### Task 3: Verification, adversarial loop, PR

**Files:**
- No new files. Reads the whole diff.

- [ ] **Step 1: Run the four touched test files together**

Run: `flutter test --no-pub test/features/post/bloc/post_bloc_test.dart test/features/group/pages/group_detail_page_delete_test.dart test/features/post/pages/hashtag_posts_page_post_updates_test.dart test/features/post/widgets/post_card_remount_test.dart`
Expected: everything passes except the seven "media block shape" tests in `post_card_remount_test.dart`, which fail on `QA-branch` too (baseline note from 2026-11-06).

- [ ] **Step 2: Run the whole suite and compare failing names against the base**

On the branch (the two Clipboard tests hang locally, so they are excluded):

```bash
find test -name "*_test.dart" | grep -v -E "account_settings_support_test.dart|login_page_contact_support_test.dart" | xargs flutter test --no-pub > "$SCRATCH/2559-branch.txt" 2>&1; grep -E "\[E\]$" "$SCRATCH/2559-branch.txt" | sort -u > "$SCRATCH/2559-branch-failures.txt"
```

Base, in a scratch copy of `origin/QA-branch` (the copy needs the repo's native-assets hook build, an empty `.env`, and the `.dart_tool`):

```bash
mkdir -p "$SCRATCH/base" && git archive origin/QA-branch | tar -x -C "$SCRATCH/base" && cp -R .dart_tool "$SCRATCH/base/.dart_tool" && rm -rf "$SCRATCH/base/.dart_tool/hooks_runner" && ln -s "$PWD/.dart_tool/hooks_runner" "$SCRATCH/base/.dart_tool/hooks_runner" && : > "$SCRATCH/base/.env"
(cd "$SCRATCH/base" && find test -name "*_test.dart" | grep -v -E "account_settings_support_test.dart|login_page_contact_support_test.dart" | xargs flutter test --no-pub > "$SCRATCH/2559-base.txt" 2>&1; grep -E "\[E\]$" "$SCRATCH/2559-base.txt" | sort -u > "$SCRATCH/2559-base-failures.txt")
comm -13 "$SCRATCH/2559-base-failures.txt" "$SCRATCH/2559-branch-failures.txt"
```

`$SCRATCH` is the session scratchpad directory. Expected: `comm` prints nothing. A line of the form `loading … [E]` ("Dart compiler exited unexpectedly") is the one-file-at-a-time compiler flake: rerun that file alone before calling it a regression. The 47 `home_page_header_visibility_test.dart` failures are on the base too.

- [ ] **Step 3: Adversarial loop**

Spawn a fresh adversarial agent with the diff, the repo `CLAUDE.md`, the spec and this plan. Brief it to assume the change is wrong and look for: `_onPostDeletedExternally` on each `PostState` subclass (`PostInitialState`, `PostLoadingState`, `PostRefreshingState`, `PostDeleteErrorState`, which is a `PostLoadedState`), a delete of a post not in the bloc's list, an id already in `_successfullyDeletedPostIds`, the event arriving while a `LoadPostsEvent` is in flight, a second "Post deleted" banner from `PostCard`'s listener, the home page's `PostBloc` listener and `buildWhen`, the hashtag/user-posts/profile/post-detail listeners, the group page's failure path (DELETE throws: no event, error snackbar as before), and any new request. It runs the tests rather than reasoning about them. Fix every finding, then spawn a **new** agent. The loop clears when an agent returns zero findings on untouched code. After 2–3 passes with no production defect, close any test gaps and ask Ryan instead of looping on.

- [ ] **Step 4: Commit, only with Ryan's explicit OK**

Ask Ryan. On his yes:

```bash
git add lib/features/post/bloc/post_event.dart lib/features/post/bloc/post_bloc.dart test/features/post/bloc/post_bloc_test.dart lib/features/group/pages/group_detail_page.dart test/features/group/pages/group_detail_page_delete_test.dart docs/superpowers/specs/2026-11-09-group-delete-home-feed-design.md docs/superpowers/plans/2026-11-09-group-delete-home-feed.md
git commit -m "#2559 Group page delete reaches the home feed through PostBloc"
git log -1 --format='%an <%ae>'
```

The last line must print Ryan's name and `ryan_borromeo@veryfyd.com`; if not, stop and tell him before anything else. No `Co-Authored-By` or "Generated with" line.

- [ ] **Step 5: Push and open the PR, only with Ryan's explicit OK**

On his yes: `git push -u origin bugfix/2559-group-delete-home-feed`, then create the PR over the Azure DevOps REST API (the cached git credential for `dev.azure.com` as Basic auth, passed through a `curl -K -` config heredoc so the token never lands in argv): `POST https://dev.azure.com/VeryfydDevelopment/Veryfyd/_apis/git/repositories/veryfyd_mobile/pullrequests?api-version=7.0` with `sourceRefName` `refs/heads/bugfix/2559-group-delete-home-feed`, `targetRefName` `refs/heads/QA-branch`, `workItemRefs` `[{"id": "2559"}]`, title `#2559 Group page delete reaches the home feed through PostBloc`, and this description (under 4000 characters):

```markdown
## What

Bug Rank #16 (#2559): a post a moderator deleted from a group page stayed in the home feed until the next reload. `GroupDetailPage._deleteCommunityPost` deletes through `PostRepository` directly, so `PostBloc` never added the id to `_successfullyDeletedPostIds` and the feed kept the post.

- `PostBloc` gets a `PostDeletedExternallyEvent(postId)`: no request; it records the id, forgets it as a just-created post and emits `PostDeletedState` with the id filtered out of the visible list. On a bloc that is not in a loaded state it only records the id (nothing to update; the next load filters it). The bookkeeping is shared with `DeletePostEvent` through `_applyPostDeleted`; `DeletePostEvent` behaves exactly as before.
- The group page sends the event right after its DELETE succeeds. Audit write, snackbars and the failure path are unchanged.
- Hashtag page, user posts, profile post collection and post detail already handle `PostDeletedState`, so they drop the post too. `PostCard`'s own listener ignores it (`_isDeletingPost` is false), so there is no second banner.

Requests: adds 0. A community delete still makes one DELETE and one audit POST.

Only a moderator deleting another member's post was affected: the own-post "Delete" entry already went through `DeletePostEvent`.

## Tests

- `post_bloc_test.dart`: external delete leaves the visible list without a repository call; the post stays out of the next load; before any load, nothing is emitted and the load is still filtered.
- New `group_detail_page_delete_test.dart`: moderator deletes another member's post from the card menu; one DELETE, `PostBloc` receives the event, the card leaves the page. Fails on QA-branch (9efb46a), passes with the fix.
- `flutter analyze --no-pub --fatal-infos --fatal-warnings` on the touched files: no issues.
- Whole suite (two Clipboard tests that hang locally excluded): no test fails on this branch that passes on QA-branch.
- Adversarial review (repo CLAUDE.md loop): zero findings.

## Known, out of scope

- `DeletePostEvent` still emits an empty `PostDeletedState` when the bloc is not in a loaded state (pre-existing; the new event does not).
- Hide, lock, pin and comments toggles on the group page also bypass `PostBloc`; they do not remove a post from Home.
```

If Step 6 of Task 2 was taken, replace the widget-test bullet with the device reproduction note. Do not re-POST if parsing the create response fails: look the PR up with `GET .../pullrequests?searchCriteria.sourceRefName=refs/heads/bugfix/2559-group-delete-home-feed&searchCriteria.status=all&api-version=7.0`. `veryfyd_mobile` PRs into `QA-branch` are gated by minimum reviewers, required reviewers (Dindo V. Reyes auto-added), comment requirements and work item linking; there is no PR build.

---

## Self-review

- Spec coverage: `PostBloc` event, helper and non-loaded branch → Task 1; group page line and imports → Task 2; bloc tests 1–3 → Task 1 Step 1; widget test and its fallback → Task 2 Steps 1 and 6; analyze, suite comparison, adversarial loop, PR with `workItemRefs`, no commit without OK → Task 3.
- Placeholders: none. Every code step carries its code.
- Names: `PostDeletedExternallyEvent({required String postId})` in Tasks 1, 2 and the PR body; `_applyPostDeleted(String, List<Post>, Emitter<PostState>)` and `_onPostDeletedExternally` in Task 1 and the adversarial brief; `_GroupPageApiClient.deleted` read as `page.api.deleted` in the test.
