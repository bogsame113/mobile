# 0002 — The Connected feed fallback is a deliberately degraded, best-effort path

- **Status:** Superseded — 2026-11-06: the Connected feed and its fallback were deleted (#2511, #2527)
- **Date:** 2026-09-17
- **Context ticket:** Azure DevOps #2146 (Connected Feed – only a limited number of posts displayed)
- **Related:** design spec `docs/specs/2146-connected-feed-pagination-design.md`; CONTEXT.md → *Eligible post*, *General feed*.

## Context

The Connected feed has two load paths in `PostBloc._onLoadConnectionPosts`:

1. **Primary** — `GET /v2/post/posts/connections`, which paginates correctly over the backend's
   complete, authoritative set of eligible posts.
2. **Fallback** — engaged only when the primary **times out or returns 5xx**. It fetches pages
   of the General feed, filters them client-side to connection authors, and continues.

Fixing #2146 (premature "No more posts to show") forced a choice about *how faithful* the
fallback has to be. Making the fallback a true equal of the primary would mean paging the
user's **full** connection set (not just page 1 loaded in `ConnectionsBloc`) and guaranteeing
the General feed surfaces every connection post — neither of which the client controls.

## Decision

The fallback is **best-effort and explicitly degraded** ("option (a)"). We fix only the
premature-stop defect: `hasMore` is driven by the **General feed's own `hasNextPage`** (not by
a client-filtered, capped count), and matched posts are no longer discarded by a
`.take(pageSize)` cap. We do **not** page the full connection set, and we do **not** try to
make the fallback's result set equal the primary's.

## Alternatives considered

- **Option (b) — full-fidelity fallback:** page the complete connection-ID set and reconcile
  it against the General feed. Rejected for now: significantly more state and failure modes on
  a path that only runs during a backend outage, for a set the client still can't guarantee is
  complete. Deferred, not forbidden.
- **Fix the primary's aggressive 3s timeout only, leave the fallback broken:** rejected — slow
  outages would still show a broken feed. (We *did* also raise the timeout 3s→10s so the
  fallback fires less often, but that is a mitigation, not the fix.)

## Consequences

- **Fallback pages may be sparse** (fewer than a full page of connection posts) and the feed
  keeps growing as the user scrolls — correct infinite-scroll behavior, but visibly slower to
  fill during an outage.
- **Completeness is scoped to the primary path.** The ticket's "all available posts" holds on
  the primary path; on the fallback it is best-effort — it continues until the *General feed*
  is exhausted, which is not provably the same as "all eligible posts."
- **The `currentPage` counter is overloaded** across the two paths: the primary uses it at
  `pageSize` 10 against `/v2/post/posts/connections`; the fallback reuses the *same* counter at
  `pageSize` 30 against `/post/posts`. When a session flips paths mid-scroll (primary serves
  pages 1–2, then times out and the fallback fetches "page 3" of a differently-sized feed),
  the offset does not line up — producing repeats (masked by `_deduplicatePosts`) and possible
  silent gaps. Accepted on the degraded path; documented at the fallback call site so it is not
  mistaken for an oversight.
- **"Eligible post" means two different things** on the two paths (see CONTEXT.md). Callers must
  not assume the fallback returns the same set as the primary.
