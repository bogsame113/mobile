# Popular can show a load that finished late (Bug Rank #18, #2561)

**Date:** 2026-11-10
**Work item:** #2561 (parent #2562, bug rank 18 of 18 under #2403)
**Base:** `origin/QA-branch` at 6fa67143
**Branch:** `bugfix/2561-popular-stale-load`, PR into `QA-branch` with #2561 in `workItemRefs`

## Problem

The ticket (written against ed4eb43) says Popular, Connections and Community lack
the stale-load check that Recent has. On 6fa67143 only Popular still does:

- **Connections:** `_onLoadConnectionPosts` is gone. #2527 (696aa2c4) removed it
  after #2511 removed the home Connections feed. Nothing to fix.
- **Community:** `_onLoadCommunityPosts` (post_bloc.dart:1104) gained
  `_communityLoadGeneration` / `_communityResetGeneration` and a stash in #2522.
  Nothing to fix.
- **Popular:** `_onLoadPopularPosts` (post_bloc.dart:277) has one `await`
  (`getPopularPostsPaginated`, :307) and nothing after it checks whether a newer
  load has started.

PostBloc's default event transformer runs handlers concurrently, so two
`LoadPopularPostsEvent`s, or a Popular load and a Recent/Community load, can be in
flight at once. When a Popular load that started earlier finishes last it:

1. **Overwrites the newer list.** On a reset it emits `PostLoadedState(sortedPosts)`
   (:331), replacing what the newer load showed. As a next page (`reset: false`) it
   appends its posts to whatever list is on screen (:322-329).
2. **Lands on another tab.** `HomePage._onTabChanged` (home_page.dart:231) calls
   `resetPagination()` and then loads the new tab. `resetPagination()` bumps the
   Recent and Community generations but nothing Popular checks, so a slow Popular
   load still running when the user switches to Recent or Community emits Popular
   posts into that tab. A slow Popular *next page* does the same (appends Popular
   posts to the Recent/Community list).
3. **Changes the newer load's paging.** `currentPage`, `hasMore` and `_isFetching`
   are shared by all tabs. The late load sets `hasMore` (:320), runs `currentPage++`
   (:334) and, in `finally`, `_isFetching = false` (:355) while the newer load is
   still running, which lets a scroll fire a duplicate next-page request or skip a
   page.
4. **Shows a stale error.** If the late load throws, it emits `PostErrorState` /
   `PostNetworkErrorState` over the newer list.

Trigger (from the ticket): pull-to-refresh on Popular on a slow network, then save
an edit, which reloads; the first refresh finishes after the reload and the pre-edit
posts come back until the next reload. Also: switch away from Popular while it is
still loading.

## Intent

A Popular load that a newer Popular reset or a `resetPagination()` has superseded
has no effect at all: no state emitted (success or error), no change to
`currentPage`, `hasMore` or `_isFetching`. This is the same rule Recent follows
(post_bloc.dart:174, 212-253, 273).

Non-goals: Recent, Community, Connections loaders (see above); `_onRefreshSinglePost`,
`_onFetchPostsByAuthor` and other handlers that also emit after an `await`; moving
the tabs off shared `currentPage`/`hasMore`; any network or server change. No new
requests.

Anti-goals:
- A newer Popular load dropping its own result (the check must compare against the
  generation captured *at the start of that load*).
- A dropped load leaving `_isFetching` stuck `true`, which would stop paging.
- Changing what a single, un-raced Popular load shows or how it pages (#2434's
  "next page goes after the posts already shown" behaviour stays).

## Design

Add `int _popularLoadGeneration = 0;` next to the other generation fields.

- `resetPagination()` bumps it (alongside `_recentLoadGeneration` and
  `_communityLoadGeneration`).
- `_onLoadPopularPosts`, inside the existing `if (event.reset)` block, bumps it.
- After the reset/`hasMore` early returns, capture
  `final generation = _popularLoadGeneration;` before `_isFetching = true`.
- Right after `getPopularPostsPaginated` returns:
  `if (generation != _popularLoadGeneration) return;`
