# Connected Feed Pagination Fix — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the Connected feed so infinite scroll keeps loading eligible posts and only shows "No more posts to show" when the feed is genuinely exhausted (work item #2146).

**Architecture:** Frontend-only change in `veryfyd_mobile`. The dedicated `/v2/posts/connections` (primary) path already paginates correctly. The defect is in the client fallback path (engaged on primary timeout/5xx), which derives `hasMore` from a client-filtered, capped count. Fix: drive fallback `hasMore` from the general feed's own `hasNextPage`, stop discarding fetched connection posts, and raise the aggressive 3s primary timeout so healthy responses stay on the correct primary path.

**Tech Stack:** Flutter/Dart (SDK ^3.7.0), `flutter_bloc`, `dio`; tests with `flutter_test` + `bloc_test` ^10 + `mocktail` ^1.

**Spec:** `docs/specs/2146-connected-feed-pagination-design.md`
**Decision record:** `docs/adr/0002-connected-feed-fallback-best-effort.md`
**Glossary:** CONTEXT.md → *Connected feed*, *General feed*, *Eligible post*

## Global Constraints

- Frontend only — no `post-service` / `connection-service` changes.
- Fallback fidelity = option (a): fix `hasMore`; do NOT page the full connection-ID set (document the page-1 limitation only).
- Preserve existing bloc events/states and public interfaces; no unrelated refactors.
- All work on branch `bugfix/2146_Connected_Feed_Pagination_Terminates_Early` (already created, spec committed).
- Dart records (Dart 3) are available and used for the fallback return type.
- Run the repo's adversarial-test loop (CLAUDE.md) before any PR. Pushing/PR creation are outward writes — confirm with the user first.

---

## File Structure

- **Modify:** `lib/features/post/bloc/post_bloc.dart`
  - `_loadConnectionPostsFromFeedFallback` — change return type to carry the general feed's `hasNextPage`; stop capping/discarding connection posts.
  - `_onLoadConnectionPosts` fallback branch — set `hasMore` from the returned `hasNextPage`.
  - `_connectionPostsEndpointTimeout` constant — 3s → 10s.
  - `_loadConnectionUserIds` — add a comment documenting the page-1 fallback limitation.
- **Create:** `test/features/post/bloc/post_bloc_test.dart` — first bloc-level test for `PostBloc`; covers the connection-feed primary and fallback paths.

---

## Task 1: Bloc test harness + primary-path characterization tests

Establishes the test file, mocks, and builders, and locks in the *correct* primary-path behavior (these pass against current code — the primary path is not the bug).

**Files:**
- Create: `test/features/post/bloc/post_bloc_test.dart`

**Interfaces:**
- Consumes: `PostBloc({required PostRepository postRepository, required ConnectionsBloc connectionsBloc})`; `LoadConnectionPostsEvent({bool showLoading, bool reset, String? hashtag})`; states `PostInitialState`, `PostLoadingState`, `PostLoadedState({required List<Post> posts})`; `PostRepository.getConnectionPostsPaginated(int pageNumber, int pageSize, {String? hashtag}) → Future<PaginatedPostsResponse>`; `PaginatedPostsResponse({required List<Post> items, required int currentPage, required int pageSize, required int totalCount, required int totalPages, required bool hasPreviousPage, required bool hasNextPage})`; `NetworkException(String message, String operation, [Object? cause, int? statusCode])` (from `post_repository.dart`); `ConnectionsLoadedState({required List<Connection> connections, required int currentPage, required int totalPages, required bool hasNextPage, bool isLoadingMore})`; `Connection(...)`; `Author`, `Profile`, `Post` (see builder below).
- Produces: the test file, mocks (`MockPostRepository`, `MockConnectionsBloc`), and builders (`buildPost`, `buildConnection`, `paginated`) reused by Task 2.

- [ ] **Step 1: Write the test file with mocks, builders, and primary-path tests**

Create `test/features/post/bloc/post_bloc_test.dart`:

