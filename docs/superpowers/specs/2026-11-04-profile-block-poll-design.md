# Profile block check: remove the 5-minute poll — design

Work item: #2523 (Bug Rank #04). Parent: #2562. Origin: the block flow in #2170.
Checked against `origin/QA-branch` at `07858c8`.

## Why

`UserProfileView` starts a `Timer.periodic(5 min)` on every open profile that is not the viewer's own (`lib/features/profile/pages/user_profile_view.dart`: field :116, cancel in `dispose` :635, start :746, `_startPeriodicBlockingCheck` :976-990, `_checkConnectionStatusSilently` :992-1023). Each tick fetches page 1 of the viewer's connections with `pageSize: 10` and looks for the viewed person, matched by email, with `hasBlockedCurrentUser`.

- It breaks request-budget rule 2 (a poll with no stop condition per user: every profile on the navigator stack keeps its own timer, and nothing stops it in the background) and rule 3 (fetching a list to answer a question about one person).
- It has no `RuntimeFlags` switch, which `CLAUDE.md` requires for background polls.
- It misses any block from someone outside the viewer's first 10 connections.

Cost: one request per open profile every 5 minutes, and it still misses most blocks.

## What the server offers (checked)

- `blockedBy` is filled in only on connection rows (`connection-service` `ConnectionRequestService`), so a list-based check can only ever see blocks from the viewer's connections.
- `search-user-by-id` (`user-profile-service` `ProfileService.SearchUserByIdAsync`) refuses only when the **viewer** blocked the target, not the other way round.
- `GET /block-users/is-blocked/{targetUserId}` answers either direction in one query. The mobile app does not call it.
- There is no block event: ADR 0002 (connection-service) keeps a block silent towards the blocked person, so there is nothing to react to without a backend change.

## Goals

- No timer, poll or background request on the profile page for block detection: **0 requests** where today there is 1 per open profile every 5 minutes.
- Block detection on open is unchanged: `_checkConnectionStatus` (:795) reads the full `ConnectionsCache` (every page, already loaded for the Connect button) and sends the viewer home with "You cannot access this profile" when a connection has blocked them.

## Non-goals

- **No mid-view detection** *(my call, user delegated "best practice")*. If someone blocks the viewer while the viewer is on their profile, it is caught the next time the profile opens. This matches common practice and ADR 0002's "the blocked person is not told live". It is why the poll is removed rather than repaired behind a `RuntimeFlags` switch: the request-budget rules prefer no poll to a switched poll.
- **No detection of blocks from non-connections.** True today on open and in the poll alike. The right fix is server-side: `search-user-by-id` refusing in both directions, as `is-blocked` already does. A client-side `is-blocked` call would add a request to every profile open. Separate user-profile-service ticket.
- No backend change. No change to the block flow itself (`showBlockUserFlow`), or to `_safeNavigateToHome`.

## Anti-goals

- Losing the open-time redirect when a connection has blocked the viewer.
- Leaving dead state behind: once the poll goes, `_isBlockedByUser` is never set to `true`.

## Design (decided)

All in `lib/features/profile/pages/user_profile_view.dart`:

1. Delete `_startPeriodicBlockingCheck`, `_checkConnectionStatusSilently`, the `_blockingCheckTimer` field, its cancel in `dispose`, and the call at :746.
2. Delete `_isBlockedByUser` (field :107, the reset in `_checkConnectionStatus` :832) and the build branch that only it reaches (:1270, the "Access denied" spinner).
3. Remove any import that becomes unused (e.g. `ConnectionsResponse`, `ApiClient`/`GetIt` if nothing else uses them; `dart:async` stays for the other timers). `flutter analyze` decides.

## Verification

- **Failing test first** (in `test/features/profile/pages/`, reusing the `user_profile_view_follow_test.dart` harness: `FakeApiClient.getCalls`): open another user's profile, let it settle, note the `get-all-connections` count, advance the clock past 5 minutes, and expect no new `get-all-connections` calls. Red on QA-branch, green after the change.
- **Guard test**: with a connection whose row has `blockedBy` set to the viewed user, opening their profile still leaves the profile page (sent home). Passes before and after.
- `flutter analyze`, the full test suite, then the adversarial test loop from the repo `CLAUDE.md`. PR into QA-branch with #2523 in workItemRefs.

## Expected requests (for the PR)

| Moment | Today | After |
| --- | --- | --- |
| Profile open | full connections list via `ConnectionsCache` (shared, usually cached) | unchanged |
| Every 5 min per open non-own profile | 1 `get-all-connections` (page 1, size 10) | 0 |
