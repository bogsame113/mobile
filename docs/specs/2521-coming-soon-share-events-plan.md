# "Coming soon" Share Options Record Share Events — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stop "Send in Message" and "Share to a Group" taps from counting as shares in post ranking and creator stats, from any app build (work item #2521).

**Architecture:** Part A deletes the two share-event calls from each of the two mobile share sheets. Part B makes post-service ignore `direct_message` / `group_share` events, which also covers app builds already on phones. Part C soft-deletes the fake rows already stored. The parts are independent, except that Part C runs only after Part B is deployed.

**Tech Stack:** Flutter/Dart (`flutter_test`, `mocktail`, `bloc_test`, `get_it`, `video_player_platform_interface`); ASP.NET Core / EF Core (xUnit, Moq, in-memory `PostDbContext`).

**Spec:** `docs/specs/2521-coming-soon-share-events-design.md`

## Global Constraints

- The two tiles, their icons and labels, and the "Feature coming soon" notices stay exactly as they are. No visible change to either share sheet.
- Keep `_trackShareEvent` (post_card.dart:3865) and `_trackShareEventForPost` (fullscreen_video_player.dart:2185). Copy Link still uses them.
- The `/share-events` response must not change for any share type, including the ignored ones.
- Rows are soft-deleted (`DeletedAt`), never hard-deleted.
- Commits, pushes and PRs: ask Ryan first for each one (both repos' CLAUDE.md). Shared or production DB commands: state the target and impact and get explicit approval for each environment.
- Each repo's adversarial test loop (its CLAUDE.md) must clear before that repo's PR is opened.

## Review Focus

1. **Share-type aliases and casing** (`message`, `send_in_message`, `group`, `share_to_group`, ` Direct_Message `, `GROUP_SHARE`). The server must ignore all of them, like the canonical types. → Task 4 theory data.
2. **An ignored event changing `LastEngagementAt` or `LastScoreCalculated`.** Either one would still give the 1.18× recency boost or trigger rescoring. → Task 4 asserts both are unchanged.
3. **A 403 or 404 changing for an ignored type.** A user without `can_like_and_share`, or a missing post, must get today's exception. → Task 4.
4. **Copy Link losing its event on either surface.** It must still send exactly the `copy_link` event. → Tasks 1 and 2.
5. **A placeholder tap no longer closing the sheet or showing the notice.** → Tasks 1 and 2 assert "Feature coming soon" is shown.

---

## File Structure

**veryfyd_mobile** (branch `bugfix/2521-coming-soon-share-events` off `origin/QA-branch`)
- Modify: `lib/features/post/widgets/post_card.dart:4556-4559, 4588-4591` (delete two calls)
- Modify: `lib/shared/widgets/fullscreen_video_player.dart:2345-2349, 2366-2370` (delete two calls)
- Create: `test/features/post/widgets/post_card_share_sheet_test.dart`
- Create: `test/shared/widgets/fullscreen_video_share_sheet_test.dart`
- Already committed on the branch: this plan and the spec, both under `docs/specs/`

**post-service** (separate branch off `origin/developer`)
- Modify: `PostService/Services/UserPostsService.cs` (`TrackShareEventAsync`, 3804)
- Create: `PostService.Tests/TrackShareEventTests.cs`

---

## Part A — veryfyd_mobile

### Task 1: Post card share sheet

**Files:**
- Modify: `lib/features/post/widgets/post_card.dart`
- Test: `test/features/post/widgets/post_card_share_sheet_test.dart`

**Interfaces:**
- Consumes: none.
- Produces: none. Task 2 writes its own rig.

- [ ] **Step 1: Branch.** Done: `bugfix/2521-coming-soon-share-events` exists off `origin/QA-branch` with the spec and plan committed. Check it out.

- [ ] **Step 2: Write the rig.** Copy `_pump`, `_RecordingApiClient`, `_settle` and `_withHttp` from `test/features/post/widgets/post_card_remount_test.dart`, with three changes:
  - Add `BlocProvider<AuthBloc>.value`. Use a `MockBloc<AuthEvent, AuthState>` whose state is `const AuthAuthenticatedState(capabilities: AuthCapabilities(canLikeAndShare: true))`, as `test/features/comment/widgets/comment_report_flow_test.dart:38-80` does.
  - Pump `PostCard(post: post, isVerified: true)` for a viewer with `canLikeAndShare`. Tap the share button `Icons.send_rounded` in the immersive actions row (post_card.dart:~1781, `onTap: _handleShareTap`). The classic action bar's `Icons.send_outlined` (post_card.dart:3637) is dead code: `_useImmersiveDesignForAllPosts` is `const true` (post_card.dart:541), so it never renders.
  - Make `_withHttp` record every `openUrl(method, uri)` as `'$method ${uri.path}'` into a `List<String>` the test can read. Return a capturing fake `HttpClientRequest` (a `Fake` with mock headers and no-op setters) instead of failing in `openUrl`: its `addStream` buffers the body and its `close()` decodes the JSON body into an optional `bodies` list (each map gets the request `path`), then fails with `Future.error(const SocketException('offline'))`. `_RecordingApiClient` also records its POST paths into `postedPaths` (`_pump` returns it). `_trackShareEvent` goes through `ApiClient.shared()`, so call `ApiClient.resetShared` in `setUp` and `tearDown`.
  - If `Clipboard.setData` throws `MissingPluginException`, stub `SystemChannels.platform` with `tester.binding.defaultBinaryMessenger.setMockMethodCallHandler`.

- [ ] **Step 3: Write the failing tests.** Define `List<String> shareEventCalls(List<String> requests) => requests.where((r) => r.startsWith('POST ') && r.contains('/share-events')).toList();`

```dart
testWidgets('"Send in Message" shows coming soon and records no share event', (tester) async {
  // open sheet: tap Icons.send_rounded, pump; tap find.text('Send in Message'); pump
  expect(find.text('Feature coming soon'), findsOneWidget);
  expect(shareEventCalls(requests), isEmpty);
  expect(shareEventPaths(api.postedPaths), isEmpty); // GetIt client too
});
testWidgets('"Share to a Group" shows coming soon and records no share event', ...);
  // same, tapping 'Share to a Group'
testWidgets('"Copy Link" still records a share event', (tester) async {
  // open sheet; tap find.text('Copy Link'); pump
  expect(shareEventCalls(requests), hasLength(1));
  // exactly one body, with shareType 'copy_link'
});
```

The two placeholder tests also assert (with `shareEventPaths(paths) => paths.where((p) => p.contains('/share-events')).toList()`) that `postedPaths` of the GetIt `ApiClient` holds no `/share-events` entry, so a placeholder event sent through that client instead of `ApiClient.shared()` is caught too. Copy Link expects exactly one request: `RetryInterceptor` does not retry a POST unless `allowRetryOnWrite` is set, and `trackShareEvent` does not set it.

- [ ] **Step 4: Run and confirm the result.**
  Run: `flutter test test/features/post/widgets/post_card_share_sheet_test.dart`
  Expected: the two placeholder tests FAIL (one POST to `/share-events` each). Copy Link PASSES.

- [ ] **Step 5: Delete the two calls.** Remove the `_trackShareEvent(shareType: 'direct_message', source: 'post_card');` and `_trackShareEvent(shareType: 'group_share', source: 'post_card');` statements from the two `onTap`s in `_showShareOptions`. `Navigator.of(sheetContext).pop()` and the snackbar stay.

- [ ] **Step 6: Run and confirm all three pass.** Same command. Expected: 3 PASS.

- [ ] **Step 7: Commit (ask first).**
  `git add lib/features/post/widgets/post_card.dart test/features/post/widgets/post_card_share_sheet_test.dart`
  `git commit -m "fix(share): post card coming-soon options no longer record share events (#2521)"`

### Task 2: Fullscreen video player share sheet

**Files:**
- Modify: `lib/shared/widgets/fullscreen_video_player.dart`
- Test: `test/shared/widgets/fullscreen_video_share_sheet_test.dart`

**Interfaces:**
- Consumes: none.
- Produces: none.

- [ ] **Step 1: Write the rig.**
  - Copy `_VideoPlatform` from `test/shared/widgets/feed_media_return_test.dart`, and its `setUp` / `tearDown` that swap `VideoPlayerPlatform.instance` and reset GetIt.
  - Register a recording `ApiClient` in GetIt (`_FullscreenVideoViewerState._postRepository` is `PostRepository()`, so it resolves `GetIt.instance<ApiClient>()`). Override `post(String path, {dynamic data, ...})` to append to `final List<({String path, dynamic data})> posts` and return a 200 `Response`. Answer every `get` with a 200 empty body.
  - Register whatever else the mount reads from GetIt. Start with `ImageRepository`, as the post card rig does.
  - Pump `FullScreenVideoPlayer(videoUrl: 'https://cdn.test/v.mp4', videoFeedItems: const [VideoFeedItem(fileId: 'f1', postId: 'p1')], hydrateWithGlobalFeed: false)` inside `MaterialApp`, with the same `AuthBloc` (`canLikeAndShare: true`) and any providers the mount asks for (`ThemeService`, `UserProvider`).

- [ ] **Step 2: Write the failing tests.** Define `List<String?> shareTypes() => api.posts.where((p) => p.path.contains('/share-events')).map((p) => (p.data as Map)['shareType'] as String?).toList();`

```dart
testWidgets('"Send in Message" shows coming soon and records no share event', (tester) async {
  // tap find.byIcon(Icons.send_rounded) (rail button, fullscreen_video_player.dart:3548); pump;
  // tap find.text('Send in Message'); pump
  expect(find.text('Feature coming soon'), findsOneWidget);
  expect(shareTypes(), isEmpty);
});
testWidgets('"Share to a Group" shows coming soon and records no share event', ...);
testWidgets('"Copy Link" records exactly the copy_link share event', (tester) async {
  // open sheet; tap find.text('Copy Link'); pump
  expect(shareTypes(), ['copy_link']);
});
```

If more than one `Icons.send_rounded` is found, use `.first`. Stub the clipboard channel as in Task 1 if needed. `_showOverlayNotice` hides itself on a timer, so pump past it before the test ends.

- [ ] **Step 3: Run and confirm the result.**
  Run: `flutter test test/shared/widgets/fullscreen_video_share_sheet_test.dart`
  Expected: the placeholder tests FAIL with `['direct_message']` and `['group_share']`. Copy Link PASSES.

- [ ] **Step 4: Delete the two calls.** Remove the `_trackShareEventForPost(postId, shareType: 'direct_message', source: 'fullscreen_video');` and `_trackShareEventForPost(postId, shareType: 'group_share', source: 'fullscreen_video');` statements in `_showShareOptionsForPost`. The `pop()` and `_showOverlayNotice('Feature coming soon')` stay.

- [ ] **Step 5: Run and confirm all three pass.** Same command. Expected: 3 PASS.

- [ ] **Step 6: Commit (ask first).**
  `git add lib/shared/widgets/fullscreen_video_player.dart test/shared/widgets/fullscreen_video_share_sheet_test.dart`
  `git commit -m "fix(share): fullscreen video coming-soon options no longer record share events (#2521)"`

### Task 3: Ship Part A

- [ ] **Step 1:** `grep -rn "direct_message\|group_share" lib`. Expected: no output.
- [ ] **Step 2:** `flutter analyze`. Expected: `No issues found!`
- [ ] **Step 3:** `flutter test`. Expected: all pass, with no new failures compared with `origin/QA-branch`.
- [ ] **Step 4:** Run the adversarial test loop from `CLAUDE.md` until a fresh agent returns zero findings.
- [ ] **Step 5 (ask first):** Push, then open a PR into `QA-branch` with `--work-items 2521`. In the description, say the change adds no requests and removes one POST per placeholder tap (Request budget rule), and link #2504 as the open product decision.

## Part B — post-service

### Task 4: Ignore share events for unbuilt features

**Files:**
- Modify: `PostService/Services/UserPostsService.cs` (`TrackShareEventAsync`, 3804-3830)
- Test: `PostService.Tests/TrackShareEventTests.cs`

**Interfaces:**
- Consumes: the existing `NormalizeShareType(string?)` (UserPostsService.cs:924) and `CapabilityAuthorization.RequireCapability`.
- Produces: none.

- [ ] **Step 1: Branch (ask first).** In `post-service`, run `git fetch origin && git checkout -b bugfix/2521-ignore-coming-soon-share-events origin/developer`.

- [ ] **Step 2: Write the failing tests.**
  - Build `UserPostsService` over an in-memory `PostDbContext`, with the constructor and mocks from `UserPostsServiceV2Tests.cs:20-31`.
  - Seed one public post authored by the caller. Set fixed past values for `PopularityScore`, `LastEngagementAt` and `LastScoreCalculated`.
  - Give the caller `Capabilities = { ["can_like_and_share"] = true }`.

```csharp
[Theory]
[InlineData("direct_message")] [InlineData("group_share")]
[InlineData("message")] [InlineData("send_in_message")]
[InlineData("group")] [InlineData("share_to_group")]
[InlineData(" Direct_Message ")] [InlineData("GROUP_SHARE")]
public async Task TrackShareEvent_IgnoresShareTypesOfUnbuiltFeatures(string shareType)
// Assert.Empty(db.PostShareEvents);
// Assert.Equal(seeded PopularityScore / LastEngagementAt / LastScoreCalculated, reloaded post's values)

[Theory] [InlineData("copy_link")] [InlineData("external_share")]
public async Task TrackShareEvent_StillRecordsRealShareTypes(string shareType)
// Assert.Single(db.PostShareEvents, e => e.ShareType == shareType);
// Assert.NotEqual(seeded LastEngagementAt, reloaded LastEngagementAt)

[Fact] public async Task TrackShareEvent_WithoutShareCapability_StillForbidsIgnoredTypes()
// Capabilities = { ["can_like_and_share"] = false }, shareType "direct_message"
// var ex = await Assert.ThrowsAsync<ForbiddenException>(...);
// Assert.Equal("You do not have permission to share posts.", ex.Message);

[Fact] public async Task TrackShareEvent_MissingPost_StillNotFoundForIgnoredTypes()
// Guid.NewGuid() post id, shareType "group_share"
// await Assert.ThrowsAsync<KeyNotFoundException>(...);
```

- [ ] **Step 3: Run and confirm the result.**
  Run: `dotnet test PostService.sln --no-restore --filter TrackShareEventTests`
  Expected: the 8 ignore cases FAIL (one row recorded each). The rest PASS.

- [ ] **Step 4: Add the guard.**
  - Add `private static readonly HashSet<string> UnbuiltFeatureShareTypes = new() { "direct_message", "group_share" };` next to `NormalizeShareType`.
  - In `TrackShareEventAsync`, after the `post == null` check and before `RecordShareEventAsync`, return when `UnbuiltFeatureShareTypes.Contains(NormalizeShareType(trackShareEventDto.ShareType))`.
  - Add a comment: app builds still send these from "coming soon" tiles; remove the entry when "Send in Message" or "Share to a Group" ships (#2521).

- [ ] **Step 5: Run and confirm all pass.** Same filter: 12 PASS. Then run `dotnet test PostService.sln --no-restore`: all pass.

- [ ] **Step 6: Commit (ask first).**
  `git add PostService/Services/UserPostsService.cs PostService.Tests/TrackShareEventTests.cs`
  `git commit -m "fix(share): ignore share events from coming-soon share options (#2521)"`

### Task 5: Ship Part B

- [ ] **Step 1:** Run the adversarial test loop from post-service's `CLAUDE.md` until a fresh agent returns zero findings.
- [ ] **Step 2 (ask first):** Push, then open a PR into `developer` with `--work-items 2521`. In the description, explain that this stops already-installed app builds, which the mobile fix can't reach.
- [ ] **Step 3:** Get the post-service owner's agreement on the PR before it merges. Don't merge until they agree. This overrides the CLAUDE.md step-6 auto-merge.

## Part C — data cleanup

### Task 6: Soft-delete existing fake rows (per environment, approval-gated)

Run this only after Task 5's change is deployed to the target environment.

- [ ] **Step 1:** Check against the latest migration and `AutoTimeStamp`:
  - the table is `"PostShareEvents"`;
  - the column names `"ShareType"` and `"DeletedAt"`;
  - whether `"UpdatedAt"` exists and should be set too;
  - the `"DeletedAt"` column type, which decides `now()` or `now() AT TIME ZONE 'utc'` (see the spec).
- [ ] **Step 2 (approval):** Tell Ryan the environment, the database, and the result of the count below. Wait for a yes for that environment.

```sql
SELECT count(*) FROM "PostShareEvents"
WHERE "ShareType" IN ('direct_message', 'group_share') AND "DeletedAt" IS NULL;
```

- [ ] **Step 3:** Run the `UPDATE` from the spec (Part C), adding `"UpdatedAt"` if Step 1 found it. Expected: the number of rows updated equals the count from Step 2.
- [ ] **Step 4:** Re-run the count. Expected: `0`. Record both numbers on #2521. Scores correct themselves within about 24 h (`ScoringBackgroundService`).