```dart
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/features/connection/blocs/connections_bloc.dart';
import 'package:veryfyd/features/connection/blocs/connections_state.dart';
import 'package:veryfyd/features/connection/models/connection_list_model.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';

class MockPostRepository extends Mock implements PostRepository {}

class MockConnectionsBloc extends Mock implements ConnectionsBloc {}

void main() {
  late MockPostRepository repo;
  late MockConnectionsBloc connectionsBloc;

  setUp(() {
    repo = MockPostRepository();
    connectionsBloc = MockConnectionsBloc();
  });

  PostBloc buildBloc() =>
      PostBloc(postRepository: repo, connectionsBloc: connectionsBloc);

  group('Connected feed — primary path', () {
    blocTest<PostBloc, PostState>(
      'keeps hasMore=true when the API reports hasNextPage=true',
      setUp: () {
        when(() => repo.getConnectionPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [buildPost(id: 'p1', authorId: 'a1')],
                  hasNextPage: true,
                ));
      },
      build: buildBloc,
      act: (bloc) => bloc.add(const LoadConnectionPostsEvent(reset: true)),
      expect: () => [isA<PostLoadingState>(), isA<PostLoadedState>()],
      verify: (bloc) {
        expect(bloc.hasMore, isTrue);
        verify(() => repo.getConnectionPostsPaginated(any(), any(),
            hashtag: any(named: 'hashtag'))).called(1);
      },
    );

    blocTest<PostBloc, PostState>(
      'sets hasMore=false and does not refetch when API reports hasNextPage=false',
      setUp: () {
        when(() => repo.getConnectionPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [buildPost(id: 'p1', authorId: 'a1')],
                  hasNextPage: false,
                ));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const LoadConnectionPostsEvent(reset: true));
        await bloc.stream.firstWhere((s) => s is PostLoadedState);
        bloc.add(const LoadConnectionPostsEvent()); // non-reset, should early-return
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        expect(bloc.hasMore, isFalse);
        verify(() => repo.getConnectionPostsPaginated(any(), any(),
            hashtag: any(named: 'hashtag'))).called(1);
      },
    );

    blocTest<PostBloc, PostState>(
      'reset reloads page one via the primary path',
      setUp: () {
        when(() => repo.getConnectionPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [buildPost(id: 'p1', authorId: 'a1')],
                  hasNextPage: true,
                ));
      },
      build: buildBloc,
      act: (bloc) => bloc.add(const LoadConnectionPostsEvent(reset: true)),
      verify: (bloc) {
        expect(bloc.currentPage, 2); // incremented after the page-1 load
        expect(bloc.hasMore, isTrue);
      },
    );
  });
}

// ---- Builders ----

PaginatedPostsResponse paginated({
  required List<Post> items,
  required bool hasNextPage,
  int currentPage = 1,
}) {
  return PaginatedPostsResponse(
    items: items,
    currentPage: currentPage,
    pageSize: items.length,
    totalCount: items.length,
    totalPages: hasNextPage ? currentPage + 1 : currentPage,
    hasPreviousPage: currentPage > 1,
    hasNextPage: hasNextPage,
  );
}

Post buildPost({required String id, required String authorId}) {
  return Post(
    id: id,
    title: 'Post $id',
    content: 'content $id',
    publishedAt: DateTime(2026, 3, 10, 8),
    totalPostReactions: 0,
    like: 0,
    love: 0,
    funny: 0,
    sad: 0,
    commentsCount: 0,
    tags: const [],
    images: const [],
    privacy: PostPrivacy.public,
    createdAt: DateTime(2026, 3, 10, 8),
    author: Author(
      id: authorId,
      firstName: 'First',
      lastName: 'Last',
      email: '$authorId@example.com',
      profile: Profile(
        id: 'profile-$authorId',
        userName: authorId,
        profilePic: '',
        aboutMe: '',
        gender: '',
        birthdate: DateTime(1990, 1, 1),
      ),
      educationalBackground: const [],
      contactInformation: const [],
      workplace: const [],
    ),
    reactionCount: 0,
    shareCount: 0,
    viewCount: 0,
  );
}

Connection buildConnection(String userId) {
  return Connection(
    connectionId: 'conn-$userId',
    userId: userId,
    firstName: 'First',
    lastName: 'Last',
    email: '$userId@example.com',
    profilePic: '',
    userName: userId,
    aboutMe: '',
    mutualConnections: 0,
    timeAgo: '',
    isBlocked: false,
  );
}
```

- [ ] **Step 2: Run the tests to verify they pass against current code**

Run: `flutter test test/features/post/bloc/post_bloc_test.dart`
Expected: PASS (3 tests). The primary path is already correct; if any fail, fix the test harness/builders before proceeding (a compile error here usually means a builder field name drifted — reconcile against `post_model.dart` / `connection_list_model.dart`).

- [ ] **Step 3: Commit**

