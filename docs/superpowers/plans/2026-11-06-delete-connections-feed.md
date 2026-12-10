# Delete the Connections feed Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Delete the unreachable home Connections feed (#2511) and, with it, PostBloc's private `ConnectionsBloc` and connections fallback (#2527).

**Architecture:** Pure deletion. Task 1 removes every home-page caller of feed 1, so nothing dispatches `LoadConnectionPostsEvent`. Task 2 then removes the event, its handler and fallback in `PostBloc`, the `connectionsBloc` constructor dependency, its `main.dart` wiring and the tests that only covered it. Each task compiles and passes on its own.

**Tech Stack:** Flutter/Dart, flutter_bloc, bloc_test, mocktail.

**Spec:** `docs/superpowers/specs/2026-11-06-delete-connections-feed-design.md`

## Global Constraints

- Mobile only. No backend change, no new request, no new `RuntimeFlags` key.
- Branch `task/2511-2527-delete-connections-feed` from `origin/QA-branch` (`0600b78`); one PR into `QA-branch` with #2511 and #2527 in `workItemRefs`.
- Keep feed numbering (`_visibleTabs = [0, 2, 3]`) and the `'Connections'` slot in both feed-indexed label arrays.
- Keep `PostRepository.getConnectionPostsPaginated` (used by `fullscreen_video_player.dart`).
- Remove only what this change orphans (`CLAUDE.md` "Surgical Changes").
- Commits and pushes only with Ryan's explicit OK. No AI attribution trailer or footer in commits or the PR.
- Line numbers below are at `0600b78`; delete by the quoted code, not by number, once earlier edits shift lines.

## Review Focus

- Recent / Popular / Communities: refresh, load-more, retry and empty states unchanged → Task 1 Step 3 and existing `test/features/home/` tests.
- Feed videos still hydrate from global posts on every visible feed (`hydrateVideoFeedWithGlobalPosts` default `true`) → Task 1 Step 1 (e).
- `PostBloc`'s shared `_isFetching` / `currentPage` / `hasMore` behaviour for the other events untouched → existing `post_bloc_test.dart` and `post_bloc_community_test.dart` groups stay green.
- No leftover import, constant or helper → `flutter analyze --no-pub` in each task.

## Test commands

- Analyze: `flutter analyze --no-pub`. Run it once on the untouched branch before Task 1 and save the issue count as the baseline.
- Whole suite (two files hang for 10 min locally, excluded):

```bash
flutter test $(find test -name '*_test.dart' ! -name account_settings_support_test.dart ! -name login_page_contact_support_test.dart)
```

Run it once before Task 1 and save the failing-test list as the baseline. Known local baseline: about 15 failures in 10 unrelated files (login reactivation, eula, verification, search_bloc, account_settings_deactivate, circular_profile_picture, fullscreen_video_player, sidenav_drawer_verification).

---

### Task 1: Remove the Connections feed from the home page (#2511)

**Files:**
- Modify: `lib/features/home/pages/home_page.dart` (:129-131, :212-223, :300-308, :1309-1317, :1751, :2571-2579, :2727-2734, :2933, :2963-2965)

**Interfaces:**
- Consumes: nothing new.
- Produces: no caller of `LoadConnectionPostsEvent` or `_loadConnectionPosts` left in `lib/`. Task 2 relies on this to delete the event.

- [ ] **Step 1: Delete the feed-1 code**

(a) Doc comment on `_visibleTabs`, replace:

```dart
  /// The feeds shown as tabs, in order: Recent, Popular, Community. The
  /// Connections feed (1) is no longer offered, so it has no tab; its code is
  /// left as it was and is simply not reachable from the tab bar.
```

with:

```dart
  /// The feeds shown as tabs, in order: Recent, Popular, Community. The
  /// Connections feed (1) was removed (#2511), so feed ids skip 1.
```

(b) Delete the whole method:

```dart
  void _loadConnectionPosts() {
    _prefetchTriggeredForPostCount = null;
    _setActiveHashtag(null);
    final postBloc = context.read<PostBloc>();

    postBloc.add(
      const post_events.LoadConnectionPostsEvent(
        showLoading: true,
        reset: true,
      ),
    );
  }

```

(c) Delete the three `case 1` branches:

In `_refreshCurrentTab`:

```dart
      case 1: // Connections tab
        context.read<PostBloc>().add(
          post_events.LoadConnectionPostsEvent(
            showLoading: showLoading,
            reset: true,
            hashtag: hashtagToUse,
          ),
        );
        break;
```

In the load-more switch (`final selectedIndex = _selectedFeed; final postBloc = context.read<PostBloc>();`):

```dart
      case 1: // Connections tab
        postBloc.add(
          LoadConnectionPostsEvent(
            showLoading: false,
            reset: false,
            hashtag: _activeHashtag,
          ),
        );
        break;
```

In `_retryLoadPosts`:

```dart
      case 1: // Connections tab
        _loadConnectionPosts();
        break;
```

