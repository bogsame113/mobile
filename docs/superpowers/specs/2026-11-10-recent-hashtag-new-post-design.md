# Recent filtered by a hashtag shows your new post without that hashtag (Bug Rank #17, #2560)

**Date:** 2026-11-10
**Work item:** #2560 (parent #2562, bug rank 17 of 18 under #2403)
**Base:** `origin/QA-branch` at 5ade8eb8
**Branch:** `bugfix/2560-recent-hashtag-new-post`, PR into `QA-branch` with #2560 in `workItemRefs`

## Problem

`PostBloc` remembers each post the user creates for 5 minutes
(`_recentlyCreatedPosts`, lib/features/post/bloc/post_bloc.dart:42) so a just-made
post is not lost when the server's page does not include it yet (#2520). Two places
put those posts on screen without looking at the hashtag filter the Recent tab is
showing:

1. **Reload.** `_onLoadPosts` sends the hashtag to the server, then on a reset load
   calls `_mergeRecentlyCreatedPosts(merged)` (post_bloc.dart:237, function at :377),
   which adds every remembered post. So for 5 minutes after posting, filtering Recent
   by any hashtag shows your post at the top even if it does not use that hashtag.
   (The ticket cites :242/:619 at ed4eb43; the code has moved.)
2. **Upload finishing.** Posting uploads in the background. When `PostCreationSuccess`
   arrives and the Recent tab is showing, `HomePage` sends `InsertCreatedPostEvent`
   (lib/features/home/pages/home_page.dart:2168), and `_onInsertCreatedPost`
   (post_bloc.dart:~620) puts the post at the top of the shown list. If the user is
   browsing Recent filtered by `#foo` when an untagged upload finishes, it appears
   there. Included at Ryan's request (2026-11-10); the ticket names only (1).

## Intent

A hashtag-filtered Recent list shows only posts that carry that hashtag, judged the
way the server judges it. A post the user just made that *does* carry the hashtag
still shows up immediately under that filter — that is what the merge exists for,
and dropping it while a filter is on would bring back #2520 in filtered views
(Ryan chose "keep matching ones" over "skip the merge while filtered").

Non-goals: Popular and Community tabs (neither merges or inserts remembered posts;
group posts are never remembered, `_rememberRecentlyCreatedPost` skips them);
changing the server; changing the 5-minute retention or the edit/delete bookkeeping.

Anti-goal: a filtered list that disagrees with the server about what "has the
hashtag" means — e.g. hiding your `#Foo` post under `#foo`, or the server returning
a post the client then refuses to merge.

## The matching rule (mirror of post-service)

post-service (`PostsController` → `HashtagHelper.NormalizeHashtag`, then
`UserPostsService.cs:1611-1626`) treats a post as matching tag `t` when, with
`needle = "#" + t` lowercased:

- `post.Tags` contains `needle` exactly (tags are saved lowercased with `#` at
  create/edit time, merged from the request's tags and the `#words` in the text), **or**
- `post.Content` contains `needle` case-insensitively as a substring (`ILIKE '%#foo%'`),
  so `#fun` also matches `#funny`.

`NormalizeHashtag` trims, adds a leading `#` if missing, rejects anything not matching
`^#[A-Za-z0-9_]+$`, and lowercases. A rejected filter makes `PostsController` answer
**400** (PostsController.cs ~150-165), so the Recent load fails and the phone shows
its error / network-error state.

### Community posts use a different rule

Recent also shows community (group) posts. Those do not go through post-service's
filter: `GroupRepository._fetchCommunityRound` (lib/features/group/repositories/group_repository.dart:362-371)
filters them on the phone. It builds a token set from `post.tags` (leading `#` stripped,
lowercased) plus every `#word` in the content (`#([\p{L}\p{N}_]+)`, unicode, lowercased),
and requires the filter tag (trimmed, leading `#` stripped, lowercased) to be **exactly**
one of them, so `#fun` does *not* match `#funny` here.

Group posts never reach fix 1 (`_rememberRecentlyCreatedPost` skips them), but they do
reach fix 2: `PostCreationBloc` is app-wide (lib/main.dart:818) and group screens upload
through it (group_detail_page.dart:892, groups_page.dart:564), and the `HomePage`
listener inserts any successful post while Recent is showing.

### Helpers

The rule applied to a post is the rule the reload would apply to it, so an inserted
post never disappears on the next reload (my call, from the anti-goal above):

- **Regular post** (`!_isGroupPost(post)`): post-service rule — `needle = '#' + tag`;
  `post.tags.any((t) => t.trim().toLowerCase() == needle) || post.content.toLowerCase().contains(needle)`.
- **Group post**: the community rule. Move the token test out of `_fetchCommunityRound`
  into one shared function (e.g. a static `GroupRepository.postHasHashtag(Post, String tag)`
  or a top-level function in a small shared file — builder's call), and have both
  `_fetchCommunityRound` and `PostBloc` call it. `_fetchCommunityRound`'s behaviour
  must not change.

Filter normalisation in `PostBloc`: trim, strip one leading `#`, lowercase.
- empty / null → **no filter**;
- not `[A-Za-z0-9_]+` → **matches nothing** (my call): post-service rejects it with
  400, so no post should be shown as belonging to it; fix 2 then skips the insert
  (the post is still remembered). Fix 1 never runs in that case because the load fails.

Deliberately not mirrored (my call, negligible): `_` acting as a LIKE wildcard in the
server's `ILIKE`; comma-separated multi-hashtag filters (the app only ever sends one).

## Design

### `PostBloc` state

New field holding the filter the Recent list on screen was last loaded with, in the
normalised form above (no filter / a tag / invalid). Name and representation are the
builder's call. Set in `_onLoadPosts` from `event.hashtag` on **reset loads only**,
before the network call so the latest event wins (consistent with
`_recentLoadGeneration`). A next-page load extends the list it was loaded into and
does not change its filter. This matters because `PostCard` outside Home
(post detail, group pages, search, …) sends its own `LoadPostsEvent(reset: true,
hashtag: tag)` on a tag tap to the app-wide `PostBloc` (post_card.dart:4743), while
`HomePage._activeHashtag` stays unchanged and Home's later next-page loads pass it
(null). `HomePage` clears its filter when the Recent tab is (re)selected via
`_loadPosts` (reset, no hashtag).

### Reload (fix 1)

`_mergeRecentlyCreatedPosts` takes the current filter; after pruning and the
existing-id check, it keeps only remembered posts that match it (all of them when
there is no filter). Call site at :237. No filter → behaviour unchanged.

### Upload finishing (fix 2)

`_onInsertCreatedPost`: still calls `_rememberRecentlyCreatedPost(createdPost)` (so the
post comes back when the filter is cleared and Recent reloads; for a group post this
call is already a no-op). Then, if a filter is set and the post does not match it
(regular or community rule by post type; an invalid filter matches nothing), return
without emitting — the shown list is left as is. Otherwise unchanged.

`HomePage` is not changed: it still sends the event and still calls `_scrollToTop()`
(harmless when nothing was inserted). The "upload finished on another tab" path
switches to Recent through `_loadPosts`, which clears the filter, so it is unaffected.

### Not touched

`_onCreatePost` and `_onCreatePostWithMedia` also insert at the top without a filter
check, but nothing in `lib/` or `test/` dispatches `CreatePostEvent` or
`CreatePostWithMediaEvent` (checked on 5ade8eb8). Left alone; not in scope.

`_onSharePostToFeed` (post_bloc.dart, `SharePostToFeedEvent`) puts a new share at the
top of whatever list is showing (Recent, Popular or Community) without a filter check,
so a share whose caption lacks the filter hashtag shows in a filtered list until the
next reload. Out of scope (decided after review): the bloc only knows the Recent list's
filter, and a share can come from any tab; fixing it needs the bloc to know which list
and filter are showing. Candidate follow-up ticket.

The legacy `result == true` path in `HomePage._navigateToCreatePost` (:373) reloads
with no hashtag while `_activeHashtag` may still be set — a pre-existing mismatch,
out of scope.

## Tests (write first, see them fail)

In test/features/post/bloc/post_bloc_test.dart, using the existing
`MockPostRepository` / `MockGroupRepository` setup:

Reload:
1. Remembered post with no hashtag; reset load with `hashtag: 'foo'` returning an empty
   page → the post is **not** in the emitted list. (Fails today.)
2. Remembered post whose content has `#Foo`; reset load with `hashtag: 'foo'` → kept.
3. Remembered post with `tags: ['#foo']` and no `#` in the content; reset load with
   `hashtag: '#foo'` → kept (also covers the leading-`#` filter form).
4. Reset load with no hashtag → every remembered post is merged (regression guard).

Upload finishing:
5. Recent loaded with `hashtag: 'foo'`; `InsertCreatedPostEvent` with an untagged post →
   no new state with that post. (Fails today.) Then a reset load with no hashtag →
   the post is merged (it was still remembered).
6. Recent loaded with `hashtag: 'foo'`; `InsertCreatedPostEvent` with content `#foo` →
   inserted at the top.
7. Recent loaded with no hashtag; `InsertCreatedPostEvent` with an untagged post →
   inserted (regression guard).
8. Recent loaded with `hashtag: 'fun'`; `InsertCreatedPostEvent` with a **group** post
   whose content is `#funny` → not inserted (community rule is exact); a group post with
   `#fun` → inserted.
9. A filter that is not `[A-Za-z0-9_]+` (e.g. `'café'`) whose load fails like the
   server's 400 (`PostNetworkErrorState`); `InsertCreatedPostEvent` with a regular post
   containing that text → state stays `PostNetworkErrorState`.
10. An edited remembered post is merged under its new hashtag.
11. Filter `foo`, then a next-page load with no hashtag → an untagged upload is still
    not inserted (paging does not change the filter).
12. A regular post with `#funny` under filter `fun` → merged and inserted (server rule,
    not the community rule).
13. Filter `'#Foo'`; upload with `tags: ['#foo']` and no hashtag in the text → inserted.

Community matcher: the existing community-filter tests (post_bloc_community_test.dart
and any GroupRepository tests) still pass unchanged after the token test moves.

Remembering a post: `InsertCreatedPostEvent` while no filter is set, or a test helper
that drives it — builder's call.

## Done means

- The tests above pass; `flutter analyze` clean; full `flutter test` shows no new
  failures against the QA-branch baseline (see memory note on known pre-existing
  failures).
- Adversarial test loop from the repo CLAUDE.md clears with zero findings.
- PR into `QA-branch` with #2560 in `workItemRefs`.

## Left to the builder

Helper placement and names (including where the shared community matcher lives);
how the stored filter is represented; exact test helpers and fixtures.