```bash
git add test/features/post/bloc/post_bloc_test.dart
git commit -m "test(#2146): add PostBloc connection-feed primary-path tests

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 2: Fix the fallback pagination defect

TDD the actual bug fix. The failing test simulates a primary-endpoint timeout so the bloc enters the fallback, then asserts pagination continues based on the general feed's `hasNextPage` rather than the filtered count.

**Files:**
- Modify: `lib/features/post/bloc/post_bloc.dart` (`_loadConnectionPostsFromFeedFallback` ~lines 450-472; fallback branch in `_onLoadConnectionPosts` ~lines 377-411)
- Modify: `test/features/post/bloc/post_bloc_test.dart` (add fallback group + in-flight guard group)

**Interfaces:**
- Consumes: `PostRepository.getPostsPaginated(int pageNumber, int pageSize, {String? hashtag, List<String>? hashtags}) → Future<PaginatedPostsResponse>`; `ConnectionsBloc.state`; builders/mocks from Task 1.
- Produces: new return type of `_loadConnectionPostsFromFeedFallback`: `Future<({List<Post> posts, bool hasNextPage})>`.

- [ ] **Step 1: Write the failing tests (fallback continues / fallback ends)**

Append this group inside `main()` in `test/features/post/bloc/post_bloc_test.dart`:

```dart
  group('Connected feed — fallback path (primary timed out)', () {
    // 30 general-feed posts; only 2 are authored by a connection ("a1").
    List<Post> generalPage() => [
          buildPost(id: 'c1', authorId: 'a1'),
          buildPost(id: 'c2', authorId: 'a1'),
          for (var i = 0; i < 28; i++)
            buildPost(id: 'x$i', authorId: 'stranger$i'),
        ];

    void stubPrimaryTimeout() {
      when(() => repo.getConnectionPostsPaginated(any(), any(),
              hashtag: any(named: 'hashtag')))
          .thenThrow(const NetworkException(
              'Connection posts request timed out',
              'getConnectionPostsPaginated'));
    }

    void stubConnections() {
      when(() => connectionsBloc.state).thenReturn(
        ConnectionsLoadedState(
          connections: [buildConnection('a1')],
          currentPage: 1,
          totalPages: 1,
          hasNextPage: false,
        ),
      );
    }

    blocTest<PostBloc, PostState>(
      'keeps hasMore=true when the general feed has more pages, '
      'even though fewer than a full page of connection posts were found',
      setUp: () {
        stubPrimaryTimeout();
        stubConnections();
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async =>
                paginated(items: generalPage(), hasNextPage: true));
      },
      build: buildBloc,
      act: (bloc) => bloc.add(const LoadConnectionPostsEvent(reset: true)),
      expect: () => [isA<PostLoadingState>(), isA<PostLoadedState>()],
      verify: (bloc) {
        expect(bloc.hasMore, isTrue); // FAILS on current code (2 >= 10 -> false)
        final loaded = bloc.state as PostLoadedState;
        expect(loaded.posts.map((p) => p.id), containsAll(['c1', 'c2']));
        expect(loaded.posts.any((p) => p.id.startsWith('x')), isFalse);
      },
    );

    blocTest<PostBloc, PostState>(
      'sets hasMore=false when the general feed reports no more pages',
      setUp: () {
        stubPrimaryTimeout();
        stubConnections();
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async =>
                paginated(items: generalPage(), hasNextPage: false));
      },
      build: buildBloc,
      act: (bloc) => bloc.add(const LoadConnectionPostsEvent(reset: true)),
      verify: (bloc) => expect(bloc.hasMore, isFalse),
    );
  });
```

- [ ] **Step 2: Run the tests to verify the regression test fails**

Run: `flutter test test/features/post/bloc/post_bloc_test.dart`
Expected: the "keeps hasMore=true …" test FAILS with `Expected: true, Actual: false` (current code sets `hasMore = fallbackPosts.length >= _connectionPageSize`). The "hasMore=false" test PASSES.

- [ ] **Step 3: Change the fallback helper to return the general feed's hasNextPage**

In `lib/features/post/bloc/post_bloc.dart`, replace `_loadConnectionPostsFromFeedFallback` (currently returning `Future<List<Post>>`) with:

```dart
  Future<({List<Post> posts, bool hasNextPage})>
      _loadConnectionPostsFromFeedFallback({
    required int pageNumber,
    String? hashtag,
  }) async {
    final connectionUserIds = await _loadConnectionUserIds();
    if (connectionUserIds.isEmpty) {
      return (posts: <Post>[], hasNextPage: false);
    }

    final paginatedResponse = await _postRepository.getPostsPaginated(
      pageNumber,
      _connectionFallbackFeedPageSize,
      hashtag: hashtag,
    );

    final posts =
        paginatedResponse.items
            .where((post) {
              final authorId = post.author.id.trim();
              return authorId.isNotEmpty &&
                  connectionUserIds.contains(authorId) &&
                  !_isGroupPost(post);
            })
            .toList();

    // Drive continuation from the underlying feed's own pagination, not from
    // how many connection posts happened to land on this page (#2146). Return
    // every matching post on the page — do not cap at _connectionPageSize, or
    // matches beyond the cap are lost when currentPage advances.
    return (posts: posts, hasNextPage: paginatedResponse.hasNextPage);
  }