(d) Empty state, replace:

```dart
                if (_currentTabIndex == 1) {
                  // Connections tab
                  return _buildConnectionsEmptyState();
                } else if (_currentTabIndex == 3) {
```

with:

```dart
                if (_currentTabIndex == 3) {
```

(e) Delete both lines (the default in `PostCard` is `true`):

```dart
          hydrateVideoFeedWithGlobalPosts: _currentTabIndex != 1,
```

```dart
                      hydrateVideoFeedWithGlobalPosts: _currentTabIndex != 1,
```

(f) Delete the whole method:

```dart
  Widget _buildConnectionsEmptyState() {
    return EmptyStateWidget(
      icon: Icons.people_outline,
      title: 'No posts from connections',
      message: "Your connections haven't posted anything yet",
      onRefresh: _loadConnectionPosts,
    );
  }

```

Leave both label arrays (`'Recent', 'Connections', 'Popular', 'Communities'`) as they are: they are indexed by feed id.

- [ ] **Step 2: Check nothing in `lib/` calls feed 1**

Run: `git grep -n -E "LoadConnectionPostsEvent|_loadConnectionPosts|_buildConnectionsEmptyState|_currentTabIndex [!=]= 1" -- lib`
Expected: only `lib/features/post/bloc/post_bloc.dart` and `lib/features/post/bloc/post_event.dart` hits (Task 2 removes them). None in `home_page.dart`.

- [ ] **Step 3: Analyze and run the home tests**

Run: `flutter analyze --no-pub lib/features/home` → no new issues (an unused-import warning means `post_event.dart` lost its last unprefixed or prefixed use; remove only that import line).
Run: `flutter test test/features/home` → all pass.

