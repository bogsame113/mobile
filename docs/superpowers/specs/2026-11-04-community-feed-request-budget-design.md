# Community feeds: bounded requests per page — design

Work item: #2522 (Bug Rank #03). Parent: #2562. Related: #2524 (Rank #05), #2322 (Sharon).
Checked against `origin/QA-branch` at `a613738`.

## Why

Two community feeds load posts with one `getGroupPosts` request per community, on every page:

| Feed | Where | Today, per page |
| --- | --- | --- |
| Groups page → Community Feeds tab | `lib/features/group/pages/groups_page.dart` `_CommunityFeedsTab._load` (~2219-2322) | 1 `getMyGroups` + up to 50 `getGroupPosts`, **one after another** |
| Home → Community tab | `lib/features/post/bloc/post_bloc.dart` `_onLoadCommunityPosts` (~1281-1390) | up to 50 `getGroupPosts`, 4 at a time (the community list is already cached per refresh) |

A member of 50 communities sends ~50 requests per page scrolled. This breaks request-budget rule 1 (a call inside a loop). The groups page also breaks rule 3, because it fetches the community list again on every page.

**A second bug the ticket didn't mention (groups page):** `_hasNextPage` is only ever set to `true`. At the end of the feed, every scroll to the bottom fires another ~51 requests forever.

## Goals

- Both feeds send **at most 5 requests when opened or refreshed** (1 `getMyGroups` + up to 4 `getGroupPosts`) and **at most 4 per page after that**. A page whose posts are already buffered sends 0.
- The community list is read **once per open or refresh**, never per page.
- When every community is out of posts, the feed stops asking (fixes the groups page loop above).
- Tests count the calls, and the PR states the expected calls per page.

## Non-goals

- **No backend change.** We're not adding a post-service endpoint for posts from all my communities: membership is held in connection-service, and #2322 is already reworking server-side community visibility. That's where a single-call batch belongs. Revisit after #2322 lands.
- **No change to how the Recent feed loads its community list** (the unbounded `while (true)` over public communities). That is #2524.
- **No change to which posts appear.** Both tabs keep showing posts only from communities the user belongs to (`getMyGroups`, first page of 50, the same cap as today). They do **not** gain public communities the way Recent does.
- **No new hashtag filtering.** The home Community tab ignores `event.hashtag` today, and it keeps ignoring it.
- **Not "newest across all communities" on the first screen** *(decided in grilling)*. Each load reads only up to 4 communities, so a recent post in community #30 shows up after a few pages, not on open. This is the same trade Recent already makes. The "newest across all my communities" promise belongs to the server batch endpoint after #2322. The Community feed promises posts from the user's communities, roughly newest-first (see `CONTEXT.md`).

## Anti-goals (a failure even if the call count drops)

- The Recent feed and the Community tab resetting each other's paging, which would happen if they shared one saved feed state on the same `GroupRepository`.
- An empty feed, or "no posts", shown while unasked communities still have posts.
- A retry loop that keeps firing when the device is offline.
- A newer post showing up below older posts on either tab.

## Design (decided)

### 1. One bounded loader in `GroupRepository`

Split `getRecentCommunityPosts` into its two halves:

- **Community list** (unchanged): the existing my-groups + public-groups discovery stays in `getRecentCommunityPosts`.
- **One round of post fetching** becomes a private helper, e.g. `_fetchCommunityRound(feed, pageSize, tag)`. It's the existing code that picks the communities attempted least recently, asks **at most 4** of them at once, advances each one's next page, marks 403/404 as ended, maps the community summary onto each post, de-duplicates and buffers.

Add a public method for member-only feeds, e.g. `getMyCommunityPosts({required int pageSize, bool reset = false})`. It returns the same record shape as Recent: `({List<Post> posts, bool hasNextPage, bool incomplete})`.

