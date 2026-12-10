# Group-page post delete reaches the home feed (Bug Rank #16, #2559)

**Date:** 2026-11-09
**Work item:** #2559 (parent #2562, bug rank 16 of 18 under #2403)
**Base:** `origin/QA-branch` at 9efb46a
**Branch:** `bugfix/2559-group-delete-home-feed`, PR into `QA-branch`

## Problem

`GroupDetailPage._deleteCommunityPost` (lib/features/group/pages/group_detail_page.dart:522)
deletes a post through `PostRepository().deletePost` directly and removes it from
the page's own list. It never tells `PostBloc`. `PostBloc._onDeletePost`
(lib/features/post/bloc/post_bloc.dart:504) is the only place that fills
`_successfullyDeletedPostIds`, and the home feed filters on that set when it
merges a Recent page, a Popular page and the Community tab. So after a delete on
a group page, Home (Recent's community posts, Community tab) keeps showing the
post until the next reload. Since #2520 the page cache is cleared, so a reload
does drop it.

Who hits it: `PostCard` shows the "Delete from Community" entry, which calls
`onCommunityPostDeleted`, only when the viewer can moderate the post and the
post is not their own (lib/features/post/widgets/post_card.dart:4273). So a
creator, admin or moderator deleting another member's post on a group page is
affected. Anyone deleting their own post, moderator or not, uses the regular
"Delete" entry, which goes through `DeletePostEvent` and already works.

## Design

Tell `PostBloc` about the deletion after the repository call succeeds. No
network call is added or moved.

### `PostBloc`

- New event `PostDeletedExternallyEvent({required String postId})` in
  lib/features/post/bloc/post_event.dart, `props` `[postId]`.
- The bookkeeping `_onDeletePost` runs after a successful repository call moves
  into one helper, `_applyPostDeleted(String postId, List<Post> currentPosts, Emitter<PostState> emit)`:
  add the id to `_successfullyDeletedPostIds`, remove it from
  `_recentlyCreatedPosts`, emit `PostDeletedState(deletedPostId: postId,
  updatedPosts: <current posts without the id>)`. `_onDeletePost` keeps its
  repository call, its `postsBeforeDelete` fallback and its error path, and
  behaves exactly as before.
- New handler `_onPostDeletedExternally`: loaded state → the helper;
  `PostNetworkErrorState` → re-emitted with the id filtered from `cachedPosts`
  (home shows those under the error bar); any other state → only records the id,
  emits nothing (no list to edit; the next load filters the id). This
  deliberately avoids the existing `_onDeletePost` quirk that turns a non-loaded
  state into an empty `PostDeletedState`; `_onDeletePost` itself is not changed.

### `GroupDetailPage`

In `_deleteCommunityPost`, `final postBloc = context.read<PostBloc>();` before
the `try` (PostBloc is app-wide, so the event still arrives if the page closes
mid-DELETE), then right after `await PostRepository().deletePost(post.id)`
succeeds and before the audit write, no `mounted` guard:

```dart
postBloc.add(PostDeletedExternallyEvent(postId: post.id));
```

`PostBloc` is a global `BlocProvider` (lib/main.dart:817), so the page's
context reaches it. The audit write, `_handlePostDeleted`, both snackbars and
the `catch` block stay as they are. Imports for `flutter_bloc`, `post_bloc.dart`
and `post_event.dart` are added only if the file lacks them.

### Effects elsewhere

All through the existing `PostDeletedState`, which these surfaces already
handle:

- Home Recent and Community tab: the bloc's `posts` lose the id now; a later
  page merge or reload filters it through `_isSuccessfullyDeleted`.
- Hashtag page, user posts page, profile post collection, post detail: drop the
  post as they do for a card-menu delete.
- `PostCard`'s own listener ignores the state because `_isDeletingPost` is
  false on every card, so no second "Post deleted successfully!" banner.
- Home's `PostBloc` listener excludes `PostDeletedState` from the
  created-post insert path, so nothing else fires.

### Request budget

Adds 0 requests. A community delete still makes one DELETE and one audit POST,
as before. The PR description states this.

## Tests

### Bloc (test/features/post/bloc/post_bloc_test.dart), 4 tests

1. Loaded bloc with posts `gone`, `keep-me`; `PostDeletedExternallyEvent(postId: 'gone')`
   emits `PostDeletedState(deletedPostId: 'gone', updatedPosts: [keep-me])` and
   `repo.deletePost` is never called.
2. After that event, a `LoadPostsEvent(reset: true)` whose page returns `gone`
   again yields a loaded state without `gone`.
3. Bloc in `PostInitialState`; the event emits nothing, and a following load
   that returns `gone` still filters it.
4. Bloc in `PostNetworkErrorState`; the event re-emits it with the id gone from
   `cachedPosts`, and `repo.deletePost` is never called.

Red on base: the event does not exist, so the file does not compile.

### Widget (new test/features/group/pages/group_detail_page_delete_test.dart), 2 tests

Same shape as test/features/post/pages/hashtag_posts_page_post_updates_test.dart:
a fake `ApiClient` registered in GetIt answers the group GET, the group posts
GET and the DELETE, and throws for everything else; the page treats the failed
members, top members and pending-posts loads as empty and swallows the failed
audit POST. The group has moderation rights and one post by another author.
`PostBloc` is a `MockBloc`. Open the card
menu, tap the community delete, confirm, then assert the mock bloc received
`PostDeletedExternallyEvent(postId: <id>)`, the DELETE was sent once, and the
card is gone. Red on base. Second test: a failed DELETE sends no event, the card
stays, and the failure snackbar shows.

Fallback: if the page's initial load needs fakes beyond those listed (the plan
checks `_loadGroupDetails` first), the widget test is dropped, the bloc test
stands alone, and the fix is reproduced on a device before the PR. The plan
and the PR say which happened.

## Verification

- `flutter analyze --no-pub --fatal-infos --fatal-warnings` on the touched
  files: no issues, apart from the pre-existing `unused_field` `_apiClient`
  warning in group_detail_page.dart (present on QA-branch, left alone).
- Whole suite minus the two Clipboard tests that hang locally, compared against
  `QA-branch`: no new failure.
- Adversarial loop per the repo CLAUDE.md until an agent returns zero findings.
- PR into `QA-branch` with #2559 in `workItemRefs`. No commit, push or PR
  without the user's explicit yes for that action.

## Out of scope

- The `_onDeletePost` quirk of emitting an empty `PostDeletedState` from a
  non-loaded state (pre-existing, same for the card-menu delete).
- Hide, lock, pin and comments toggles on the group page also bypass
  `PostBloc`; they do not remove a post from Home and are not part of this bug.
- `PendingPostsPage` approve and reject flows.
- A bloc left in `PostUserProfileLoadedState` (Edit post opened from Home and
  backed out of) while Home still shows its last list: the external delete
  records the id but emits nothing, so Home keeps the post until the next load.
  Same pre-existing stuck-state family as the `_onDeletePost` quirk; fixing it
  needs the bloc to remember its last visible list.
