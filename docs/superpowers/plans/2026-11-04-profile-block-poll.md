# Profile block poll removal Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove the 5-minute block-check poll from `UserProfileView` (#2523), keeping the open-time block redirect.

**Architecture:** Pure deletion in one file. The open-time check in `_checkConnectionStatus` (full `ConnectionsCache`) stays the only block detection on the page. Tests reuse the existing profile-page widget harness.

**Tech Stack:** Flutter/Dart, flutter_test, mocktail.

**Spec:** `docs/superpowers/specs/2026-11-04-profile-block-poll-design.md`

## Global Constraints

- Mobile only. No backend change, no new request, no new `RuntimeFlags` key.
- Branch `bugfix/2523-profile-block-poll` from `origin/QA-branch` (07858c8); PR into `QA-branch` with #2523 in workItemRefs.
- Commit trailer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Remove only what this change orphans (CLAUDE.md "Surgical Changes").

## Review Focus

- A profile left open past 5 minutes sends no `get-all-connections` → Task 1 Step 1.
- Opening a profile whose owner (a connection) has blocked the viewer still leaves the profile → Task 1 Step 5.
- Several profiles stacked on the navigator send nothing over time either → covered by Task 1 Step 1 (no timer exists at all); no separate test.
- Own profile: never started a poll, nothing changes → existing tests.
- Teardown: `testFollow` already unmounts and runs out timers; a leftover periodic timer would fail the binding's pending-timer check, so a regression shows up as a failure, not a hang.

---

### Task 1: Remove the poll (test-first)

**Files:**
- Modify: `lib/features/profile/pages/user_profile_view.dart` (:107, :116, :635, :746, :832, :976-1023, :1270-1275)
- Test: `test/features/profile/pages/user_profile_view_follow_test.dart` (add a `group('block check (#2523)', ...)` inside `main()`, using `testFollow`, `openProfile`, `apiClient`)

**Interfaces:**
- Consumes: `FakeApiClient.getCalls(String suffix)`, `FakeApiClient.connectedIds`, `openProfile(tester)`, `testFollow(...)`, `_settle(tester)` — all existing in the test file.
- Produces: `FakeApiClient.blockedByIds` (`Set<String>`): ids whose connection row carries `blockedBy` (the connected user's `_userDto`), so `Connection.hasBlockedCurrentUser` is true.

- [ ] **Step 1: Write the failing test**

```dart
testFollow('an open profile does not poll the connections list', (tester) async {
  await openProfile(tester);
  final before = apiClient.getCalls('/get-all-connections');

  await tester.pump(const Duration(minutes: 5, seconds: 1));
  await _settle(tester);
  await tester.pump(const Duration(minutes: 5));
  await _settle(tester);

  expect(apiClient.getCalls('/get-all-connections'), before);
});
```

- [ ] **Step 2: Run it, expect FAIL** (the poll adds 2 calls)

Run: `flutter test test/features/profile/pages/user_profile_view_follow_test.dart --plain-name "does not poll"`
Expected: FAIL, `Expected: <n>  Actual: <n+2>`.

- [ ] **Step 3: Delete the poll and what only it used** in `user_profile_view.dart`

Delete: `_startPeriodicBlockingCheck`, `_checkConnectionStatusSilently`, field `_blockingCheckTimer`, `_blockingCheckTimer?.cancel()` in `dispose`, the `_startPeriodicBlockingCheck();` call after `unawaited(_checkConnectionStatus())`, field `_isBlockedByUser`, `_isBlockedByUser = false;` in `_checkConnectionStatus`'s `setState`, and the `if (_isBlockedByUser) { ... }` build branch with its now-orphaned comment ("If user is blocked by profile owner, show access denied"). Then remove imports that `flutter analyze` reports unused (likely `ConnectionsResponse`'s import; `GetIt`/`ApiClient` only if no other use). Keep `dart:async`.

- [ ] **Step 4: Run Step 2's command, expect PASS**

- [ ] **Step 5: Add the guard test** (open-time redirect still works)

Add `final blockedByIds = <String>{};` to `FakeApiClient`, and in the `get-all-connections` row add `if (blockedByIds.contains(id)) 'blockedBy': _userDto(id),`.

```dart
testFollow('a connection who blocked the viewer cannot be opened', (tester) async {
  apiClient
    ..connectedIds.add(_targetId)
    ..blockedByIds.add(_targetId);

  await openProfile(tester);

  expect(find.byType(UserProfileViewPage), findsNothing);
});
```

`_safeNavigateToHome` pushes `HomePage` with `pushAndRemoveUntil`. If `HomePage` cannot build under this harness, pass a `NavigatorObserver` to the `MaterialApp` in `pumpApp` (optional parameter) and assert the profile route was removed instead; do not add providers just to build `HomePage`.

- [ ] **Step 6: Run the group, expect both PASS**

Run: `flutter test test/features/profile/pages/user_profile_view_follow_test.dart --plain-name "block check"`
Expected: 2 passed. (Step 5's test also passes on `origin/QA-branch`: it guards, it is not red-first.)

- [ ] **Step 7: Analyze and full suite**

Run: `flutter analyze` → no new issues vs `origin/QA-branch`. Run: `flutter test` → only the pre-existing failures noted in local memory (dartcv4 hook etc.), none in `test/features/profile/`.

- [ ] **Step 8: Commit**

```bash
git add lib/features/profile/pages/user_profile_view.dart test/features/profile/pages/user_profile_view_follow_test.dart
git commit -m "#2523 Profile page no longer polls connections every 5 minutes for a block"
```

### Task 2: Adversarial loop and PR

- [ ] **Step 1:** Run the adversarial test loop from `CLAUDE.md` (fresh agent per round, each runs the suite) until a round returns zero findings on untouched code.
- [ ] **Step 2:** Push the branch and open the PR into `QA-branch` with #2523 in workItemRefs. Description states the request table from the spec (every 5 min per open non-own profile: 1 → 0) and the flagged non-goal (blocks from non-connections → user-profile-service follow-up).
