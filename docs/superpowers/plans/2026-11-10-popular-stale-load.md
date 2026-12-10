# Popular ignores a load that finished late — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Popular load superseded by a newer Popular reset or by `resetPagination()` has no effect (no emit, no paging change), and opening a profile no longer calls `resetPagination()` on the home feed.

**Architecture:** `PostBloc` gets `_popularLoadGeneration`, bumped by `resetPagination()` and by a Popular reset; `_onLoadPopularPosts` captures it at start and bails after its one `await`, in `catch`, and in `finally`, exactly as `_onLoadPosts` does with `_recentLoadGeneration`. `UserProfileViewPage._preloadUserPosts()` drops its `postBloc.resetPagination()` line.

**Tech Stack:** Flutter/Dart, flutter_bloc, bloc_test, mocktail.

**Spec:** `docs/superpowers/specs/2026-11-10-popular-stale-load-design.md`

## Global Constraints

- Branch `bugfix/2561-popular-stale-load` off `origin/QA-branch` at 6fa67143; PR into `QA-branch` with work item 2561 in `workItemRefs`.
- No commit, push or PR without Ryan's explicit go-ahead for that action (repo CLAUDE.md non-negotiable). Spec and this plan go in the same commit as the code.
- No new network calls. Do not touch `_onLoadPosts`, `_onLoadCommunityPosts`, `HomePage`, or the `FetchPostsByAuthor` dispatch.
- A single un-raced Popular load behaves exactly as today (existing "Popular paging" and "Cross-tab request ordering" tests pass unchanged).
- Match existing style; surgical diff.

## Review Focus

1. **Pull-to-refresh while a Popular next page is still loading.** The next page must not append to the refreshed list. Test 9 in Task 1.
2. **Hashtag tap on Popular while an unfiltered Popular load is in flight.** The filtered list stays. Test 1 gives the newer reset `hashtag: 'foo'`.
3. **A stale load that finishes *before* the newer one.** It must still be dropped and must not clear `isFetching`. Test 6.
4. **A stale load that throws a `NetworkException` (Dio) rather than a plain error.** Same `catch` first line covers both; test 5 uses a plain `Exception`, which is enough because the check precedes the type switch.
5. **Coming back from a profile opened mid-load.** Popular's result must land. Task 2's test pins that the profile page no longer resets paging.

---

### Task 0: Branch

- [ ] **Step 1:** `git fetch origin && git switch -c bugfix/2561-popular-stale-load origin/QA-branch` — expect HEAD at 6fa67143 (or later; if later, re-check the line numbers below).
- [ ] **Step 2:** If `flutter test` fails to build with the dartcv4/CMake hook error, apply the local workaround from memory note `local-test-env-workarounds` (do not commit it).

### Task 1: Popular load generation in PostBloc

**Files:**
- Modify: `lib/features/post/bloc/post_bloc.dart` (fields ~:28-41, `resetPagination` :55-61, `_onLoadPopularPosts` :277-357)
- Test: `test/features/post/bloc/post_bloc_test.dart` — new `group('Popular stale loads', ...)` after the `'Popular paging'` group (~:446)

**Interfaces:**
- Produces: private `int _popularLoadGeneration`. No public API change.
- Consumes: existing test helpers `paginated({items, hasNextPage})`, `buildPost({id, authorId})`, `buildBloc()`, `MockGroupRepository`.

Test setup: stub `repo.getPopularPostsPaginated(any(), any(), hashtag: any(named: 'hashtag'))` to return the next `Completer<PaginatedPostsResponse>` from a list per call (`calls[i].future`), so each load can be finished in any order. Recent stub for tests 2/4: `getPostsPaginated` returns `paginated(items: [buildPost(id: 'recent', authorId: 'r')], hasNextPage: false)`. Use `await Future<void>.delayed(Duration.zero)` between dispatches so each handler reaches its `await`; `wait: const Duration(milliseconds: 50)`.

- [ ] **Step 1: Write the failing tests**

