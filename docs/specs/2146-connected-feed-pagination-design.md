# Connected Feed Pagination Fix — Design Spec

- **Work item:** [#2146 — Connected Feed – Only a Limited Number of Posts Are Displayed](https://dev.azure.com/VeryfydDevelopment/Veryfyd/_workitems/edit/2146)
- **Date:** 2026-09-17
- **Repo:** `veryfyd_mobile` (frontend only)
- **Target branch:** off `QA-branch`, PR back into `QA-branch`
- **Scope decision:** Frontend only. Fallback fidelity: **option (a)** — minimal (fix `hasMore`; leave connection-ID set as-is with a documented limitation). See `docs/adr/0002-connected-feed-fallback-best-effort.md` and CONTEXT.md (*Eligible post*, *General feed*).

## Problem

In **Feeds → Connected**, the feed reaches "No more posts to show" after only a few posts, even though the user's connections have more eligible posts. Infinite scroll terminates prematurely.

## Root cause

The Connected tab loads posts through two paths in
`lib/features/post/bloc/post_bloc.dart` (`_onLoadConnectionPosts`):

1. **Primary path** — calls the dedicated `GET /v2/posts/connections` endpoint and sets
   `hasMore = paginatedResponse.hasNextPage`. This is **correct**:
   - Backend `GetConnectionsPostsCoreAsync` (post-service) computes `totalCount` over the full
     filtered set and `hasNextPage = pageNumber < totalPages`.
   - The `hasNextPage` JSON key matches the mobile model
     (`paginated_posts_response.dart` reads `json['hasNextPage']`; controllers serialize camelCase —
     the `PropertyNamingPolicy = null` in post-service `Program.cs` applies to `Http.Json.JsonOptions`
     / Minimal APIs only, not MVC controllers).

2. **Fallback path** (`_loadConnectionPostsFromFeedFallback`) — engaged by
   `_shouldFallbackToFilteredFeed` whenever the primary request **times out or returns 5xx**. It:
   - fetches `_connectionFallbackFeedPageSize` (30) posts from the **general** feed,
   - filters them client-side down to connection authors,
   - `.take(_connectionPageSize)` (10),
   - then sets **`hasMore = fallbackPosts.length >= _connectionPageSize`**.

   Because a 30-item general-feed page contains posts from *everyone*, the connection-only subset is
   almost always **fewer than 10**, so `hasMore` becomes `false` after the **first** page →
   "No more posts to show," despite more connection posts existing on later general-feed pages.

**Trigger:** the primary endpoint has an aggressive **3-second** client timeout
(`_connectionPostsEndpointTimeout`) while the backend performs a heavy per-page fan-out to the
user / reaction / comment services. Slow-but-healthy responses exceed 3s and silently drop users
into the broken fallback.

## Goals / Acceptance criteria (from the ticket)

- The Connected tab retrieves and displays eligible posts from connected users.
- Pagination continues until all available posts have been retrieved.
- "No more posts to show" appears only after the final available page has been reached.

**Completeness is scoped by path (accepted, honest framing).** The "all available posts"
criterion holds on the **primary** path (`/v2/posts/connections`), which paginates the
backend's authoritative set. On the **fallback** path it is **best-effort**: pagination
continues until the *General feed* is exhausted, which is not provably identical to "all
eligible posts" (e.g. if the General feed is ever ranked rather than strictly reverse-
chronological). The fix is still a strict improvement — the feed no longer stops early — but
we do not claim full completeness on the degraded path. See ADR 0002.

## Non-goals

- Backend latency/optimization of `/v2/posts/connections` (the fan-out).
- Removing the fallback path.
- Any `connection-service` or `post-service` change.
- Full-fidelity connection-ID loading in the fallback (option (b)) — explicitly deferred.

## Design

All changes are in `lib/features/post/bloc/post_bloc.dart` plus new tests. No public interfaces
change; the bloc's events/states are untouched.

### Change 1 — Fix fallback `hasMore` (the defect)

`_loadConnectionPostsFromFeedFallback` currently returns only the filtered `List<Post>`, discarding
the general feed's own pagination signal. Change it to also surface whether the underlying general
feed has more pages, and drive `hasMore` from that instead of from the filtered/capped count.

- Return both the filtered posts and the general feed's `hasNextPage` (e.g. a small private record /
  tuple, or return the `PaginatedPostsResponse` and let the caller filter). Keep the change local
  and minimal.
- In `_onLoadConnectionPosts`'s fallback branch, set:
  `hasMore = generalFeed.hasNextPage;`
  (not `fallbackPosts.length >= _connectionPageSize`).
- **Remove the `.take(_connectionPageSize)` cap** in `_loadConnectionPostsFromFeedFallback`.
  With `currentPage` advancing per general-feed page, any matches beyond the 10th on a page would
  be permanently lost when the page turns. Keep every matching post the page yields.
- `currentPage++` continues to advance so the next scroll fetches the next general-feed page. When
  the general feed is exhausted (`hasNextPage == false`), pagination correctly stops.

Consequence (accepted): fallback pages may be **sparse** (fewer than 10 connection posts per page).
This is correct infinite-scroll behavior — the list keeps growing as the user scrolls and only stops
when the general feed genuinely ends. This path is the degraded path, used only when the endpoint is
failing.

### Change 2 — Raise the primary-endpoint timeout

