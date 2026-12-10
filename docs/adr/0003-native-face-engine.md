# 0003 — Face detection goes through the native `face_focus` channel

- **Status:** Accepted
- **Date:** 2026-10-28
- **Context ticket:** Azure DevOps #2395 (Improve Facial Verification Camera Interface and Face Alignment)
- **Related:** design spec for ticket #2395 (kept outside this repo); CONTEXT.md → *Face guide*, *Aligned*.

## Context

The Video selfie screen needs a live check that one face sits inside the Face guide oval.
The app already has one face engine: the native `veryfyd/face_focus` MethodChannel
(2026-10-19), which crops profile photos with Apple Vision on iOS and the framework
`android.media.FaceDetector` on Android.

## Decision

Add a `detectFrame` method to `face_focus` and use it for the live check. The app keeps one
face engine, with no new package, asset or app-size change. New face or landmark needs extend
this channel first.

## Alternatives considered

- **`google_mlkit_face_detection` 0.15.1.** Better Android accuracy and landmarks. Rejected:
  it needs Flutter ≥3.44 / Dart ^3.12 (the lockfile floor was 3.41 / 3.11), and its pods have
  no arm64-simulator slice, so `flutter run` fails on iOS 26+ Apple-silicon simulators unless
  a binary-relabelling Podfile helper is adopted.
- **OpenCV Haar cascade (`opencv_dart`).** Already a dependency. Rejected: it turns the
  `objdetect` module back on (trimmed on 2026-10-22, #2282), adds a 930 KB cascade asset, and
  gives the app a second face engine.

## Consequences

- Android detection is the old eyes-based framework detector: it needs a roughly frontal face
  and estimates the box from eye distance. This is acceptable because the Face guide is
  advisory and an admin reviews every Video selfie.
- If a future feature needs landmarks, smile or head pose, revisit ML Kit with the simulator
  and SDK-floor costs above stated up front.
