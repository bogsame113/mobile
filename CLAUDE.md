# CLAUDE.md — veryfyd_mobile

Main Flutter consumer app for the Veryfyd social platform: auth, feed, comments, connections, reactions, notifications, profiles, media. Notes below reflect the state as of 2026-07-30 — re-verify before relying on specifics.

## Tech stack

Flutter/Dart (SDK `^3.7.0`), `provider` + `flutter_bloc`, media packages (image/video pick/compress/thumbnail/FFmpeg), iOS via Bundler-managed CocoaPods.

## Local setup

- `flutter pub get`, standard `flutter run`/`flutter test`.
- iOS: use `bundle exec pod install` in `ios/` — **not** plain `pod install`; a Bundler-pinned CocoaPods version is required for this project's Podfile to resolve correctly.
- `API_BASE_URL` defaults to `http://10.0.2.2:18080/v1` for Android emulators and auto-switches to `localhost` on non-Android local runs (iOS simulator/desktop).
- Root `README.md` is a template — prefer `pubspec.yaml`, `READMEMAC.md`, and the shared iOS runbook.

## Key modules

`lib/core/` (API/config/constants/network/shared services), `lib/data/` (models/repositories), `lib/features/` (auth/comment/connection/home/notification/post/profile/reaction/search/settings), `lib/shared/` (widgets/media helpers).

## Registration flow (current shape)

Single `/register` route with four internal steps: birthdate gate → email submit → full-screen OTP claim (6-box digit entry, resend/edit email) → personal-details (first name, last name, gender, password, confirm — deliberately no middle-name field). Backed by `auth-service`'s email-OTP endpoints.

## Minor privacy rendering

Private/minor profiles render a **locked profile screen** instead of normal tabs when the backend marks a profile private; search results show a private badge.

| Scenario | Meaning | Backend behavior | Expected mobile view |
| --- | --- | --- | --- |
| `M2M` | Minor viewing minor | Search can return the minor account; direct profile open still checks the viewer relationship. | Show the normal search result row. If not connected, open the locked profile card; if connected, open the normal profile view. |
| `M2ANFL` | Minor viewed by adult, no family link | Search does not surface the minor to the adult viewer; direct profile open resolves to the locked response. | No minor result in the adult search list. If the route is opened anyway, show the locked private profile card. |
| `M2AWFL` | Minor viewed by adult, with family link | Search returns the linked minor to the parent viewer; direct profile open resolves normally. | Show the linked minor in search results and open the standard profile view, not the locked card. |

Check this table before changing profile-view or search-result rendering — it must stay in sync with `user-profile-service`'s backend enforcement, not just the UI layer.

## Connections

- Upstream: the workspace backend social services (auth/profile/post/comment/connection/react/notification).
- Downstream: mobile users (iOS/Android).

## Known gotchas

- Root README is a template — don't trust it for setup instructions.

## Request budget (read before adding a network call)

Spikes on the connection, post and profile services came from three patterns
repeated across the app, not from one heavy call. Before a change is merged,
answer these about every request path it adds or touches:

1. **Is there a call inside a loop?** A per-item request (or a per-item query
   behind a list endpoint) multiplies by the page size. Batch it.
2. **Is there a timer, stream or poll?** Say how often it runs *per user* and
   what stops it (background, logout, remote switch). Reconnects need a growing
   wait with a random spread, never a fixed few seconds.
3. **Does it fetch everything to answer a question about one thing?** Ask the
   server for the one thing (or a batch), or read the shared cache.

Rules that follow:

- Lists that must be complete are read through `fetchAllPages` (hard limits on
  pages and items); do not write a new `while (hasNext)` loop on a screen.
- The user's connections and pending requests are read through
  `ConnectionsCache` / `PendingRequestsCache`, never loaded per widget. Change
  them after a connect, cancel, accept, remove or block (`markConnectedId`,
  `markRemoved`, `invalidate`); they are dropped at the end of the session.
- Background work (streams, prefetch, polls) has a `RuntimeFlags` switch, so it
  can be turned off without a release.
- `ApiClient.get` shares identical in-flight GETs; do not depend on a response
  object being private to one caller.
- In debug builds `RequestBudget` prints a line when one endpoint is called
  more than 40 times in a minute. Treat that line as a bug report.
- A change that adds requests states the expected calls per screen open (or per
  minute for a background job) in its description, and a test counts them.

## Session end (read before holding account data)

Two people can use one phone. When a session ends, nothing of that account may be left for the next one. A session ends on two paths: logout, delete-account and a rejected stored token (`AuthRepository._clearAuthStorage`), and an expired session (`ApiClient._clearSession`). Both run `SessionCleanup.run()`; only the first also clears the other caches (video, playback), so in-memory cleanup placed anywhere else covers one path only.