| # | Name | Act | Assert |
|---|------|-----|--------|
| 1 | `a Popular reset that finishes last cannot replace a newer reset` | reset A; reset B `hashtag: 'foo'`; complete B `['new']` (hasNextPage true); complete A `['old']` | posts `['new']`; `currentPage == 2`; `hasMore` true; `isFetching` false |
| 2 | `a Popular load still running after a switch to Recent does not land on Recent` | Popular reset A; `resetPagination()`; `LoadPostsEvent(reset: true)`; let Recent finish; complete A `['popular']` | posts `['recent']` |
| 3 | `a Popular load still running after a switch to Community does not land on Community` | bloc with `groupRepository: groups`, `groups.getMyCommunityPosts(pageSize: any(named: 'pageSize'), reset: any(named: 'reset'))` returns `(posts: [buildPost(id: 'community', authorId: 'c')], hasNextPage: false, incomplete: false)`; Popular reset A; `resetPagination()`; `LoadCommunityPostsEvent(reset: true)`; complete A `['popular']` | posts `['community']` |
| 4 | `a Popular next page still running after a switch to Recent does not append to Recent` | Popular reset completes `['p1']` hasNextPage true; Popular next page B (held); `resetPagination()`; Recent reset finishes; complete B `['p2']` hasNextPage true | posts `['recent']`; `currentPage == 2`; `hasMore` false (Recent's values) |
| 5 | `an error from a superseded Popular load is ignored` | reset A; reset B; complete B `['new']`; `A.completeError(Exception('boom'))` | state is `PostLoadedState` with `['new']` |
| 6 | `a superseded Popular load does not clear isFetching for the newer one` | reset A; reset B; complete A `['old']`; check `isFetching` true; complete B `['new']` | after A: `isFetching` true and no `['old']` emitted; after B: posts `['new']`, `isFetching` false |
| 9 | `pull-to-refresh drops a Popular next page that was still loading` | reset completes `['p1']` hasNextPage true; next page B (held); reset C completes `['fresh']`; complete B `['p2']` | posts `['fresh']` |

For test 6, assert mid-act inside `act` (`expect(bloc.isFetching, isTrue)`), and use `expect:`/`verify` to ensure no state contains `'old'`.

- [ ] **Step 2: Run, confirm RED**

Run: `flutter test test/features/post/bloc/post_bloc_test.dart --plain-name 'Popular stale loads'`
Expected: tests 1, 2, 3, 4, 5, 6, 9 fail (stale posts / error / `isFetching` false).

- [ ] **Step 3: Implement in `post_bloc.dart`**

- Add `int _popularLoadGeneration = 0;` beside `_recentLoadGeneration`.
- `resetPagination()`: add `_popularLoadGeneration++;`.
- `_onLoadPopularPosts`: in the `if (event.reset)` block add `_popularLoadGeneration++;`; after the `!hasMore` return, `final generation = _popularLoadGeneration;` before `_isFetching = true;`; after `getPopularPostsPaginated` returns, `if (generation != _popularLoadGeneration) return;`; first line of `catch`, same check; `finally` becomes `if (generation == _popularLoadGeneration) _isFetching = false;`.

- [ ] **Step 4: Run, confirm GREEN**

Run: `flutter test test/features/post/bloc/post_bloc_test.dart`
Expected: all pass, including the existing "Popular paging" and "Cross-tab request ordering" tests.

- [ ] **Step 5: Mutation check** — remove each of the four checks in turn (after-await, catch, finally, `resetPagination` bump); at least one new test fails for each. Restore.

### Task 2: Opening a profile leaves the home feed's paging alone

**Files:**
- Modify: `lib/features/profile/pages/user_profile_view.dart:520` (delete `postBloc.resetPagination();`)
- Test: `test/features/profile/pages/user_profile_view_rebuild_test.dart`

**Interfaces:** none. The `postBloc` local and `FetchPostsByAuthor` dispatch stay.

- [ ] **Step 1: Write the failing tests**

Hoist the `MockPostBloc` created in `openProfile` (:188) to a `late MockPostBloc postBloc;` in the enclosing scope so tests can verify on it. Add:

- `opening another profile does not reset the home feed paging` — `await openProfile(tester, _targetId);` then `verifyNever(() => postBloc.resetPagination());`
- `opening your own profile does not reset the home feed paging` — same with `_viewerId`.

- [ ] **Step 2: Run, confirm RED**

Run: `flutter test test/features/profile/pages/user_profile_view_rebuild_test.dart`
Expected: both new tests fail ("Unexpected calls ... resetPagination") — this also proves `_preloadUserPosts` runs in this harness. Existing tests pass.

- [ ] **Step 3: Delete the line** at user_profile_view.dart:520. If the comment above it (:512-513) now misdescribes the method, leave it — it describes `FetchPostsByAuthor`, which stays.

- [ ] **Step 4: Run, confirm GREEN**

Run: `flutter test test/features/profile/pages/`
Expected: all pass.

### Task 3: Verify and hand off

- [ ] **Step 1:** `flutter analyze lib/features/post/bloc/post_bloc.dart lib/features/profile/pages/user_profile_view.dart test/features/post/bloc/post_bloc_test.dart test/features/profile/pages/user_profile_view_rebuild_test.dart` — expect "No issues found".
- [ ] **Step 2:** `flutter test` (full suite). Compare failures with the QA-branch baseline (`git stash`/checkout `origin/QA-branch`, re-run only the failing files); expect zero new failures.
- [ ] **Step 3:** Adversarial test loop from repo CLAUDE.md: fresh agent per round, fix findings, repeat until a round returns zero findings on untouched code.
- [ ] **Step 4:** Ask Ryan for go-ahead, then commit (code + tests + spec + plan), push, and open the PR into `QA-branch` with `workItemRefs: [{id: 2561}]`. Description: the four Popular checks, the profile-page line removed and why, Connections (#2527) and Community (#2522) already fixed, test list, adversarial-loop result, "no new requests".