- It keeps its own feed state (a second field, say `_myCommunityFeed`). Rename the class `_RecentCommunityFeed` to `_CommunityFeedState`, because it now holds both feeds' state. It never shares Recent's `_recentFeed`, because PostBloc uses one `GroupRepository` for both tabs. It captures the feed instance at the start, the way Recent does, so a refresh can't mix in an older request's results.
- On reset, or if the list isn't loaded yet: **one** `getMyGroups(pageNumber: 1, pageSize: 50)`. If that call fails, it **throws** (same as today, so the existing error UI appears). Keep groups with a non-empty id.
- **Filling a page** *(my call, after the builder check)*: if the buffer holds fewer than `pageSize` posts, run one round. If the buffer is still **empty**, run another round, picking only communities **not yet asked during this call**. Keep going until the buffer has at least one post, or every un-ended community has been asked once during this call. A community that failed or returned only posts already seen is not asked again in the same call. **Limit:** each call asks each community at most once, so a call sends at most as many requests as there are communities (≤ 50, the `getMyGroups` page size). A partial failure (one community times out, three are empty) does not stop the loop, so the remaining communities still get asked. Without this, a page whose 4 communities happen to be empty would show "no posts" while other communities still have some. The method sets `incomplete` when any request in the call failed with something other than 403/404.
- **Which communities a round asks:** the ones attempted least recently. Ties (communities not asked yet) are broken by their position in the community list, so the first round asks the first 4 communities that `getMyGroups` returned. Dart's `List.sort` is not stable, so the tie-break has to be explicit. This also applies to Recent, which only makes its order deterministic.
- A community counts as **ended** when its response has no items **or** `hasNextPage` is false. This is PostBloc's current rule. The helper uses it for Recent too: Recent currently ends a community only on `!hasNextPage`, and the only extra case is a server response with no items that still says `hasNextPage: true`. Ending that community is safe.
- `hasNextPage` = the buffer still holds posts, **or** any community is not ended. When the last community ends, this becomes false.
- Ordering: the buffer is sorted with `PostRepository.compareRecentPosts`, and the method returns up to `pageSize` posts from the top.
- **Community summary on posts** *(my call, after the builder check)*: always set `groupId: group.id`, as Recent does today. `post_card.dart` reads `groupId` directly, and every post from `/post/posts/groups/{id}` belongs to that community. Set `group` to `post.group` when it has a non-empty name, otherwise build it from the `Group`, turning a blank cover URL into null (PostBloc's rule). For Recent, the only change is that posts with a blank community name now show the real name. For the community tabs, the only change is that `groupId` is always filled.

The Recent feed's behaviour stays the same (one round per call, no fill loop), apart from the ended rule and the summary rule above.

### 2. Home Community tab (`PostBloc._onLoadCommunityPosts`)

- Call `getMyCommunityPosts(pageSize: _communityPageSize, reset: event.reset)` instead of looping over communities.
- Set `hasMore` from the method's `hasNextPage`. Today it is set from "got any posts"; the new method's `hasNextPage` already accounts for that.
- **When the repository returns no posts** *(my call)*: set `hasMore = false`, so scrolling at the bottom can't fire load after load (offline, or a server returning only posts already seen). Pull-to-refresh starts over. Base this on the repository's `posts`, not on what is left after the bloc drops deleted or already-shown posts. Otherwise a page made up only of deleted posts would stop paging too early. If the load was also `incomplete` and the list is empty, emit `PostErrorState`, so the existing error view and its retry button show instead of the "no community posts" empty state. (Per-community failures are caught inside the repository, so they reach the bloc only as `incomplete`. A `getMyGroups` failure still throws and goes down the bloc's existing `catch`, as today.) If posts are already showing, keep them and just stop paging.
- Keep the fallback `GroupRepository()` in a field (create it once), so the feed state isn't thrown away on every event when no repository is injected. Production always injects one (`main.dart:335`).
- **A refresh during a page load** *(decided in grilling)*: the handler runs concurrently, so a page load that started before a refresh can finish after it. Add a load generation counter, like `_recentLoadGeneration`, and bump it on reset. If a load comes back after a newer reset, discard it entirely: don't merge its posts, and don't touch `hasMore`, `_isFetching`, `currentPage` or the state, either in the success path or in `catch`. Without this, the older load's posts appear in the refreshed list, and an empty older result sets `hasMore = false` on the new feed.
- Keep: the reset/`_isFetching` guards, `_isSuccessfullyDeleted` filtering, de-duplication against posts already shown, the re-sort of the merged list, and the `DioException` → `PostNetworkErrorState` path.
- Remove `_communityGroups`, `_communityEndedGroupIds`, `_communityFanout` and `_withGroupSummary` / `_postGroupSummaryFromGroup` if nothing else uses them (check first). The state now lives in the repository.
- `_communityPageSize`: raise it from 5 to **10**. Each round asks a community for `pageSize` posts, so 5 would make most pages need a fresh round.

### 3. Groups page Community Feeds tab (`_CommunityFeedsTab._load`)

- Call `getMyCommunityPosts(pageSize: 10, reset: reset)` on the tab's existing `_groupRepository`.
- `_hasNextPage = result.hasNextPage`. This fixes the endless loading at the end of the feed.
- On a page load (not a reset), merge the new posts into `_posts` and **re-sort the whole list** with `PostRepository.sortRecentPosts`, the same way PostBloc does. Today the tab appends, which is fine when each page is older than the last. Rounds don't guarantee that.
- **A refresh during a page load** *(decided in grilling)*: use the same load generation guard as PostBloc. A reset bumps the generation and sets `_isLoadingMore = false`. A stale load drops its result and doesn't touch `_posts`, `_hasNextPage`, `_isLoadingMore` or `_errorMessage`.
- Remove `_currentPage`, `_postsPerGroup` and the tab's `_withGroupSummary` helpers if they end up unused.
- Error handling: if the community list call throws, the existing error view ("Unable to load community posts" with Try again) shows, as today. **When the repository returns no posts** *(my call)*: `_hasNextPage = false`. If it was also `incomplete` and `_posts` is empty, set `_errorMessage`, so the Try again view shows instead of "No community posts yet". That empty view has no pull-to-refresh, so the user would otherwise be stuck.

### Expected calls (to quote in the PR)

| Moment | `getMyGroups` | `getGroupPosts` |
| --- | --- | --- |
| Open / pull-to-refresh | 1 | ≤ 4 (more only while every community asked so far came back empty; never more than one per community) |
| Next page, buffer has ≥ 10 posts | 0 | 0 |
| Next page, buffer short | 0 | ≤ 4 |
| After every community has ended | 0 | 0 (no more page loads) |

Groups page only: the page's own community list (`groups_page.dart:46`) adds 1 more `getMyGroups` when the page opens. That's outside this change's scope; state it in the PR.

A failed page load during scrolling (no posts, `incomplete`) ends paging with no message, and pull-to-refresh starts over *(decided in grilling: no retry footer, since keeping paging alive would re-send on every scroll event while offline)*.

Worst case: a member of 50 communities where none has posts. In that case one load asks all 50, once (it has to, to know they are empty). Every load after that sends 0.

## Tests (decided)

Add to `test/features/group/repositories/recent_community_posts_test.dart`, using its `_Groups` fake (which counts calls), or to a sibling file with the same fake:

1. **Calls per page:** 50 communities, each with posts. Reset → 1 `getMyGroups`, ≤ 4 `getGroupPosts`. Each following page → 0 `getMyGroups`, ≤ 4 `getGroupPosts`.
2. **Stops at the end:** keep reading pages until `hasNextPage` is false. Then one more call sends 0 requests.
3. **Fills past empty communities:** the first 4 communities are empty and a later one has posts → the first page is not empty.
4. **Partial failure:** of the first 4 communities, 1 throws and 3 are empty, and a later one has posts → the page is not empty, and `incomplete` is true.
5. **Offline:** every `getGroupPosts` throws a non-403/404 error → it returns `posts: []` and `incomplete: true`, and asks each community at most once in that call.
6. **Repeated posts:** a community keeps returning the same posts with `hasNextPage: true` → the call finishes, asking that community at most once.
7. **Order:** the first round asks the first 4 communities in list order.
8. **Separate state:** interleave `getRecentCommunityPosts` and `getMyCommunityPosts` on one repository → neither one resets the other's paging.
9. **Recent unchanged:** the existing Recent tests still pass.

Update `test/features/post/bloc/post_bloc_community_test.dart` to stub `getMyCommunityPosts`. Check that:
- `hasMore` follows `hasNextPage`;
- the loader is called once per page, with `reset` set only on refresh;
- a load where the repository returns no posts sets `hasMore` false, so a second scroll event sends no call;
- an empty, `incomplete` first load emits an error state, not an empty `PostLoadedState`;
- a page load that finishes after a refresh changes nothing: its posts don't appear, and the refreshed feed still pages.

For the groups page tab, the test checks that `_hasNextPage` becomes false and scrolling then sends nothing. If the tab's `GroupRepository()` can't be swapped in a widget test without a large change, cover it through the repository tests above and say so in the PR.

## Coordination

- **#2322 (Sharon, To Do):** server-side visibility for community posts. These feeds keep calling the per-community endpoint, which already enforces access, so there's no conflict. A batched endpoint is a natural follow-up once #2322 lands.
- **#2524 (Rank #05):** owns Recent's unbounded community-list loop. This change moves Recent's post-fetching code into the shared helper but leaves the list loop alone. Whichever lands second rebases.

## Left to the builder

- Exact names of the new method, helper and field.
- Whether the new tests go in the existing Recent test file or a sibling.
- Small refactors needed to keep `flutter analyze` clean.

## Process (from repo CLAUDE.md)

Write a failing test first. Run `flutter analyze` and the test suite, then the adversarial test loop. Open the PR into `QA-branch` with #2522 in `workItemRefs`, and state the calls-per-page table in it. Nothing is committed or pushed without explicit approval.
