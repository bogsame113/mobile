# Hashtag page applies post edits and deletes — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix Bug Rank #15 (Task #2558): after a post is edited, `HashtagPostsPage` shows the new text without a pull-to-refresh, and a post deleted elsewhere leaves the page.

**Architecture:** `HashtagPostsPage` keeps its own `_posts` list loaded from `PostRepository`. Wrap the page in a `BlocListener<PostBloc, PostState>` that reacts only to states about a listed post. `PostUpdatedState` swaps the listed post for `state.updatedPost` in place; `PostDeletedState` reuses the existing `_handlePostDeleted`. `PostCard.didUpdateWidget` already redraws when `post.content` changes.

**Tech Stack:** Flutter/Dart, flutter_bloc, bloc_test (`MockBloc`, `whenListen`), get_it.

**Spec:** none on disk. The design was approved in chat on 2026-11-06 (bounded path) and is restated under **Design** below; this plan carries it.

## Design (approved 2026-11-06)

- No new request. An edit is applied in place from `PostUpdatedState.updatedPost`. That object is post-service's PATCH response, built by `MapToResponseDtoAsync(post, authResponse, …)`, and `PostBloc` already puts the same object into the home list. It carries `isSaved` but not the viewer's reaction (`UserPostsService.cs:2611` passes no `userReactions`, so `currentUserReaction` is null); a card on screen keeps its own reaction, and a rebuilt card refetches it with one batched GET (`post_card.dart:465`), as on the home feed. The profile screens reload their list on an edit; this page deliberately does not (repo `CLAUDE.md` "Request budget", and a reload can be answered by a shared in-flight GET with the old text).
- Edit that removes the hashtag: the post **stays** on the page with its new text until the next refresh, when the server drops it. No client-side hashtag matching. (Ryan's choice.)
- Delete from elsewhere (for example a post detail opened from the hashtag page): the post leaves the list. A delete from the card's own menu already works through `PostCard`'s `onPostDeleted` (`post_card.dart:516`); applying it again is a no-op.
- States about posts that are not on the page are ignored.
- Out of scope: a pull-to-refresh that is in flight when the edit lands can still answer with the old text.

## Global Constraints

- Mobile only. No backend change, no new request, no new `RuntimeFlags` key.
- Branch `bugfix/2558-hashtag-page-stale-edit` from `origin/QA-branch` (`35506fb`). One PR into `QA-branch` with `workItemRefs` `[{"id": "2558"}]`.
- Line numbers below are at `35506fb`. Edit by the quoted code, not by number.
- Always pass `--no-pub` to `flutter test` / `flutter analyze` (without it they rewrite `pubspec.lock`).
- Do not run `dart format` on these files: the local Dart formatter disagrees with the repo's style. Keep the code exactly as written here.
- Commits, pushes and the PR only with Ryan's explicit OK. No AI attribution trailer or footer in commits or the PR.
- Remove only what this change orphans (repo `CLAUDE.md` "Surgical Changes").

## Review Focus

- The listener fires only for listed posts → test 3.
- An edit makes no request → `listCalls` stays `1` in tests 1 and 3.
- Pull-to-refresh, load-more, the empty state and the card-menu delete are unchanged → the `build` change only wraps the existing `Scaffold`.
- `provider` import is dropped because `flutter_bloc` re-exports `context.watch`; `flutter analyze` flags it as `unnecessary_import` otherwise.

## File Structure

- Modify: `lib/features/post/pages/hashtag_posts_page.dart` — imports, a listener pair next to `_handlePostDeleted`, and `build` wraps the `Scaffold` in a `BlocListener`.
- Create: `test/features/post/pages/hashtag_posts_page_post_updates_test.dart` — three widget tests. The harness copies `saved_posts_page_unsave_test.dart`: a fake `ApiClient` in GetIt answers `GET /post/posts` and counts calls, and a `MockBloc` PostBloc is driven by a `StreamController`.

---

### Task 1: Hashtag page applies `PostUpdatedState` and `PostDeletedState`

**Files:**
- Create: `test/features/post/pages/hashtag_posts_page_post_updates_test.dart`
- Modify: `lib/features/post/pages/hashtag_posts_page.dart:3-12` (imports), `:116-120` (after `_handlePostDeleted`), `:195-206` (`build`)

**Interfaces:**
- Consumes: `PostUpdatedState({required Post updatedPost})`, `PostDeletedState({required String deletedPostId, required List<Post> updatedPosts})` from `lib/features/post/bloc/post_state.dart`; `PostRepository.clearCache()` (static); card keys `ValueKey('hashtag_post_<id>')` from `hashtag_posts_page.dart:265`.
- Produces: nothing used elsewhere. New private members on `_HashtagPostsPageState`: `_isListed(String)`, `_listenWhen(PostState, PostState)`, `_onPostChanged(BuildContext, PostState)`.

- [ ] **Step 1: Create the branch**

```bash
git fetch origin
git switch -c bugfix/2558-hashtag-page-stale-edit origin/QA-branch
```

If `origin/QA-branch` moved past `35506fb`, check that `hashtag_posts_page.dart` still matches the quoted code below before going on.

- [ ] **Step 2: Write the failing test**

Create `test/features/post/pages/hashtag_posts_page_post_updates_test.dart`:

```dart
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
```

Notes for the implementer:
- `PostRepository.clearCache()` in `setUp` matters: the repository keeps page 1 in a static cache, so without it the second and third tests never reach the fake API.
- `findRichText: true` is needed because the card draws post text as rich text (mentions, hashtags).

- [ ] **Step 3: Run the test and check it fails for the right reason**

Run: `flutter test --no-pub test/features/post/pages/hashtag_posts_page_post_updates_test.dart`

Expected: `Some tests failed.` with exactly two failures:
- `an edit saved elsewhere shows its new text on the hashtag page without a reload` fails at `expect(_text('Edited text p0'), findsOneWidget);`.
- `a post deleted elsewhere leaves the hashtag page` fails at `expect(find.byKey(const ValueKey('hashtag_post_p0')), findsNothing);` ("means one was found but none were expected").
- `an edit of a post not on the hashtag page adds nothing to it` passes (it guards the fix, it does not reproduce the bug).

If the first test fails earlier, at `_text('Original text p0')`, the harness is wrong, not the page: fix the harness first.

- [ ] **Step 4: Implement the fix**

In `lib/features/post/pages/hashtag_posts_page.dart`, replace the imports:

```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/utils/push_notification_banner.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
```

with:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/utils/push_notification_banner.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
```

Directly after the existing `_handlePostDeleted` method:

```dart
  void _handlePostDeleted(String postId) {
    setState(() {
      _posts.removeWhere((post) => post.id == postId);
    });
  }
```

add:

```dart

  bool _isListed(String postId) => _posts.any((post) => post.id == postId);

  // The page keeps its own list, so it applies edits and deletes made
  // elsewhere itself; an edit is swapped in place, with no new request.
  bool _listenWhen(PostState previous, PostState current) =>
      (current is PostUpdatedState && _isListed(current.updatedPost.id)) ||
      (current is PostDeletedState && _isListed(current.deletedPostId));

  void _onPostChanged(BuildContext context, PostState state) {
    if (state is PostUpdatedState) {
      final updatedPost = state.updatedPost;
      final index = _posts.indexWhere((post) => post.id == updatedPost.id);
      if (index == -1) return;
      setState(() {
        _posts[index] = updatedPost;
      });
    } else if (state is PostDeletedState) {
      _handlePostDeleted(state.deletedPostId);
    }
  }
```

In `build`, replace:

```dart
    return Scaffold(
      backgroundColor: AppColors.getSurface(context),
      appBar: AppBar(
        title: Text(_normalizedHashtag),
        backgroundColor: AppColors.getCardSurface(context),
        foregroundColor: AppColors.getTextPrimary(context),
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadHashtagPosts(refresh: true),
        child: _buildBody(feedVideoItems, isVerified),
      ),
    );
```

with:

```dart
    return BlocListener<PostBloc, PostState>(
      listenWhen: _listenWhen,
      listener: _onPostChanged,
      child: Scaffold(
        backgroundColor: AppColors.getSurface(context),
        appBar: AppBar(
          title: Text(_normalizedHashtag),
          backgroundColor: AppColors.getCardSurface(context),
          foregroundColor: AppColors.getTextPrimary(context),
        ),
        body: RefreshIndicator(
          onRefresh: () => _loadHashtagPosts(refresh: true),
          child: _buildBody(feedVideoItems, isVerified),
        ),
      ),
    );
```

- [ ] **Step 5: Run the test and check it passes**

Run: `flutter test --no-pub test/features/post/pages/hashtag_posts_page_post_updates_test.dart`

Expected: `00:00 +3: All tests passed!`

- [ ] **Step 6: Analyze the touched files**

Run: `flutter analyze --no-pub --fatal-infos --fatal-warnings lib/features/post/pages/hashtag_posts_page.dart test/features/post/pages/hashtag_posts_page_post_updates_test.dart`

Expected: `No issues found!`. Also confirm the diff adds no `TODO`, `FIXME` or `HACK` (the husky pre-commit rule, which is not installed locally).

- [ ] **Step 7: Run the whole suite and compare against the base**

Run the suite with the two hanging Clipboard tests excluded, saving the output:

```bash
find test -name "*_test.dart" | grep -v -E "account_settings_support_test.dart|login_page_contact_support_test.dart" | xargs flutter test --no-pub > /tmp/2558-branch.txt 2>&1; grep -E "\[E\]$" /tmp/2558-branch.txt | sort -u > /tmp/2558-branch-failures.txt
```

Run the same command on a scratch copy of `origin/QA-branch` (`git archive origin/QA-branch | tar -x -C <dir>`, then copy `.dart_tool` and `.env` into it and symlink `.dart_tool/hooks_runner` back to the repo's, because the copied dartcv4 CMake cache points at the original path), writing `/tmp/2558-base-failures.txt`.

Expected: `comm -13 /tmp/2558-base-failures.txt /tmp/2558-branch-failures.txt` prints nothing. Known noise: about 5 files fail with "Dart compiler exited unexpectedly" when all files compile at once, and which ones varies per run; rerun any new failing file alone before calling it a regression.

- [ ] **Step 8: Adversarial test loop (repo `CLAUDE.md`)**

Spawn a fresh adversarial agent with the diff, `CLAUDE.md` and this plan. Brief it to assume the change is wrong and look for: edge cases in `_listenWhen` / `_onPostChanged`, conflicts with the repo's rules, and regressions in pull-to-refresh, load-more, the empty state, the card-menu delete and the fullscreen video feed (`_collectVideoFeedItems` reads the swapped post). It runs the tests rather than reasoning about them. Fix every finding, then spawn a **new** agent. The loop clears when an agent returns zero findings on untouched code. After 2–3 passes with no production defect, close any test gaps and ask Ryan instead of looping on.

- [ ] **Step 9: Commit (only with Ryan's OK)**

```bash
git add lib/features/post/pages/hashtag_posts_page.dart test/features/post/pages/hashtag_posts_page_post_updates_test.dart docs/superpowers/plans/2026-11-06-hashtag-page-post-updates.md
git commit -m "#2558 Hashtag page applies post edits and deletes from PostBloc"
```

Check `git log -1 --format='%an <%ae>'` is Ryan's identity.

- [ ] **Step 10: Push and open the PR (only with Ryan's OK)**

Push `bugfix/2558-hashtag-page-stale-edit` and open a PR into `QA-branch` over the Azure DevOps REST API with `workItemRefs: [{"id": "2558"}]`. Description under 4000 characters, no AI footer. It states the request count: an edit or delete on this page makes **0** new requests (test 1 and 3 assert `listCalls == 1`). Required reviewers are auto-added.