```

- [ ] **Step 4: Update the fallback branch to use the returned hasNextPage**

In `_onLoadConnectionPosts`, inside the `if (_shouldFallbackToFilteredFeed(e))` block, replace the fallback body (the `final fallbackPosts = await _loadConnectionPostsFromFeedFallback(...)` through `hasMore = fallbackPosts.length >= _connectionPageSize;`) so it reads:

```dart
          // NOTE (#2146, ADR 0002): currentPage is overloaded — the primary path
          // advances it at pageSize 10 against /v2/posts/connections, and this
          // fallback reuses the SAME counter at pageSize 30 against the General
          // feed. When a session flips paths mid-scroll, "page N" is a different
          // offset per feed, causing repeats (masked by _deduplicatePosts) and
          // possible silent gaps. Accepted on this degraded path — do not "fix"
          // without revisiting the ticket's scope.
          final fallbackResult = await _loadConnectionPostsFromFeedFallback(
            pageNumber: currentPage,
            hashtag: hashtagToUse,
          );
          final fallbackPosts = fallbackResult.posts;
          final postsToEmit =
              event.reset
                  ? _mergeRecentlyCreatedPosts(fallbackPosts)
                  : fallbackPosts;
          final sortedPostsToEmit = PostRepository.sortRecentPosts(postsToEmit);

          hasMore = fallbackResult.hasNextPage;
```

Leave the rest of the block (the `state is PostLoadedState` emit/append, the `else` emit, `currentPage++`, and `return`) unchanged.

- [ ] **Step 5: Add the deterministic in-flight-guard test (spec case 6)**

`flutter_bloc ^9` processes same-type events **concurrently** (no transformer is set on
`on<LoadConnectionPostsEvent>`), so the `_isFetching` guard is reachable in a test *without*
timing hacks. Gate the primary mock on a `Completer` so event 1 parks inside the handler, then
fire a second non-reset event that must hit the guard and return. Append inside `main()`:

```dart
  group('Connected feed — in-flight guard', () {
    blocTest<PostBloc, PostState>(
      'a second non-reset event while one is in flight does not double-fetch',
      setUp: () {
        final gate = Completer<PaginatedPostsResponse>();
        var calls = 0;
        when(() => repo.getConnectionPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) {
          calls++;
          // First call parks on the gate; if the guard fails and a second call
          // arrives, it would return immediately and expose the double-fetch.
          return calls == 1
              ? gate.future
              : Future.value(
                  paginated(items: const [], hasNextPage: false));
        });
        addTearDown(() {
          if (!gate.isCompleted) {
            gate.complete(
                paginated(items: [buildPost(id: 'p1', authorId: 'a1')],
                    hasNextPage: false));
          }
        });
      },
      build: buildBloc,
      act: (bloc) {
        bloc.add(const LoadConnectionPostsEvent(reset: true)); // parks on gate
        bloc.add(const LoadConnectionPostsEvent()); // must hit _isFetching guard
      },
      wait: const Duration(milliseconds: 50),
      verify: (_) {
        verify(() => repo.getConnectionPostsPaginated(any(), any(),
            hashtag: any(named: 'hashtag'))).called(1);
      },
    );
  });
```

Leave `post_bloc.dart` untouched — this test only exercises the existing guard. Add
`import 'dart:async';` to the test file for `Completer` if not already present.

- [ ] **Step 6: Run the tests to verify they pass**

Run: `flutter test test/features/post/bloc/post_bloc_test.dart`
Expected: PASS (all 6 tests — 3 primary, 2 fallback, 1 in-flight guard).

- [ ] **Step 7: Commit**

```bash
git add lib/features/post/bloc/post_bloc.dart test/features/post/bloc/post_bloc_test.dart
git commit -m "fix(#2146): drive Connected feed fallback pagination from feed hasNextPage

