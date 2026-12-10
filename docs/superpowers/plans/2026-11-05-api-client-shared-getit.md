# ApiClient.shared() returns the GetIt client — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make every request use the one GetIt `ApiClient`, so a session that ends on any call site shows `SessionExpiredDialog`, and delete the second client and its unused logout snackbar (#2526 + #2512).

**Architecture:** `ApiClient.shared()` becomes a one-line accessor for the GetIt singleton registered in `setupDependencies()`. The red logout-snackbar fallback is deleted because every client in the app now has `onLogoutMessage`. Tests that relied on `shared()` being a separate real client are switched to the GetIt fake they already register.

**Tech Stack:** Flutter/Dart, `get_it`, `dio`, `flutter_test`, `mocktail`.

**Spec:** `docs/superpowers/specs/2026-11-05-api-client-shared-getit-design.md`

## Global Constraints

- Base: `origin/QA-branch` at `cf3fa984`. Branch: `bugfix/2526-api-client-shared-getit`.
- Keep `_handleSessionExpired` (navigator fallback to `/login`) and `_showErrorMessage` (orange snackbar) unchanged.
- Do not touch the 37 `ApiClient.shared()` call sites in `lib/`, or token refresh, retry, `_sessionExpiryInFlight`, `SessionCleanup`, or `SessionExpiredDialog`.
- Repo `CLAUDE.md`: never commit, push or open a PR without the user's explicit approval for that action. Each "Commit" step below means: ask, then commit.
- Running tests locally needs the dartcv4 workaround (Android SDK cmake 3.22.1 and ninja on PATH, delete `.dart_tool/hooks_runner/shared/dartcv4/build` and `.dart_tool/hooks_runner/dartcv4`, temporarily add `hooks.user_defines.dartcv4.macos.generator: Ninja` to `pubspec.yaml`). Run `git checkout -- pubspec.yaml pubspec.lock` before every commit. Use `flutter analyze --no-pub`.
- Leave the untracked `ios/Runner.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/` alone.

## Review Focus

1. **Idle timeout on a `shared()` call site:** the 401 `session_idle_timeout` must reach `onLogoutMessage` as `RefreshErrorType.idleTimeout`, so `main.dart` shows "Signed out". Covered by Task 1, test B.
2. **Several 401s at once from different call sites:** this used to be two clients. Exactly one dialog should show. Covered by Task 1, test A, which fires two requests in parallel.
3. **A widget test that renders a `shared()` caller without registering an `ApiClient` in GetIt:** it now throws "not registered". Task 2 finds these with the full suite.
4. **`ConnectionsCache` with no registered client:** this used to fall back to a fresh client and now throws. Task 3 runs the connection tests to catch it.

---

### Task 0: Branch and baseline

- [ ] **Step 1:** `git switch -c bugfix/2526-api-client-shared-getit origin/QA-branch`. Expected HEAD: `cf3fa984`.
- [ ] **Step 2:** Apply the test-environment workaround, then run `flutter test > /tmp/baseline-2526.txt 2>&1` and `flutter analyze --no-pub > /tmp/analyze-2526.txt`. Record the names of the failing tests and the issue count. Later runs are compared against this record, not against "all green".

### Task 1: `shared()` returns the GetIt client (the bug fix)

**Files:**
- Create: `test/core/api/session_expired_shared_client_test.dart`
- Modify: `lib/core/api/api_client.dart:120-130`
- Modify: `test/core/api/api_client_get_sharing_test.dart:107-115`

**Interfaces:**
- Produces: `static ApiClient shared() => getIt<ApiClient>();`. Use `getIt` from `package:veryfyd/main.dart`, which `api_client.dart` already imports. `ApiClient.resetShared()` and `_shared` no longer exist, and Task 2 relies on that.

- [ ] **Step 1: Write the failing tests.** Copy the setup of `session_expired_navigation_test.dart`: `HttpOverrides.global = null`, mock prefs `{'access_token': 'old', 'refresh_token': 'refresh'}`, a local `HttpServer` that answers every request with 401 and `{"detail": <detail>}`, and a `MaterialApp(navigatorKey: navigatorKey, home: Text('splash'), routes: {'/login': ...})`. Point the default base URL at the server with `Environment.initialize(apiBaseUrl: 'http://127.0.0.1:$port/v1')`, so the client `shared()` builds today reaches it too. Register `getIt.registerSingleton<ApiClient>(ApiClient(onErrorMessage: (_) {}, onLogoutMessage: (type, _) { types.add(type); showDialog(... SessionExpiredDialog()) }))`, with no `baseUrl`. Tear down with `getIt.reset()` and `server.close(force: true)`.
  - **Test A** `'a session that ends on a shared() call site shows the expiry dialog, once'`: detail `session_revoked`. Inside `tester.runAsync`, fire `ApiClient.shared().get('/connection/list')` and `ApiClient.shared().get('/post/feed')` in parallel and catch their errors. Then `pumpAndSettle`. Assert `find.byType(SessionExpiredDialog)` `findsOneWidget`, `find.byType(SnackBar)` `findsNothing`, `find.text('login')` `findsOneWidget`, `types` has length 1, and both tokens are cleared.
  - **Test B** `'an idle timeout on a shared() call site reaches onLogoutMessage as idleTimeout'`: detail `session_idle_timeout`, one request. Assert `types` equals `[RefreshErrorType.idleTimeout]`.