- [ ] **Step 4: Commit (with Ryan's OK)**

```bash
git add lib/features/home/pages/home_page.dart
git commit -m "#2511 Delete the unreachable home Connections feed"
```

### Task 2: Remove PostBloc's connections feed and ConnectionsBloc dependency (#2527)

**Files:**
- Modify: `lib/features/post/bloc/post_bloc.dart` (:7-9, :18, :46-53, :128-135, :145, :366-598)
- Modify: `lib/features/post/bloc/post_event.dart` (:128-141)
- Modify: `lib/main.dart` (:335)
- Test: `test/features/post/bloc/post_bloc_test.dart` (:6-9, :21, :26, :30, :34, :62, :76, :92, :123, :163, :247, :291, :326, :370, :390, :406-621, :953-967)
- Test: `test/features/post/bloc/post_bloc_community_test.dart` (:13, :25, :82, :86)
- Test: `test/features/post/bloc/post_author_level_test.dart` (:4, :14, :79, :83, :90)

**Interfaces:**
- Consumes: Task 1's guarantee that `lib/features/home/` no longer dispatches `LoadConnectionPostsEvent`.
- Produces: `PostBloc({required PostRepository postRepository, GroupRepository? groupRepository})`. `LoadConnectionPostsEvent` no longer exists.

- [ ] **Step 1: Update the tests to the new constructor (red)**

`post_bloc_test.dart`:
- Delete the three groups `'Connected feed — primary path'`, `'Connected feed — fallback path (primary timed out)'` and `'Connected feed — in-flight guard'` (from `group('Connected feed — primary path', () {` through the `});` just before `group('Cross-tab request ordering', () {`).
- Delete `class MockConnectionsBloc extends Mock implements ConnectionsBloc {}`, `late MockConnectionsBloc connectionsBloc;` and `connectionsBloc = MockConnectionsBloc();`.
- Delete `verifyNever(() => connectionsBloc.add(const LoadConnectionsEvent(page: 1)));`.
- Delete every `connectionsBloc: connectionsBloc,` argument, e.g. `buildBloc` becomes:

```dart
  PostBloc buildBloc() => PostBloc(postRepository: repo);
```

  and `PostBloc(postRepository: repo, connectionsBloc: connectionsBloc, groupRepository: groups)` becomes `PostBloc(postRepository: repo, groupRepository: groups)`.
- Delete the `buildConnection` helper at the end of the file.
- Delete the imports of `connections_bloc.dart`, `connections_event.dart`, `connections_state.dart` and `connection_list_model.dart` (and any other import `flutter analyze` reports unused after this).

`post_bloc_community_test.dart`: remove `MockConnectionsBloc,` from the `show` list, `late MockConnectionsBloc connectionsBloc;`, `connectionsBloc = MockConnectionsBloc();` and `connectionsBloc: connectionsBloc,`. The constructor becomes:

```dart
    bloc = PostBloc(
      postRepository: posts,
      groupRepository: groups,
    );
```

`post_author_level_test.dart`: remove `import 'package:veryfyd/features/connection/blocs/connections_bloc.dart';`, `class _ConnectionsBloc extends Mock implements ConnectionsBloc {}`, `late _ConnectionsBloc connectionsBloc;`, `connectionsBloc = _ConnectionsBloc();` and `connectionsBloc: connectionsBloc,`. The build becomes:

```dart
      build: () => PostBloc(
        postRepository: repo,
      ),
```

- [ ] **Step 2: Run the PostBloc tests, expect FAIL**

Run: `flutter test test/features/post/bloc`
Expected: compile error, `Required named parameter 'connectionsBloc' must be provided.`

- [ ] **Step 3: Delete the event, handler, fallback and dependency**

`post_event.dart`: delete the whole `class LoadConnectionPostsEvent extends PostEvent { ... }` (from `class LoadConnectionPostsEvent` to its closing `}`).

`post_bloc.dart`:
- Delete imports:

```dart
import '../../connection/blocs/connections_bloc.dart';
import '../../connection/blocs/connections_event.dart' as connection_events;
import '../../connection/blocs/connections_state.dart';
```

- Delete field `final ConnectionsBloc _connectionsBloc;`.
- Delete constants:

```dart
  static const int _connectionPageSize = 10;
  static const int _connectionFallbackFeedPageSize = 30;
  // 10s: the /v2/post/posts/connections endpoint fans out to user/reaction/comment
  // services per page; 3s was too aggressive and pushed healthy-but-slow
  // responses onto the degraded fallback path (#2146). Fall back only on
  // genuinely stuck or 5xx requests.
  static const Duration _connectionPostsEndpointTimeout = Duration(seconds: 10);
  static const Duration _connectionIdsFallbackTimeout = Duration(seconds: 3);
```

- Constructor becomes:

```dart
  PostBloc({
    required PostRepository postRepository,
    GroupRepository? groupRepository,
  }) : _postRepository = postRepository,
       _groupRepository = groupRepository,
       super(PostInitialState()) {
```

- Delete `on<LoadConnectionPostsEvent>(_onLoadConnectionPosts);`.
- Delete the methods `_onLoadConnectionPosts`, `_shouldFallbackToFilteredFeed`, `_loadConnectionPostsFromFeedFallback`, `_loadConnectionUserIds` and `_connectionUserIdsFromState` (contiguous block, from `Future<void> _onLoadConnectionPosts(` to the closing `}` of `_connectionUserIdsFromState`, just before `void _rememberRecentlyCreatedPost(Post post) {`).

`main.dart`, PostBloc factory becomes:

```dart
  getIt.registerFactory<PostBloc>(
    () => PostBloc(
      postRepository: getIt<PostRepository>(),
      groupRepository: GroupRepository(apiClient: getIt<ApiClient>()),
    ),
  );
```

- [ ] **Step 4: Analyze, expect no new issues**

Run: `flutter analyze --no-pub`
Expected: issue count equal to the baseline. If it reports an unused import in `post_bloc.dart` (e.g. `dio` or `network_error_analyzer.dart` if only the deleted handler used them), delete that import and rerun. Do not touch other warnings.

- [ ] **Step 5: Run the PostBloc tests, expect PASS**

Run: `flutter test test/features/post/bloc`
Expected: all pass.

- [ ] **Step 6: Leftover check**

Run: `git grep -n -E "LoadConnectionPostsEvent|_loadConnectionPosts|_buildConnectionsEmptyState|connectionsBloc:|MockConnectionsBloc|_connectionsBloc\b" -- lib test`
Expected: only hits in `lib/features/connection/`, `lib/features/profile/` and their tests (their own `_connectionsBloc` fields), none in `lib/features/post/`, `lib/features/home/`, `lib/main.dart` or `test/features/post/`.

- [ ] **Step 7: Whole suite**

Run the whole-suite command from "Test commands".
Expected: failing tests are exactly the baseline list; nothing new in `test/features/post/` or `test/features/home/`.

- [ ] **Step 8: Commit (with Ryan's OK)**

```bash
git add lib/features/post/bloc/post_bloc.dart lib/features/post/bloc/post_event.dart lib/main.dart test/features/post/bloc/post_bloc_test.dart test/features/post/bloc/post_bloc_community_test.dart test/features/post/bloc/post_author_level_test.dart
git commit -m "#2527 PostBloc no longer creates and loads its own ConnectionsBloc"
```

### Task 3: Adversarial loop and PR

- [ ] **Step 1:** Run the adversarial test loop from `CLAUDE.md` (fresh agent per round, each runs the suite) until a round returns zero findings on untouched code.
- [ ] **Step 2:** Fetch `origin/QA-branch` again and check `git log HEAD..origin/QA-branch -- lib/features/home lib/features/post lib/main.dart` for overlapping teammate changes; merge if needed and rerun Task 2 Steps 4-7.
- [ ] **Step 3 (with Ryan's OK):** Push the branch and open one PR into `QA-branch` with `workItemRefs` #2511 and #2527. Description: net lines removed, the spec's request table (0 → 0 today; the uncached page-1 connections load is gone), and the kept items (feed numbering, `getConnectionPostsPaginated`). No AI attribution.
