# Community Feeds Request Budget Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Both community feeds (Home → Community tab, Groups page → Community Feeds tab) send ≤ 5 requests on open/refresh and ≤ 4 per page after that. Today they send one `getGroupPosts` request per community (up to 50) on every page.

**Architecture:** Move the "one bounded round" of per-community fetching out of `GroupRepository.getRecentCommunityPosts` into a private helper. Add `getMyCommunityPosts`, which keeps its own feed state, reads the member community list once per reset, and fills a page round by round, asking each community at most once per call. PostBloc and the groups-page tab both call it and stop paging when it returns no posts.

**Tech Stack:** Flutter/Dart, flutter_bloc, mocktail, flutter_test.

**Spec:** `docs/superpowers/specs/2026-11-04-community-feed-request-budget-design.md` (work item #2522)

## Global Constraints

- Repo `veryfyd_mobile`. Branch from `origin/QA-branch`, e.g. `bug/2522-community-feed-request-budget`. PR into `QA-branch` with #2522 in `workItemRefs`.
- **Never commit, push or open the PR without the user's explicit approval for that action** (repo CLAUDE.md non-negotiable). The "Commit" steps below mean: stage, then ask.
- At most 4 `getGroupPosts` at once (existing constant `4` in `getRecentCommunityPosts`).
- Member community list: `getMyGroups(pageNumber: 1, pageSize: 50)`, once per reset.
- Community tabs use page size **10**.
- No backend change. Recent's community-list discovery loop is untouched (#2524).
- Home Community tab keeps ignoring `event.hashtag`.
- Running tests on this Mac requires the dartcv4/Ninja workaround in memory `local-test-env-workarounds`. Revert `pubspec.yaml`/`pubspec.lock` afterwards, and use `flutter analyze --no-pub`. Baseline QA-branch already has failing tests and analyzer issues: compare against base, not "all green".
- The PR description includes the spec's "Expected calls" table.

## Review Focus

1. **Refresh while a page is loading.** The older load's posts must not appear in the refreshed feed, and its result must not change `hasMore`/`_isFetching`/`_isLoadingMore` for the new feed. This is guarded in three places: the repository, PostBloc and the groups tab. → Task 1 test `refresh mid-flight discards the older load`, Task 2 test `refresh mid-flight drops the older page`, Task 3 test `stale page after refresh is dropped`.
2. **A page made up only of deleted or already-shown posts.** The bloc drops them, but paging must not stop while the repository still returned posts. → Task 2 test `filtered-out page keeps paging`.
3. **A community the user just left, or one that was deleted (403/404).** It is ended quietly, not counted as `incomplete`, and does not trigger the error view. → Task 1 test `403 ends the community without incomplete`.
4. **Joining or leaving communities.** Pull-to-refresh reads the list again, but scrolling doesn't. → Task 1 test `reset re-reads the community list`.
5. **Home Community tab with a hashtag active.** Same posts as with no hashtag (unchanged). → Task 2 test `hashtag is ignored`.

---

### Task 1: Bounded member-community loader in `GroupRepository`

**Files:**
- Modify: `lib/features/group/repositories/group_repository.dart` (`_RecentCommunityFeed` ~43-52, `getRecentCommunityPosts` ~65-208)
- Create: `test/features/group/repositories/my_community_posts_test.dart`
- Existing (must stay green): `test/features/group/repositories/recent_community_posts_test.dart`

**Interfaces:**
- Produces:
  ```dart
  Future<({List<Post> posts, bool hasNextPage, bool incomplete})>
  getMyCommunityPosts({required int pageSize, bool reset = false});
  ```
  It throws whatever `getMyGroups` throws when the list read fails. Its per-community failures are absorbed into `incomplete`.
- Private: rename `_RecentCommunityFeed` → `_CommunityFeedState` and add a `_CommunityFeedState _myCommunityFeed` field. A helper such as `Future<bool> _fetchCommunityRound(_CommunityFeedState feed, List<Group> batch, int pageSize, String? tag)` returns `true` if any request failed with something other than 403/404. The exact shape is the builder's call.

- [ ] **Step 1: Write the failing tests** in `my_community_posts_test.dart`

Use a `GroupRepository` subclass fake, like `_Groups` in `recent_community_posts_test.dart`. Give it a configurable community count, posts per community, empty/failing/403 sets, a "repeat page" set (always returns the same post ids with `hasNextPage: true`), and counters for `getMyGroups` and `getGroupPosts`. Tests:

| Test | Setup | Assertions |
| --- | --- | --- |
| `reset sends one list read and at most four post reads` | 50 communities, 3 pages each, 10 posts per page | after `getMyCommunityPosts(pageSize: 10, reset: true)`: myGroups == 1, groupPosts ≤ 4, `posts.length == 10`, `hasNextPage` |
| `later pages never re-read the list and ask at most four` | same | 5 more calls: myGroups stays 1; each call adds ≤ 4 groupPosts |
| `stops at the end` | 3 communities, 1 page, 2 posts each | loop until `!hasNextPage`; one more call adds 0 requests and returns `posts: []` |
| `fills past empty communities` | 10 communities, first 4 empty, `g5` has posts | first call `posts` not empty; groupPosts ≤ 8 |
| `partial failure keeps filling` | first 4: one throws `Exception`, three empty; `g5` has posts | `posts` not empty, `incomplete == true` |
| `offline asks each community once` | 6 communities, all throw | `posts` empty, `incomplete`, groupPosts == 6 |
| `repeated posts finish` | 1 community in repeat set, 1 normal with 1 page | second call finishes; that community asked ≤ 1 time in that call |
| `403 ends the community without incomplete` | 2 communities, `g1` throws `GroupRepositoryException(..., statusCode: 403)` | `incomplete == false`; next call doesn't ask `g1` |
| `reset re-reads the community list` | change the fake's list between resets | 2nd reset: myGroups == 2, posts come from the new list |
| `refresh mid-flight discards the older load` | delay `getGroupPosts` with a `Completer`; start call A (reset), then call B (reset) with a new list, complete A | B's results contain no post from A's list |
| `first round asks list order` | 10 communities with posts | first reset call asks exactly `g1`–`g4` |
| `separate state from Recent` | call Recent (reset), mine (reset), Recent (page 2), mine (page 2) | neither page 2 returns that feed's page 1 posts again; mine never calls `getPublicGroups` |
| `posts carry groupId and a named group` | server post with `group: null` | `post.groupId == community id`, `post.group!.name == community name` |

- [ ] **Step 2: Run, expect failure**

Run: `flutter test test/features/group/repositories/my_community_posts_test.dart`
Expected: compile error, `getMyCommunityPosts` isn't defined.

- [ ] **Step 3: Extract the round helper and add `getMyCommunityPosts`**

- Rename `_RecentCommunityFeed` → `_CommunityFeedState` (it's private, so only this file changes).
- Move the existing round body (pick by `lastAttempts`, `Future.wait` over the batch, 403/404 → `endedGroups`, `nextPages` advance, hashtag filter, `seenPostIds`, summary mapping) into the helper, unchanged except for:
  - ties in `lastAttempts` broken by position in `feed.groups` (insertion order), so the order is deterministic. `List.sort` is not stable;
  - ended when `response.items.isEmpty || !response.hasNextPage`;
  - summary: always `groupId: group.id`; `group:` keeps `post.group` if its name is non-empty after trim, otherwise `PostGroupSummary` from the `Group`, with blank `coverPhotoUrl` → `null`.
- `getRecentCommunityPosts` calls the helper once per call (same as today).
- `getMyCommunityPosts`:
  1. If `reset`, set `_myCommunityFeed = _RecentCommunityFeed()`. Capture `feed = _myCommunityFeed`.
  2. If `!feed.groupsLoaded`, call `getMyGroups(pageNumber: 1, pageSize: 50)` (let it throw), keep non-empty ids, and set `groupsLoaded = true`.
  3. Track `askedThisCall = <String>{}`. While `feed.pendingPosts.length < pageSize` and some community is not ended and not in `askedThisCall`: take the ≤ 4 least-recently-attempted such communities, run a round, and add them to `askedThisCall`. After a round, stop if `pendingPosts` is non-empty. This means the first round tops up the buffer, and further rounds only run while it's still empty.
  4. Sort, take `pageSize`, and return `hasNextPage: pending.isNotEmpty || any community not ended`, plus `incomplete`.

- [ ] **Step 4: Run, expect pass**

Run: `flutter test test/features/group/repositories/`
Expected: all of `my_community_posts_test.dart` and `recent_community_posts_test.dart` pass.

- [ ] **Step 5: Commit (after approval)**

```bash
git add lib/features/group/repositories/group_repository.dart test/features/group/repositories/my_community_posts_test.dart
git commit -m "#2522 Bounded member-community post loader"
```

---

### Task 2: Home Community tab uses the loader

**Files:**
- Modify: `lib/features/post/bloc/post_bloc.dart` (fields ~25-34, `_onLoadCommunityPosts` ~1281-1390, `_withGroupSummary`/`_postGroupSummaryFromGroup` ~1392-1415)
- Rewrite: `test/features/post/bloc/post_bloc_community_test.dart`

**Interfaces:**
- Consumes: `GroupRepository.getMyCommunityPosts` from Task 1.

- [ ] **Step 1: Rewrite the failing tests**

Keep the file's mocktail setup (`MockGroupRepository`, `loadPage`), but stub `getMyCommunityPosts` and drop the `getMyGroups`/`getGroupPosts` stubs. Tests:

| Test | Stub | Assertions |
| --- | --- | --- |
| `one loader call per page, reset only on refresh` | returns 10 posts, `hasNextPage: true` | reset + 2 pages → `verify(getMyCommunityPosts(pageSize: 10, reset: true)).called(1)`, `reset: false` called 2; `getMyGroups`/`getGroupPosts` never called |
| `hasMore follows hasNextPage` | `hasNextPage: false` | another `loadPage()` → no new loader call |
| `empty result stops paging` | page 2 returns `posts: []`, `hasNextPage: true` | a 3rd `loadPage()` → no new loader call; state still `PostLoadedState` with page 1 posts |
| `filtered-out page keeps paging` | page 2 returns posts already shown on page 1, `hasNextPage: true` | 3rd `loadPage()` → loader called again |
| `empty incomplete first load shows the error` | reset returns `posts: []`, `hasNextPage: true`, `incomplete: true` | state is `PostErrorState` |
| `merged list is newest first` | page 2 holds a post newer than page 1's | state posts sorted by `PostRepository.sortRecentPosts` |
| `refresh mid-flight drops the older page` | hold the page call on a `Completer`; then `reset: true` returns posts B with `hasNextPage: true`; complete the held call. Run it twice: once completing with posts A, once with `posts: []` | final state holds B only, with no A; a following `loadPage()` still calls the loader (the stale call didn't clear `hasMore`) |
| `hashtag is ignored` | `LoadCommunityPostsEvent(reset: true, hashtag: 'x')` | loader called with `pageSize: 10, reset: true` (no hashtag parameter exists) |

- [ ] **Step 2: Run, expect failure**

Run: `flutter test test/features/post/bloc/post_bloc_community_test.dart`
Expected: FAIL. The bloc still calls `getMyGroups`/`getGroupPosts`.

- [ ] **Step 3: Rewire `_onLoadCommunityPosts`**

- Set `_communityPageSize = 10`. Delete `_communityFanout`, `_communityGroups`, `_communityEndedGroupIds`, and the two summary helpers (grep first to confirm nothing else uses them).
- Add a field `late final GroupRepository _communityRepository = _groupRepository ?? GroupRepository();` and use it here.
- Call `getMyCommunityPosts(pageSize: _communityPageSize, reset: event.reset)`. If `result.posts.isEmpty`: set `hasMore = false`. If the list shown is empty and the result is `incomplete`, emit `PostErrorState(message: 'Unable to load community posts')`. Otherwise, emit the current posts as `PostLoadedState`. If posts came back, set `hasMore = result.hasNextPage`.
- Add `int _communityLoadGeneration`. Bump it on reset and capture it at the start of each call. After the `await`, and again in `catch`: if it changed, return without touching `hasMore`, `_isFetching`, `currentPage` or emitting anything.
- Keep the guards, `_isSuccessfullyDeleted`, `_deduplicatePosts`, the re-sort, and the outer `catch`.

- [ ] **Step 4: Run, expect pass**

Run: `flutter test test/features/post/bloc/`
Expected: the community tests pass. `post_bloc_test.dart` has no new failures compared with base.

- [ ] **Step 5: Commit (after approval)**

```bash
git add lib/features/post/bloc/post_bloc.dart test/features/post/bloc/post_bloc_community_test.dart
git commit -m "#2522 Home Community tab loads through the bounded loader"
```

---

### Task 3: Groups page Community Feeds tab uses the loader

**Files:**
- Modify: `lib/features/group/pages/groups_page.dart` (`_CommunityFeedsTabState` ~2182-2330)
- Test: `test/features/group/pages/community_feeds_tab_test.dart` (create)

**Interfaces:**
- Consumes: `GroupRepository.getMyCommunityPosts` from Task 1.

- [ ] **Step 1: Write the failing widget test**

`_CommunityFeedsTabState` builds `GroupRepository()`, which pulls `ApiClient` from GetIt. In the test, register a mocktail `ApiClient` in `GetIt.instance`, with `get` answering `/connection/organizations/my` (3 communities) and `/post/posts/groups/{id}` (1 page, 2 posts each). Pump `GroupsPage` and open the Community Feeds tab, or pump the tab through whatever public entry exists. Tests:
- `end of feed stops loading`: scroll to the bottom 3 times → the `/post/posts/groups/` request count stays at 3, and no loading row is shown.
- `empty incomplete load shows Try again`: every `/post/posts/groups/` throws a `DioException` → "Unable to load community posts" is visible, "No community posts yet" is not.
- `stale page after refresh is dropped`: hold a page load's `/post/posts/groups/` response, trigger pull-to-refresh, then release it → only the refreshed posts show, and scrolling still loads more.

If pumping the tab takes more than a GetIt registration (e.g. `GroupsPage` needs many providers), skip the widget test. Rely on Task 1's tests, note it in the PR, and go straight to Step 3.

- [ ] **Step 2: Run, expect failure**

Run: `flutter test test/features/group/pages/community_feeds_tab_test.dart`
Expected: `end of feed stops loading` FAILS (request count grows with each scroll).

- [ ] **Step 3: Rewire `_load`**

- Add `int _loadGeneration`. A reset bumps it and sets `_isLoadingMore = false`. Each call captures it, and after the `await` (and in `catch`) returns without `setState` if it changed.
- Call `_groupRepository.getMyCommunityPosts(pageSize: 10, reset: reset)`.
- If `result.posts.isEmpty`: `_hasNextPage = false`. If `_posts` is empty (or this is a reset) and the result is `incomplete`, set `_errorMessage = 'Unable to load community posts'`.
- Otherwise: `_hasNextPage = result.hasNextPage`. On reset, `_posts = result.posts`. On a page load, add the new posts not already shown to `_posts`, then `_posts = PostRepository.sortRecentPosts(_posts)`.
- Delete `_currentPage`, `_postsPerGroup` and the tab's `_withGroupSummary`/`_postGroupSummaryFromGroup` if they are now unused. Keep the existing `catch` for list-read failures.

- [ ] **Step 4: Run, expect pass**

Run: `flutter test test/features/group/`
Expected: PASS.

- [ ] **Step 5: Commit (after approval)**

```bash
git add lib/features/group/pages/groups_page.dart test/features/group/pages/community_feeds_tab_test.dart
git commit -m "#2522 Groups Community Feeds tab: bounded loads, stop at end of feed"
```

---

### Task 4: Verify, adversarial loop, PR

- [ ] **Step 1:** `flutter analyze --no-pub`. Expected: no new issues in touched files compared with base `origin/QA-branch`.
- [ ] **Step 2:** Run the full `flutter test`. Expected: the failing set is the same as on base; none of the new tests fail.
- [ ] **Step 3:** Run the adversarial test loop from the repo CLAUDE.md: a fresh agent each round, until one returns zero findings. Brief it with the spec, this plan's Review Focus, and the test-env workarounds.
- [ ] **Step 4:** Revert any `pubspec.yaml`/`pubspec.lock` changes made by the test-env workaround.
- [ ] **Step 5 (after approval):** push and `az repos pr create` into `QA-branch`, with #2522 in work items. Include the "Expected calls" table from the spec in the description, mention #2322 and #2524, and say whether the Task 3 widget test was skipped. Also state: (a) the Groups page sends +1 `getMyGroups` from its own list (out of scope), and (b) the first screen covers up to 4 communities, not the newest across all of them (the server batch after #2322 fixes this).