- [ ] **Step 2:** `flutter test test/core/api/session_expired_shared_client_test.dart`. Expected: both FAIL, with no dialog, a `SnackBar` found, and `types` empty, because `shared()` is a separate client with no callback.
- [ ] **Step 3:** In `api_client.dart`, make `shared()` return `getIt<ApiClient>()` and delete `_shared` and `resetShared()`. Rewrite the doc comment: it returns the app's one client, registered in `setupDependencies()`.
- [ ] **Step 4:** In `api_client_get_sharing_test.dart`, replace `'shared() is one client; a client made with arguments is its own'` with `'shared() is the client registered in GetIt'`: register `client` in GetIt (reset in tearDown) and `expect(ApiClient.shared(), same(client))`.
- [ ] **Step 5:** `flutter test test/core/api/`. Expected: PASS, and no new failures compared with the baseline.
- [ ] **Step 6:** Commit, after approval: `#2526 ApiClient.shared() returns the GetIt client, so expiry shows the dialog`.

### Task 2: Tests that relied on a separate `shared()` client

**Files:**
- Modify: `test/features/post/widgets/post_card_share_sheet_test.dart`, `test/features/post/widgets/post_card_remount_test.dart`, `test/features/post/pages/saved_posts_page_unsave_test.dart`, `test/features/post/pages/post_detail_comment_count_test.dart`
- Modify: any other test file the full suite shows throwing a GetIt `ApiClient` "not registered" error

**Interfaces:**
- Consumes: Task 1. `resetShared()` is gone, and `shared()` returns whatever the test registered in GetIt.

- [ ] **Step 1:** In all four files, delete `setUp/tearDown(ApiClient.resetShared)` and the comment above it. Run the four files. Expected: some tests fail, because the card's and page's requests now reach the GetIt fake instead of the HTTP fake.
- [ ] **Step 2: Move each test's checks onto the GetIt fake.** Each test must still check what its name says. Remove HTTP plumbing (`_withHttp`, `_MockHttpClient`, `_CapturingRequest`, `_HeldServer`, `_RealHttp`, `HttpOverrides.run*`) only once nothing in the file uses it.
  - `post_card_share_sheet_test`: share events now land in `_RecordingApiClient.post`. Assert `shareEventPaths(api.postedPaths)` (empty for the coming-soon options, length 1 for Copy Link), and read `shareTypes` from the bodies the fake records (add a `postedBodies` list if it has none). Expected `shareTypes`: `['copy_link']`.
  - `post_card_remount_test`: the card's GETs and POSTs now reach `_RecordingApiClient`. Answer them there.
  - `saved_posts_page_unsave_test`: the unsave now reaches `_SavedListApiClient.post`. Make it record the path and wait on a test-held `Completer` before returning `{"postId":"p0","isSaved":false}`, so both tests can still answer the unsave late. This replaces `_HeldServer`.
  - `post_detail_comment_count_test`: the page's and card's requests now reach `_OfflineApiClient`. Keep its offline answers.
- [ ] **Step 3: Check the assertions still bite.** For each of the four files, break the behaviour under test once: share-sheet, make Copy Link skip its share event; unsave, drop the post on unsave; comment count, skip the hidden-comment subtraction; remount, skip `PostCardOverrides` on remount. Confirm that file fails, then revert.
- [ ] **Step 4:** Run the full `flutter test`. Every new failure caused by "`ApiClient` is not registered" gets `getIt.registerSingleton<ApiClient>(ApiClient())` in that test's setup, or its existing fake where it already has one, plus a `getIt.reset()` or unregister in teardown. Expected: the same failures as the baseline, no more.
- [ ] **Step 5:** Commit, after approval: `#2526 Tests use the GetIt client that shared() now returns`.

### Task 3: Delete what no longer runs (#2512)

**Files:**
- Modify: `lib/core/api/api_client.dart` (`_showLogoutMessage`, :519-559; the comment above `_refreshInFlight`, :107-109)
- Modify: `lib/features/connection/services/connections_cache.dart:9-14`

- [ ] **Step 1:** Reduce `_showLogoutMessage` to `onLogoutMessage?.call(errorType, errorMessage);` and update its doc comment. Keep `_handleSessionExpired` and `_showErrorMessage` as they are.
- [ ] **Step 2:** Reword the comment above `_refreshInFlight`. It still says "the app creates several" clients. The state stays static so that several clients, as in tests, still share one refresh.
- [ ] **Step 3:** Make `ConnectionsCache._client()` return `ApiClient.shared()` and delete its doc comment about the fallback. Remove the `GetIt` import if it is no longer used.
- [ ] **Step 4:** Run `flutter test test/core/api/ test/features/connection/` and then the full suite. Expected: Task 1's tests still pass, and there are no failures beyond the baseline. Fix any `ConnectionsCache` test that throws "not registered" the same way as Task 2, Step 4.
- [ ] **Step 5:** Run `flutter analyze --no-pub`. Expected: no new issues compared with the baseline count, and no unused import in `api_client.dart` (`material.dart` is still needed for `_showErrorMessage`).
- [ ] **Step 6:** Commit, after approval: `#2512 Drop the logout snackbar fallback and the ConnectionsCache client fallback`.

### Task 4: Review loop and PR

- [ ] **Step 1:** Run the adversarial test loop from the repo `CLAUDE.md`. Each round uses a new agent, told to assume the change is wrong and to run the suite. Fix its findings and repeat until an agent returns zero findings on code that has not changed since.
- [ ] **Step 2:** Run `git checkout -- pubspec.yaml pubspec.lock`. `git status` should show only the planned files, plus the spec and the plan.
- [ ] **Step 3:** After approval, push and open the PR into `QA-branch` with `workItemRefs` `[{id: 2526}, {id: 2512}]`, using the REST API through the in-app browser if the az CLI is logged out. The description says the change adds no requests and removes one connection pool.
