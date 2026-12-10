# 0001 — Invite Links are HTTPS Universal Links / App Links on veryfyd.com

- **Status:** Accepted
- **Date:** 2026-09-09
- **Context ticket:** Azure DevOps #2096 / #2097 (Feature 4: Member Invite System, #2095)
- **Related:** connection-service ADR 0001 (redemption auto-joins), which owns the token; this ADR owns how the token is transported to the app.

## Context

connection-service mints an opaque **Token** and exposes preview/redeem at
`/invite-links/{token}`. It deliberately does **not** define a shareable URL, host, or
deep-link scheme — the client owns that. The mobile app must turn a Token into something a
recipient can tap or scan and land inside the app on the "Join {Community}" screen.

The feature exists to reach **unknown recipients** (pasted links, QR codes, and — in Kier's
#2098 — a V Chat card). All three surfaces must encode the *same* link format, and that
format is baked into links and QR images that live "in the wild" once shared, so it is
expensive to change later.

Today the app has **no** inbound-link capability: no `associated-domains` entitlement (iOS),
no App Links intent-filter (Android), and no deep-link package. App id is `com.veryfyd.veryfyd`.

## Decision

The canonical Invite Link URL is **`https://veryfyd.com/invite/{token}`**, delivered as an
**iOS Universal Link** and **Android App Link** (verified via
`apple-app-site-association` and `.well-known/assetlinks.json` hosted on veryfyd.com).
Tapping the link, or the OS camera resolving the QR of that URL, opens the app directly on
the Preview screen. Kier's V Chat card encodes this same URL.

## Alternatives considered

- **Custom URL scheme (`veryfyd://invite/{token}`).** Rejected as the canonical format: a raw
  custom-scheme URL is not a clickable/verifiable link in browsers or most chat surfaces and
  is inert when the app is not installed — precisely the unknown-recipient cases this feature
  targets. May still be added later as an internal fallback, but not as the shared format.
- **Firebase Dynamic Links.** Rejected: deprecated / shutting down; no new dependency on it.

## Consequences

- **Cross-team dependency (load-bearing).** Two static association files (and a web fallback
  page for the app-not-installed case) must be hosted on veryfyd.com. This is outside the
  mobile-only lane and must be coordinated; until the files are served and verified, App
  Links/Universal Links will silently fall back to opening the browser.
- **Shared contract with Kier.** #2098/#2135 must encode exactly `https://veryfyd.com/invite/{token}`.
- **Platform config is required work**, not polish: associated-domains entitlement + AASA on
  iOS; autoVerify intent-filter + assetlinks on Android; an inbound-link handler wired into
  `main.dart` that routes to the Preview screen and defers the token through auth when needed.
- **Reversibility is low once shared** — links and QR images already distributed keep pointing
  at this format, so a later change needs the web fallback to redirect old links.