- First line of `catch`: same check, return without emitting.
- `finally`: `if (generation == _popularLoadGeneration) _isFetching = false;`

A dropped Popular page is not kept for later (unlike Community's stash): Popular
pages come straight from the server by page number with no client-side buffer, so
the newer load re-reads what it needs.

Why not bump on a Recent/Community reset too: a Popular load can only be in flight
on another tab after a tab switch, and every tab switch calls `resetPagination()`
first. Pull-to-refresh and hashtag taps reload the *current* tab.

### Opening a profile no longer resets the home feed's paging

`PostBloc` is one app-wide instance (main.dart:817). `UserProfileViewPage
._preloadUserPosts()` (lib/features/profile/pages/user_profile_view.dart:519-521)
calls `postBloc.resetPagination()` every time another user's profile loads
(author tap, mention tap; your own profile returns before it), then sends `FetchPostsByAuthor`, which PostBloc ignores
(post_bloc.dart:640, "DEPRECATED ... Do absolutely nothing"). HomePage does not
reload when the user comes back.

With the Popular check above, that call would drop an in-flight Popular load: open
an author's profile while Popular's first load (`showLoading: true`) is running and
the tab shows the skeleton on return until a pull-to-refresh; open it during a
pull-to-refresh and the refresh is dropped. Recent and Community already behave
this way today.

**Decision (Ryan, 2026-11-10):** remove the `postBloc.resetPagination();` line from
`_preloadUserPosts()`. Leave the `FetchPostsByAuthor` dispatch and the rest of the
method alone (removing the dead event is out of scope). The profile page does not
use PostBloc's paging: `UserPostPage` keeps its own list (user_post_page.dart:48)
and only listens to PostBloc. This also stops the same skeleton/dropped-refresh
problem for Recent and Community.

## Tests (post_bloc_test.dart)

Hold `getPopularPostsPaginated` on a `Completer` per call, as the existing
"Cross-tab request ordering" group does for Recent. Write them first and see them
fail on 6fa67143.

1. **Two Popular resets, first finishes last:** reset A (held), reset B returns
   `['new']`; complete A with `['old']`. Final list is `['new']`; `currentPage` is 2;
   `isFetching` is false.
2. **Popular → Recent tab switch:** Popular reset held; `resetPagination()`; Recent
   reset returns `['recent']`; complete Popular with `['popular']`. Final list is
   `['recent']`.
3. **Popular → Community tab switch:** same with `LoadCommunityPostsEvent` (needs a
   mocked `GroupRepository.getMyCommunityPosts`).
4. **Stale Popular next page after a tab switch:** Popular reset loads, then a
   next-page load is held; `resetPagination()` + Recent reset; complete the next page.
   Recent's list has no Popular posts, and `currentPage`/`hasMore` are Recent's.
5. **Stale error is ignored:** Popular reset A held; reset B returns `['new']`; A
   completes with an error. State stays `PostLoadedState(['new'])`.
6. **`_isFetching` not cleared by the stale load:** reset A held, reset B held;
   complete A; `isFetching` is still true; complete B; `isFetching` false.
7. Existing Popular tests (paging order, cross-tab Recent→Popular) still pass.

In `test/features/profile/pages/user_profile_view_rebuild_test.dart` (or a sibling
file reusing its harness, which already provides a `MockPostBloc`):

8. **Opening a profile leaves the feed's paging alone:** open another user's
   profile and `verifyNever(() => postBloc.resetPagination())`. Fails on
   6fa67143. (Your own profile never reaches `_preloadUserPosts()`, so a test for
   it would pass either way and is left out.)

## Done when

- Tests above pass and fail without the change.
- `flutter analyze` clean on touched files; full suite shows no new failures against
  the QA-branch baseline.
- Adversarial test loop from the repo CLAUDE.md clears.
- PR into `QA-branch` with #2561 in `workItemRefs`; the description notes that
  Connections (#2527) and Community (#2522) were already fixed, so the ticket's
  other two loaders need no change, and that opening a profile no longer resets the
  home feed's paging (and why).