- A list, cache or bloc that holds one account's data registers a hook with `SessionCleanup` (`PostBloc.endSession`, `ConnectionsCache`, the feed's first-page cache in `PostRepository`).
- A preference key that holds one account's data without a user id is listed in `SessionCleanup.clearStoredKeys`, which both paths await next to the token removal.
- A request can answer after the session ended. A handler must not write what it captured before the `await`. `PostBloc` registers its handlers through `_on`, which drops such emits (`emit.forEach`/`onEach` are not gated); a write that is not an emit needs its own check (`_onCreatePost`).

## Unit testing

Standard Flutter test commands. Widget/model coverage exists for the birthdate gate, single-route registration entry, private-profile flag, search badge, and locked-profile presentation — add to these when touching registration or profile-visibility UI.

---

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it - don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

## Adversarial test loop

Every code change — implementation, fix, refactor — earns its PR by surviving this loop. Small diffs do not get a shorter version of it.

1. Make the change.
2. Spawn an **adversarial agent** in its own context. Brief it to assume the change is wrong and go find out how: unhandled edge cases, business logic that contradicts this file's documented rules, and regressions in every surface the diff touches. It runs the suite (see **Unit testing** above) rather than reasoning about whether it would pass.
3. Fix every finding it returns, then go back to step 2 with a **new** agent — never the one that raised them.
4. The loop clears when an agent returns **zero findings** against code you have not touched since. Only then open the PR (`az repos pr create`, org `VeryfydDevelopment`, project `Veryfyd`, targeting this repo's integration branch).
5. Read the review comments. A requested change means: resolve it, run the loop again from step 2 until it clears, then push.
6. Once the PR is clear — loop clean, reviewers satisfied — merge it without asking.

Step 6 is the one carve-out from the merge-approval rule below; it covers that merge and nothing else.

**Schema and migration changes stop before step 6.** Anything changing on-device persistence shape, or a change that depends on a backend schema change — that backend change stops at its own repo's gate. Hold the ready-to-merge PR and get explicit approval from the user for the merge itself.

If the `adversarial-reviewer` skill is available in your setup, it is the brief to use in step 2.

**Subagent-driven development.** Strictly and always use subagent-driven development when writing code.

**PR gate.**

- Do not create a PR until the adversarial tests are finished.
- Every PR description states whether the adversarial tests are done. If they are not done, the very first line of the description is, in bold capitals: **ADVERSARIAL TEST NOT DONE!**

## Workspace context

This repo is one of many independent sibling repos that make up the Veryfyd platform (identity/auth, profiles, connections, posts, comments, reactions, notifications, messenger, multimedia, admin, mobile/web clients, infra). There is no monorepo build — each repo has its own git history and is versioned independently. For local cross-service work (running the full local stack, or working across two services at once), clone the repos you need as **sibling directories under one common parent folder** — scripts like `local-backend-stack`'s Compose file expect that sibling layout, regardless of what the parent folder is named or where it lives on your machine. Don't assume a specific absolute path; every teammate's checkout lives somewhere different.

## Non-negotiables

- Never commit, push, merge, rebase, tag, or force-push without explicit approval for that exact action — the sole exception is the post-review merge in **Adversarial test loop** above.
- Never run live Azure CLI, `kubectl apply`, Key Vault, or shared/production-database commands without describing the target and impact and getting explicit approval first.
- Preserve this repo's existing style; keep changes small, focused, and reviewable. Avoid unrelated refactors while fixing one thing.
- Never log tokens, passwords, cookies, raw request bodies, or other secrets.

## Logging convention

One shared JSON envelope across every Veryfyd service: `timestamp`, `level`, `service_name`, `environment`, `version`, `host`, `message`, `correlation_id`, `trace_id`, `span_id`, `request`, `context`, `error`, `tags`. Put request-scoped data in `request`, safe event metadata in `context`, machine-readable failure details in `error`, low-cardinality filters in `tags`. Keep timestamps UTC. Local validation path: emit the envelope, inspect it in the local diagnostics tool (`veryfyd-insight`, if present in your checkout), verify correlation-ID propagation end to end.

# CLAUDE.md

Behavioral guidelines to reduce common LLM coding mistakes. Merge with project-specific instructions as needed.

**Tradeoff:** These guidelines bias toward caution over speed. For trivial tasks, use judgment.

## Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.

## Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it - don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

## Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Strong success criteria let you loop independently. Weak criteria ("make it work") require constant clarification.

---

**These guidelines are working if:** fewer unnecessary changes in diffs, fewer rewrites due to overcomplication, and clarifying questions come before implementation rather than after mistakes.
