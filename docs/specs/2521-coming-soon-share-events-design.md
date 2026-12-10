# "Coming soon" Share Options Record Share Events — Design Spec

- **Work item:** [#2521 — Bug Rank #02: "Coming soon" share options record share events that feed post ranking](https://dev.azure.com/VeryfydDevelopment/Veryfyd/_workitems/edit/2521)
- **Related:** [#2504 — Rank #101: Delete the "coming soon" share options](https://dev.azure.com/VeryfydDevelopment/Veryfyd/_workitems/edit/2504) (product decision, left open)
- **Date:** 2026-11-03
- **Repos:** `veryfyd_mobile` (Part A, this ticket), `post-service` (Part B), one-off data cleanup (Part C)
- **Base:** `veryfyd_mobile` `origin/QA-branch` @ 9e90bf8; `post-service` `origin/developer` @ 7c9be95

## Problem

In the share sheet, "Send in Message" and "Share to a Group" are placeholders: tapping
one shows "Feature coming soon". Before showing that notice, each tap POSTs a share
event (`direct_message` / `group_share`) to `/post/posts/{id}/share-events`.

post-service treats every share event that is not `repost_to_feed` as a real share:

- **Ranking.** `PostPopularityScoring.CalculateScore` adds `auxiliaryShareActions * 1.75`
  and `uniqueSharers * 1.25`. A fake tap also sets `LastEngagementAt = now`, which gives
  up to a 1.18× recency boost and marks the post for rescoring within the hour.
  Paths: `TrackShareEventAsync` (rescore on each event), `ScoringBackgroundService.cs:77`,
  `UserPostsService.cs:4954`.
- **Creator analytics.** Share analytics and engagement stats count the rows
  (`UserPostsService.cs:3240`, `:3845`, `:3904`).

Taps are not deduplicated, so one user tapping repeatedly adds 1.75 per tap.

## Verified facts

- **Two mobile surfaces, not one.** The ticket names only `post_card.dart`. The same code
  is in `fullscreen_video_player.dart`:
  - `lib/features/post/widgets/post_card.dart` — `_showShareOptions` (4483), tracking calls
    at 4556 (`direct_message`) and 4588 (`group_share`), helper `_trackShareEvent` (3865).
  - `lib/shared/widgets/fullscreen_video_player.dart` — `_showShareOptionsForPost` (2264),
    tracking calls at 2345 and 2366, helper `_trackShareEventForPost` (2185).
- **Other "Share coming soon" notices don't track.** `fullscreen_image_viewer.dart:1449` and
  `photo_gallery_viewer.dart:1850` only show a notice. They need no change.
- **Every existing `direct_message` / `group_share` row is fake.** The tiles have shown
  "Feature coming soon" since `68bf2a3` (2025-03-25). Tracking was added in `db964a9`
  (2026-03-09). `veryfyd_mobile` is the only client in the workspace that sends share
  events, so these two types have never come from a real share.
- **Old app builds keep sending them.** The app has no force-update or minimum-version
  check. A mobile-only fix stops new installs, but builds already on phones keep inflating
  scores until each user updates.
- **Every read of `PostShareEvents` filters `!DeletedAt.HasValue`**, so soft-deleting a row
  removes it from scoring and analytics.
- **Scores repair themselves.** `ScoringBackgroundService` rescores posts whose
  `LastScoreCalculated` is older than 24 h, in batches of 1000. After Part C, affected
  posts get correct scores without any further work.

## Decisions (Claude's recommendations, accepted by Ryan without review of each)

1. **Keep the two tiles. Remove only the tracking calls.** This fixes the data bug with no
   visible change, so it needs no product sign-off. Whether to remove the tiles stays open
   in #2504 as a product decision. If #2504 later deletes the tiles, this change becomes
   part of that deletion.
2. **Ignore these two share types on the server as well (Part B).** This is the only way to
   stop old app builds. It is the root-cause fix: post-service should not accept share
   events for features that don't exist. The mobile change (Part A) is still worth making
   because it removes a pointless request.
3. **Soft-delete the existing fake rows (Part C).** They are all fake (see above), and
   every reader already skips soft-deleted rows, so this needs no new code. Ranking would
   mostly recover on its own through time decay, but creator share counts would stay
   inflated forever without it.

## Part A — `veryfyd_mobile` (ticket #2521)

**Change.** In both share sheets, delete the `_trackShareEvent(...)` /
`_trackShareEventForPost(...)` call from the "Send in Message" and "Share to a Group"
`onTap`. Leave everything else as it is: the sheet closes, then the "Feature coming soon"
snackbar or overlay notice shows.

Do not touch the helpers `_trackShareEvent` / `_trackShareEventForPost`. Copy Link still
uses them (`copy_link` is a real share and must keep recording).

**Tests.** Write one widget test per surface, red first: run it against the current code
and watch it fail, then make the change. Each test:

- opens the share sheet, taps "Send in Message", then "Share to a Group", and asserts
  **no** request was made to `/share-events`, and that "Feature coming soon" is shown;
- taps "Copy Link" and asserts **one** `POST /post/posts/{id}/share-events` with
  `shareType: copy_link`. This catches a fix that deletes too much.

Use the harnesses that already exist:

- **Post card.** `_trackShareEvent` builds `PostRepository(apiClient: ApiClient.shared())`.
  Intercept it the way `test/features/post/widgets/post_card_remount_test.dart` does: wrap
  the test in `HttpOverrides.runZoned` with a mock `HttpClient`, and call
  `ApiClient.resetShared` in `setUp` and `tearDown`. The share button is reached through
  `_showShareOptions` (`post_card.dart:283`).
- **Video player.** `_FullscreenVideoViewerState._postRepository` is `PostRepository()`, so
  it reads `GetIt.instance<ApiClient>()`. Register a recording `ApiClient` in GetIt and
  fake `VideoPlayerPlatform`, as `test/shared/widgets/feed_media_return_test.dart` does.
  The share sheet opens from the rail button with `Icons.send_rounded`
  (`fullscreen_video_player.dart:3550`).

**Request budget** (per the repo CLAUDE.md). The change adds no requests and removes one
POST per tap on either placeholder. Calls per screen open don't change.

**Delivery.** Branch `bugfix/2521-coming-soon-share-events` off `origin/QA-branch`. PR into
`QA-branch` with #2521 in `workItemRefs`. Run the repo's adversarial test loop,
`flutter analyze` and `flutter test` first.

## Part B — `post-service`

**Change.** In `UserPostsService.TrackShareEventAsync` (3804), after the capability check
and the post lookup, normalize the share type with the existing `NormalizeShareType`. If
it is `direct_message` or `group_share`, return without recording a row, without touching
`LastEngagementAt`, and without rescoring.

Keep the checks before it, so 403 (no `can_like_and_share`) and 404 (post not found)
behave exactly as today. The controller response stays the same, so old clients see no
change. (They ignore errors anyway with `.catchError((_) {})`.)

Add a short comment saying these types are ignored until the features exist, and that the
guard must be removed when "Send in Message" or "Share to a Group" really ships.

**Tests** (xUnit, in-memory `PostDbContext`, set up like `FeedReactionFallbackTests`):

- `direct_message` and `group_share`, including the aliases `NormalizeShareType` maps
  (`message`, `send_in_message`, `group`, `share_to_group`, mixed case or padded), add no
  row and leave `PopularityScore`, `LastEngagementAt` and `LastScoreCalculated` unchanged;
- `copy_link` still adds a row and rescores;
- a caller without `can_like_and_share` still gets the capability failure for an ignored
  type.

**Delivery.** Separate branch and PR in `post-service`, off `origin/developer`, into
`developer`. Run that repo's adversarial test loop and `dotnet test PostService.sln`.
**The post-service owner must agree before this merges** (the ticket asks for that
decision with them). Part A does not depend on Part B. Either can ship first.

## Part C — one-off data cleanup (approval-gated)

Soft-delete the existing fake rows in each environment's post database:

```sql
UPDATE "PostShareEvents"
SET "DeletedAt" = now()
WHERE "ShareType" IN ('direct_message', 'group_share')
  AND "DeletedAt" IS NULL;
```

Before running it, check the following against the latest migration and `AutoTimeStamp`:

- the table and column names;
- whether `UpdatedAt` should also be set;
- the column type. If `DeletedAt` is `timestamp without time zone`, use
  `now() AT TIME ZONE 'utc'` instead of `now()`. Run a `SELECT count(*)` with
the same `WHERE` first and record the number.

Run it **after Part B is deployed** to that environment. Otherwise old builds keep adding
fake rows. Running it is a shared or production database command: per both repos'
CLAUDE.md, state the target and impact, then get Ryan's explicit approval for each
environment. Scores correct themselves within about 24 h through `ScoringBackgroundService`.

This is not a schema change, and there is no migration.

## Goals

- A tap on a "coming soon" option never changes a post's ranking or a creator's share
  stats, from any app build.
- The existing fake share data no longer counts.

## Non-goals

- Removing the tiles or changing the share sheet (#2504).
- Building real "Send in Message" or "Share to a Group".
- Deduplicating repeated real share taps (for example, repeated Copy Link).
- Changing the image viewer or photo gallery "Share coming soon" buttons (they don't track).

## Anti-goals (a failure even if the bug is gone)

- Any visible change to the share sheet.
- Copy Link or Share to Feed no longer recording share events.
- Old app builds getting a new error or a changed response from `/share-events`.
- Hard-deleting rows.

## Left to the builder

- Whether the new tests go in the existing test files or in new ones next to them.
- Exact test names and fixtures.
- Where the Part B guard sits inside `TrackShareEventAsync`, as long as it stays after the
  capability check and post lookup, and before the row is recorded or the score changes.
