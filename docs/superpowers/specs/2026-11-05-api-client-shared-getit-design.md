# ApiClient.shared(): one client, so session expiry always shows the dialog — design

Work items: #2526 (Bug Rank #07) and #2512 (Rank #109), fixed together in one PR. Parent: #2562.
Checked against `origin/QA-branch` at `cf3fa984`.

## Why

The app has two `ApiClient`s:

- The GetIt singleton (`lib/main.dart:191-216`, `setupDependencies`). It is built with only `onLogoutMessage`, which shows `SessionExpiredDialog` with an idle-timeout or expired-session message.
- `ApiClient.shared()` (`lib/core/api/api_client.dart:120-130`): `_shared ??= ApiClient()`, built with no callbacks. It is used at 37 call sites in `lib/` (`post_card.dart`, `sidenav_drawer.dart`, `blocked_users_page.dart`, …).

Session expiry is handled once, by whichever client sees the ending 401 first, because `_sessionExpiryInFlight` is static (`api_client.dart:110-113`, `_expireSession` :436-445, `_clearSession` :447-461). When that client is `shared()`, `_showLogoutMessage` (:519-559) has no callback and falls back to a red snackbar.

The user lands on /login with a snackbar instead of `SessionExpiredDialog`. On an idle timeout the snackbar says "Authentication error. Please login again." instead of the inactivity message. The session itself is cleared correctly.

`shared()` exists to reuse one connection pool for code that has no client handed to it. The GetIt singleton already does that.

## Goals

- Every request in the app goes through one `ApiClient`: the GetIt singleton. `shared()` returns it.
- A session that ends on any call site shows `SessionExpiredDialog` with the right message for the case (idle timeout or expired session).
- Remove code that no longer runs in the app: `_shared`, `resetShared()`, and the logout-snackbar fallback.

## Non-goals

- **No rewrite of the 37 call sites** *(my call)*. `ApiClient.shared()` stays as a one-line accessor. Swapping each one for `GetIt.instance<ApiClient>()` changes 17 files and fixes nothing more.
- **The navigator fallback and the orange error snackbar stay** *(my call, user delegated "best recommendations")*. #2512 says to drop "the navigator and snackbar fallbacks", but the GetIt client passes neither `onSessionExpired` nor `onErrorMessage`, so the app depends on both today:
  - `_handleSessionExpired` (:482-492) is what sends the user to /login. `test/core/api/session_expired_navigation_test.dart` checks this ("Wired like main.dart… the fallback navigation to /login … is used").
  - `_showErrorMessage` (:495-516) shows "Network error…" and "We could not refresh your session…" (:207, :216).
  Moving them into callbacks in `main.dart` would move the code, not remove it.
- No change to token refresh, retry, `_sessionExpiryInFlight`, `SessionCleanup`, or `SessionExpiredDialog`.

## Anti-goals

- The user is not sent to /login after a session ends, or loses the network or refresh error message. That would happen if the wrong fallbacks were removed.
- A crash at startup or in a widget because `shared()` runs before `setupDependencies()` has registered the client.
- Tests that still pass only because they never reach the code they claim to test.

## Design (decided)

### `lib/core/api/api_client.dart`

- `static ApiClient shared() => GetIt.instance<ApiClient>();` Rewrite its doc comment to say it returns the app's one client (registered in `setupDependencies`). Import `package:get_it/get_it.dart` if it is not already imported.
- Delete `static ApiClient? _shared` and `resetShared()`.
- `_showLogoutMessage`: keep only the callback call, `onLogoutMessage?.call(errorType, errorMessage);`. Delete the message switch and the red snackbar. With no callback (some tests), nothing is shown, which is the same as a client built with `onLogoutMessage: (_, _) {}`.
- Keep `_handleSessionExpired` and `_showErrorMessage` as they are.
- The comment above `_refreshInFlight` (:107-109) says "the app creates several" clients. That is no longer true, so reword it: the state stays static so that several clients (as in tests) still share one refresh. The code does not change.

### `lib/features/connection/services/connections_cache.dart`

`_client()` (:11-14) returns the GetIt client when one is registered and `ApiClient.shared()` otherwise. After the change both branches read GetIt, so collapse it to `ApiClient.shared()` and delete its doc comment about the fallback *(my call)*. A test that reaches `ConnectionsCache` without registering a client will now throw. Tests item 4 below catches those.

### `lib/main.dart`

No change. `setupDependencies()` already runs before `runApp`, and every `shared()` caller runs after `runApp`: widgets, page state, `ConnectionsCache`, and the notification overlay.

### Tests

1. **A new failing test first** (`test/core/api/` or next to `session_expired_navigation_test.dart`). Set up as in `session_expired_navigation_test`: a local `HttpServer` that returns 401 `session_revoked`, stored tokens, and a `MaterialApp` with `navigatorKey` and a `/login` route. Register an `ApiClient` in GetIt with an `onLogoutMessage` that shows `SessionExpiredDialog`, as `main.dart` does. Make the request through `ApiClient.shared()`. Expect the dialog, the /login route, and no `SnackBar`. Today it fails because `shared()` is a separate client with no callback.
2. **`api_client_get_sharing_test.dart`** `'shared() is one client…'`: replace it with a check that `shared()` returns the GetIt-registered instance.
3. **Widget tests that register a fake `ApiClient` subclass in GetIt and fake the HTTP layer for `shared()`**: `saved_posts_page_unsave_test`, `post_detail_comment_count_test`, `post_card_remount_test`, `post_card_share_sheet_test`. Their `setUp/tearDown(ApiClient.resetShared)` goes away. The card or page requests that went to real HTTP now reach the GetIt fake. Each test must still exercise what its name says. Where a request reaches the fake, either make the fake answer it (preferred, since it removes the `HttpOverrides` plumbing), or keep the HTTP fake and pass the requests through to the real client. Check each test's assertions still bite: break the behaviour under test and confirm the test fails.
4. **Every other test that renders a widget calling `shared()`** without registering an `ApiClient` in GetIt now throws a GetIt "not registered" error. Run the whole suite to find them, and register a client in each (a plain `ApiClient()` is enough where the requests do not matter).

### Verification

- `flutter analyze` is clean.
- The full `flutter test` suite passes. Record a baseline run on `cf3fa984` first, so failures that already exist on QA-branch are not blamed on this change.
- Adversarial test loop from the repo `CLAUDE.md`, then a PR into `QA-branch` with `workItemRefs` #2526 and #2512.

## Left to the builder

- The file name and exact wording of the new test.
- Per widget test in item 3: whether the fake answers the requests or the requests pass through to real HTTP, as long as the test still covers its behaviour.
- Order of commits.
