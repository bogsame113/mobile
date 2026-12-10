# Delete the unreachable home Connections feed — design

Work items: #2511 (Rank #108, delete the unreachable home Connections feed) and #2527 (Bug Rank #08, PostBloc's connections fallback always reloads connections itself). Parents: #2403 and #2562.
Checked against `origin/QA-branch` at `0600b78`.

## Why

#2527: `main.dart:335` hands `PostBloc` a fresh `getIt<ConnectionsBloc>()` (a `registerFactory`), which no screen loads. So `_loadConnectionUserIds` (`post_bloc.dart:563-590`) always sends its own `LoadConnectionsEvent(page: 1)`, bypassing `ConnectionsCache` (request-budget rule in `CLAUDE.md`). `PostBloc` has no `close()` override, so that private bloc is never closed.

The bug is latent. The fallback runs only from `_onLoadConnectionPosts`, and `LoadConnectionPostsEvent` is dispatched only from `home_page.dart`, always behind feed `1`. `_selectedFeed` maps tabs through `_visibleTabs = [0, 2, 3]` (`home_page.dart:132-139`), so feed `1` is never selected and none of its code runs. Cristi Joy's review comments on both tickets say the same: deleting the feed (#2511) makes #2527 moot.

Ryan confirmed on 2026-11-06 that the Connections tab is gone for good. So the fix is deletion, not rewiring `PostBloc` onto `ConnectionsCache`.

## Goals

- No code path left that can dispatch `LoadConnectionPostsEvent` or build the connections empty state.
- `PostBloc` no longer takes, holds or loads a `ConnectionsBloc`.
- No user-visible change: Recent, Popular and Communities feeds behave as before.

## Non-goals

- **Feed numbering stays** (`_visibleTabs = [0, 2, 3]`, `_currentTabIndex` 0/2/3). The two label arrays indexed by feed id (`_activeCollapsedTabLabel` :1023-1028, `_buildTabSpecificErrorState` :2660-2664) keep their `'Connections'` slot so indexes 2 and 3 still line up. Renumbering is churn with no user effect.
- **`PostRepository.getConnectionPostsPaginated` stays.** `fullscreen_video_player.dart:1096` still calls it.
- `ConnectionsBloc`'s own `registerFactory` and its two `BlocProvider`s in `main.dart` stay; other screens use them.
- No new request, no backend change, no `RuntimeFlags` key.

## Anti-goals

- Leaving orphans behind: constants, imports, helpers or test helpers used only by the deleted path.
- Changing behaviour of `_isFetching`, `currentPage` or `hasMore` for the remaining feeds.

## Design (decided)

**`lib/features/home/pages/home_page.dart`** (#2511)
1. Delete `_loadConnectionPosts` (:212-223) and `_buildConnectionsEmptyState` (:2727-2734).
2. Delete the `case 1: // Connections tab` branches in `_refreshCurrentTab` (:300-308), the load-more switch (:1309-1317) and `_retryLoadPosts` (:2963-2965).
3. Empty state (:2571-2579): drop the `_currentTabIndex == 1` branch; the Community check becomes the first `if`.
4. `hydrateVideoFeedWithGlobalPosts: _currentTabIndex != 1` (:1751, :2933) is now always `true`, which is `PostCard`'s default (`post_card.dart:92`). Delete the argument.
5. Doc comment on `_visibleTabs` (:129-131): say feed 1 was removed (#2511) instead of "its code is left as it was".

**`lib/features/post/bloc/post_bloc.dart`** (#2527)
1. Delete `on<LoadConnectionPostsEvent>`, `_onLoadConnectionPosts` (:366-513), `_shouldFallbackToFilteredFeed` (:515-527), `_loadConnectionPostsFromFeedFallback` (:529-561), `_loadConnectionUserIds` (:563-590), `_connectionUserIdsFromState` (:592-598).
2. Delete constants `_connectionPageSize`, `_connectionFallbackFeedPageSize`, `_connectionPostsEndpointTimeout` (with its comment), `_connectionIdsFallbackTimeout` (:46-53).
3. Delete field `_connectionsBloc`, constructor parameter `connectionsBloc` and its initializer, and the three `connection/blocs/*` imports. Remove any other import `flutter analyze` then reports unused.

**`lib/features/post/bloc/post_event.dart`**: delete `LoadConnectionPostsEvent` (:128-141).

**`lib/main.dart:335`**: delete `connectionsBloc: getIt<ConnectionsBloc>(),`.

**Tests**
- `test/features/post/bloc/post_bloc_test.dart`: delete groups "Connected feed — primary path", "— fallback path (primary timed out)" and "— in-flight guard" (:406-621); delete `MockConnectionsBloc`, the `connectionsBloc` variable/setUp, every `connectionsBloc:` argument, the `verifyNever(() => connectionsBloc.add(...))` line (:76), the `buildConnection` helper (:953-967) and imports left unused.
- `test/features/post/bloc/post_bloc_community_test.dart`: drop `MockConnectionsBloc` from the `show` list, the variable, its setUp line and the constructor argument.
- `test/features/post/bloc/post_author_level_test.dart`: drop `_ConnectionsBloc`, its variable/setUp, the constructor argument and the `connections_bloc.dart` import.

## Verification

- No failing behaviour test is possible for code that cannot run. The red step is mechanical: after the test files stop passing `connectionsBloc`, they fail to compile until the parameter is removed.
- `git grep -n -E "LoadConnectionPostsEvent|_loadConnectionPosts|_buildConnectionsEmptyState|connectionsBloc:"` over `lib test` returns nothing.
- `flutter analyze --no-pub`: no new issues vs `origin/QA-branch`.
- Whole suite (local recipe: exclude the two hanging support tests): no new failures vs the recorded baseline, all of `test/features/post/` and `test/features/home/` green.
- Adversarial test loop from the repo `CLAUDE.md`, then one PR into `QA-branch` with #2511 and #2527 in `workItemRefs`.

## Expected requests (for the PR)

| Moment | Today | After |
| --- | --- | --- |
| Any screen open | 0 from this path (feed 1 unreachable) | 0 |
| Connections feed fallback (if feed 1 were reachable) | 1 `get-all-connections` page 1 per fallback, outside `ConnectionsCache` | path deleted |
