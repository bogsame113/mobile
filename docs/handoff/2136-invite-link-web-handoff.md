# Invite Link Web Handoff — Task 2136

Cross-team handoff for invite link support: associate files, fallback page, and Kier contract.

## What Web Must Host on veryfyd.com

### Association Files (Load-Bearing — Blocks Device Verification)

Two files must be hosted at the paths below, served with the specified content type and **no redirect**:

1. **Apple App Site Association**
   - URL: `https://veryfyd.com/.well-known/apple-app-site-association`
   - Content-Type: `application/json`
   - **No file extension**
   - Template: Use `docs/handoff/apple-app-site-association.json` from this repo
   - Before hosting: replace `<APPLE_TEAM_ID>` with the Apple Developer team ID

2. **Android Digital Asset Links**
   - URL: `https://veryfyd.com/.well-known/assetlinks.json`
   - Content-Type: `application/json`
   - Template: Use `docs/handoff/assetlinks.json` from this repo
   - Before hosting: replace `<RELEASE_SIGNING_SHA256_FINGERPRINT>` with the SHA-256 certificate fingerprint from the Android release signing keystore

Until both files are hosted and verified by Apple and Android respectively, tapping an invite link opens the browser (fallback page) instead of the app — this is expected per ADR 0001.

## Minimal Web Fallback Page

A fallback page must be hosted at `https://veryfyd.com/invite/{token}` for the app-not-installed case:

- Display invite context (inviter name, etc.)
- Include App Store button (link to Veryfyd app on iOS App Store)
- Include Play Store button (link to Veryfyd app on Google Play Store)
- **No deferred deep linking** after install — users install and launch the app manually; the fallback is terminal

## Kier Contract (#2098, #2135)

The V Chat card must encode **exactly** this URL format:

```
https://veryfyd.com/invite/{token}
```

Use this same format for:
- Raw link in card body
- QR code link target
- Any other reference to the invite endpoint

This ensures consistency across all invite vectors (card, QR, raw link).

## Placeholders Requiring External Input

The JSON templates contain two placeholders that must be filled before hosting:

- `<APPLE_TEAM_ID>` — from Apple Developer account (Team Settings)
- `<RELEASE_SIGNING_SHA256_FINGERPRINT>` — from Android release signing keystore (use `keytool -list -v -keystore <keystore-file>` to extract)

These cannot be resolved from the mobile repo and must be provided by the appropriate team owner before the files are deployed.
