# CONTEXT — veryfyd_mobile glossary

Client-side vocabulary. The backend for communities/invites is **connection-service**
(its own glossary: `../connection-service/CONTEXT.md`). "Community" here is the same
thing connection-service calls an **Organization**.

## Invite Link
A shareable, revocable link that auto-joins whoever redeems it into one Community,
overriding the Community's access type (including `invite_only`). The client obtains an
opaque **Token** from the backend and wraps it into a shareable **Invite Link URL**.
The same link is what the raw link, the QR code, and (Kier's) V Chat card all carry.

Distinct from the two pre-existing membership paths below — do not conflate them in code or copy.

## Invite Members (direct) — *existing, NOT the new feature*
Inviting specific, already-known users by id into an `invite_only` Community
(`POST /connection/organizations/{id}/invite`). Targets named people who must accept.
UI label: **"Invite members"**.

## Join Request — *existing, NOT the new feature*
A user asks to join a `public`/`private` Community and waits for creator/admin approval.
Rejected outright for `invite_only`.

## Invite Link URL / transport
The canonical shareable form of an Invite Link: `https://veryfyd.com/invite/{token}`,
delivered as an **Android App Link / iOS Universal Link** so tapping it (or scanning the
QR, or the OS camera resolving it) opens the app on the **Preview screen**. See ADR 0001.

## Token
The opaque, URL-safe string minted by the backend that identifies one Invite Link. Travels
in the URL path. The client never generates it; it only wraps and transports it.

It is a **bearer credential**: whoever holds it can join. The backend returns it **only from the
mint response** and deliberately withholds it from the manage/list endpoint, so the client can
share a link **only at the moment it is minted** — as a raw link *or as its QR image*, both of
which encode the Token. A listed link can be viewed and revoked, never re-shared or re-QR'd.
Never logged.

## Mint / Manage links
The creator/admin surface: create an Invite Link (optional expiry + usage limit), copy/share it
**at creation time** (the only moment the Token is available — see Token), and see existing links
with their use count / limit / expiry / status to revoke them. Gated on the community
creator/admin role **and** the account-level "invite other users" entitlement. UI action:
**"Invite via link"**.

## Preview screen ("Join {Community}")
The recipient-facing screen shown when an Invite Link is opened. Calls the backend preview
endpoint (no membership change) to render the Community and the link's validity, then offers
**Redeem**.

## Redeem
The recipient consuming the Invite Link to join. On success the user is a joined member
immediately. Requires the user to be authenticated first (a logged-out tap defers the Token
through login, then resumes to the Preview screen).

Every successful redeem **outcome** — a fresh join, an already-member no-op, or a revived /
promoted membership — leaves the user a member of the Community. There is no success outcome
that is *not* a membership; "redeemed" and "is now a member" are the same fact.

## Invitation Code — *auth-service, NOT the Invite Link above*
A per-user code that gates **account registration** (owned by **auth-service**, not
connection-service). A new user must enter a valid one on the birthdate step to register;
its validity comes only from `POST /v1/auth/invitation/validate`. Every member has their
own code (`GET /v1/auth/me/invitation`) with a capacity (`invite_limit`) set by their role
level — today only level 2+ has any capacity, so a level-0/1 member's code is valid but has
no capacity.

Do **not** conflate with the **Invite Link** above: that joins a Community
(`veryfyd.com/invite/{token}`); this creates an account (backend signup URL
`…/signup?invite={token}`). Different backend, different URL, different outcome. Client copy
says **"Invitation code"** (registration) vs **"Invite via link"** (community).

## Connected feed

**Connected feed**:
The stream of eligible posts authored by the viewer's connections, served by
`/v2/post/posts/connections`. The home "Connected" tab was deleted in #2511. The only client
code still calling the endpoint is the fullscreen video player's `connection` tab
(`_FullscreenFeedTab.connection`), which takes only video posts and is not reachable from its
tab bar (only "Popular" is shown).
_Avoid_: connection feed, friends feed.

**General feed**:
The main "everyone" post stream (`/post/posts`), distinct from the Connected feed.
_Avoid_: main feed, home feed, for-you feed.

**Eligible post**:
A post that qualifies for a viewer's Connected feed. The **backend is the authority** — its
complete connection set plus any server-side rules decide eligibility. The client's former
degraded fallback (ADR 0002, superseded) is deleted; there is no client-side approximation.
_Avoid_: connection post, valid post.

## Community feed

**Community feed**:
Posts from the Communities the viewer is a **member** of, read one Community at a time and
shown roughly newest-first. Appears in two places: Home → Community tab and Groups →
Community Feeds tab. It is *not* guaranteed to show the newest posts across all of the
viewer's Communities on the first screen — each load reads only a few Communities, in turn.
_Avoid_: group feed, community posts tab.

**Recent community posts**:
The Community part of the Recent feed: member **and** public Communities. Not the same
thing as the Community feed, and the two page independently.
_Avoid_: public community feed.

**Ended community**:
A Community that the current feed won't ask again, because it had no more pages, returned no
posts, or refused access (removed, or the viewer left). It applies only until the next
refresh.
_Avoid_: exhausted, done, finished.

## Verification capture

**Video selfie**:
The short recording of the user's own face (10 s minimum, 30 s maximum) that an admin
watches by hand to verify the account. Recorded with the front camera on the capture
screen in video-selfie mode.
_Avoid_: facial verification recording, face video, liveness video.

**ID capture**:
The photo of the user's identity card taken with the back camera on the same capture
screen, then cropped to the card's edges.
_Avoid_: ID scan, document photo.

**Face guide**:
The oval drawn over the Video selfie preview, with an instruction line above it. It is
advisory: it tells the user where to put their face and never stops a recording.
_Avoid_: face outline, face frame, head outline.

**Aligned**:
The Face guide state in which exactly one face sits centred in the oval at a usable size
in enough light. Judged only before recording starts; it says nothing about who the face
belongs to.
_Avoid_: verified, detected, matched.