The fallback path (used when /v2/posts/connections times out or 5xxs)
set hasMore from a client-filtered, capped count, so it stopped after
one page and showed 'No more posts to show' prematurely. Derive hasMore
from the general feed's own hasNextPage and stop discarding matched
connection posts.

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Task 3: Raise the primary timeout and document the fallback limitation

Reduces how often users land on the (degraded) fallback at all, and records the deliberate page-1 connection-ID limitation.

**Files:**
- Modify: `lib/features/post/bloc/post_bloc.dart` (constant at line ~27; comment at `_loadConnectionUserIds` ~line 474)

**Interfaces:**
- Consumes: nothing new.
- Produces: nothing new.

- [ ] **Step 1: Raise the primary-endpoint timeout**

In `lib/features/post/bloc/post_bloc.dart`, change:

```dart
  static const Duration _connectionPostsEndpointTimeout = Duration(seconds: 3);
```

to:

```dart
  // 10s: the /v2/posts/connections endpoint fans out to user/reaction/comment
  // services per page; 3s was too aggressive and pushed healthy-but-slow
  // responses onto the degraded fallback path (#2146). Fall back only on
  // genuinely stuck or 5xx requests.
  static const Duration _connectionPostsEndpointTimeout = Duration(seconds: 10);
```

- [ ] **Step 2: Document the fallback connection-ID limitation**

In `_loadConnectionUserIds`, add a comment at the top of the method body (above `final currentConnectionsState = _connectionsBloc.state;`):

```dart
    // NOTE (#2146, option a): the fallback matches only against connections
    // already loaded in ConnectionsBloc (typically page 1). This is a
    // deliberate limitation of the degraded fallback path — the primary
    // /v2/posts/connections path uses the backend's complete connection set.
    // Not an oversight; do not "fix" without revisiting the ticket's scope.
```

- [ ] **Step 3: Analyze and run the full test suite**

Run: `flutter analyze`
Expected: no new issues in `post_bloc.dart` or the new test.

Run: `flutter test`
Expected: full suite PASS (including the new `post_bloc_test.dart`).

- [ ] **Step 4: Commit**

```bash
git add lib/features/post/bloc/post_bloc.dart
git commit -m "fix(#2146): raise Connected feed primary timeout to 10s; note fallback limit

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## After the plan

1. Run the repo's **adversarial-test loop** (CLAUDE.md): spawn a fresh adversarial reviewer, fix findings, repeat with a new reviewer until zero findings against untouched code.
2. Open a PR into `QA-branch` referencing #2146. **Pushing and PR creation are outward writes — confirm with the user first.**
3. On merge, the ticket's acceptance criteria are met: pagination continues until the feed is exhausted on both the primary and fallback paths, and "No more posts to show" appears only at the true end.

---

## Self-Review

**Spec coverage:**
- Root cause / Change 1 (fallback `hasMore`) → Task 2. ✓
- Change 2 (raise timeout) → Task 3, Step 1. ✓
- Change 3 (document connection-ID limitation) → Task 3, Step 2. ✓
- Testing cases 1 (primary more) → Task 1 test 1; 2 (primary last + no refetch) → Task 1 test 2; 3 (fallback continues, regression) → Task 2 test 1; 4 (fallback ends) → Task 2 test 2; 5 (reset) → Task 1 test 3. ✓
- Testing case 6 (in-flight `_isFetching` guard) → Task 2, Step 5. ✓ **Now included** (earlier draft omitted it as "flaky"). `flutter_bloc ^9` processes same-type events concurrently (no transformer on `on<LoadConnectionPostsEvent>`), so a `Completer`-gated mock tests the guard deterministically — the earlier flakiness was a timing-based approach, not the guard being untestable. Guard code left untouched.
- Non-goals (backend, fallback removal, full connection-ID paging) → respected; none introduced. ✓

**Placeholder scan:** No TBD/TODO/"handle edge cases"/"similar to Task N"; every code step contains full code. ✓

**Type consistency:** `_loadConnectionPostsFromFeedFallback` returns `({List<Post> posts, bool hasNextPage})` in Task 2 Step 3 and is consumed as `fallbackResult.posts` / `fallbackResult.hasNextPage` in Step 4. Builders `paginated` / `buildPost` / `buildConnection` and mocks are defined in Task 1 and reused in Task 2. Method/field names (`getConnectionPostsPaginated`, `getPostsPaginated`, `hasNextPage`, `ConnectionsLoadedState`, `Connection`, `Author`, `Profile`) match the source verified during planning. ✓