Increase `_connectionPostsEndpointTimeout` from `Duration(seconds: 3)` to `Duration(seconds: 10)`
so healthy-but-slow responses stay on the correct primary path and the fallback fires only on
genuinely stuck or 5xx requests. No other timeout semantics change; the `onTimeout` still throws the
same `NetworkException` that `_shouldFallbackToFilteredFeed` recognizes.

### Change 3 — Document the fallback's deliberate limitations (option (a))

Two distinct limitations must be recorded, each **co-located with the code it constrains** so a
future reader trips on the note exactly where the surprise lives (a caveat far from its subject
rots):

1. **Connection-ID set is page-1 only.** The fallback's connection-ID set comes from whatever
   `ConnectionsBloc` has loaded (`_loadConnectionUserIds` / `_connectionUserIdsFromState`),
   which may be only page 1 of the user's connections. Under option (a) we do **not** page the
   full connection set. Add the comment at `_loadConnectionUserIds`.

2. **Overloaded `currentPage` counter.** The same `currentPage` is used by the primary path at
   `pageSize` 10 against `/v2/posts/connections` and by the fallback at `pageSize` 30 against
   the General feed. When a session flips paths mid-scroll, "page N" refers to two different
   offsets, producing repeats (masked by `_deduplicatePosts`) and possible silent gaps.
   Accepted on the degraded path. Add the comment at the **fallback call site** in
   `_onLoadConnectionPosts` (where `currentPage` is passed into the fallback), *not* bundled
   into the connection-ID comment.

The **best-effort completeness** caveat (above, in Goals / Acceptance criteria) lives in this
spec and the PR description — it is a framing of the acceptance bar, not a code constraint.

All three are recorded once, together, in ADR 0002.

## Data flow (after fix)

```
scroll → LoadConnectionPostsEvent
  → primary: GET /v2/posts/connections (timeout 10s)
      success → hasMore = response.hasNextPage        [correct, unchanged]
      timeout/5xx (rare) → fallback:
          GET general feed page N (30) → filter to connection authors
              → keep ALL matches on the page (no take-10 cap)   [FIXED: was .take(10)]
          hasMore = generalFeed.hasNextPage                       [FIXED: was count>=10]
  → hasMore drives whether the next scroll issues another page request
```

## Error handling

- Unchanged for non-fallback-eligible errors: `NetworkException` with a `DioException` cause →
  `PostNetworkErrorState` (with cached posts); other errors → `PostErrorState`.
- If the fallback itself throws, the original endpoint error is surfaced (existing behavior).
- The `_isFetching` guard and `!hasMore && !event.reset` early-return are preserved.

## Testing

New `test/features/post/bloc/post_bloc_test.dart` using `bloc_test` + `mocktail`
(mocking `PostRepository` and `ConnectionsBloc`). This bloc currently has no test coverage.

Regression + behavior cases:

1. **Primary, more pages:** endpoint returns `hasNextPage: true` → after emit, `hasMore == true`;
   a second `LoadConnectionPostsEvent` issues page 2 (does not early-return).
2. **Primary, last page:** endpoint returns `hasNextPage: false` → `hasMore == false`; a subsequent
   non-reset event early-returns (no further fetch).
3. **Fallback continues (the #2146 regression test):** primary throws timeout; general feed returns
   `hasNextPage: true` with only a few connection-authored posts among 30 → `hasMore == true`
   (must NOT stop just because the filtered subset < 10); next event fetches the next general page.
4. **Fallback ends:** primary throws timeout; general feed returns `hasNextPage: false` →
   `hasMore == false`.
5. **Reset:** `event.reset` resets `currentPage`, `hasMore`, `_isFetching` and re-fetches page 1.
6. **In-flight guard:** overlapping non-reset events do not double-fetch (`_isFetching`).
   Test **deterministically**, not with timing: `flutter_bloc ^9` processes events of the same
   type **concurrently** (no transformer is set on `on<LoadConnectionPostsEvent>`), so gate the
   `getConnectionPostsPaginated` mock on a `Completer` — event 1 parks inside the handler with
   `_isFetching == true`, fire event 2 (non-reset) which must hit the guard and return, then
   complete the `Completer` and assert the repository was called **once**. (This replaces the
   plan's earlier "omit as flaky" note; the flakiness came from a timing-based approach, not
   from the guard being untestable.)

Run: `flutter test test/features/post/bloc/post_bloc_test.dart` (and the full suite before PR).

## Process

- Implement test-first (TDD) — the fallback regression test (case 3) should fail against current
  code and pass after Change 1.
- Run the repo's **adversarial-test loop** (CLAUDE.md) before opening the PR.
- Open PR into `QA-branch`. Pushing and PR creation are outward writes — confirm with the user first.

## Risks

- Raising the timeout to 10s means a genuinely stuck request takes longer to fall back. Acceptable:
  the fallback is degraded and the primary path is higher quality; 10s is still bounded.
- Sparse fallback pages could feel slow to fill during an outage, but the feed remains correct and
  complete as the user scrolls.
- **Silent scroll-to-load-more wait.** On non-reset load-more the bloc emits no loading state
  (`shouldEmitLoading` is false when already `PostLoadedState`), so a slow page now hangs up to
  10s with no UI feedback before succeeding or falling back. This is a **pre-existing** property
  (load-more was already silent at 3s) — raising the ceiling widens the window, it does not
  introduce the behavior. Out of scope for this fix; a "loading more" indicator would touch the
  UI layer. Noted so it is a conscious deferral, not an oversight.
