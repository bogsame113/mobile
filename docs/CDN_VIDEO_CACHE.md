# CDN video cache

`VideoStreamSupport.createAndInitializeNetworkController` routes CDN playback
through `CdnVideoCache`, a loopback-only HTTP proxy shared by feed, fullscreen,
and video preloading. Azure read URLs are converted to `dev-blob.veryfyd.com`
before proxying. Uploads use the original presigned URL unchanged.

Configure `MEDIA_CDN_HOST` and `MEDIA_STORAGE_HOST` in `.env` using hostnames
only (no scheme or path). Missing or blank values use the development hosts above.
Restart the app after changing these values so the video cache uses the new host.

The proxy streams bytes to the player while writing a temporary disk file.
Only complete successful CDN media responses are retained. HLS playlists and
encryption keys are fetched fresh; segment and variant references, audio tracks,
and initialization maps are resolved relative to their playlist. API cookies
stay on the API origin and are never forwarded to the CDN.

Progressive video responses and HTTP byte ranges are cached as separate objects.
Replaying the same range reuses it; overlapping ranges are not merged. Objects
over 64 MiB continue streaming without retention. This is playback reuse, not
an offline video download feature.

## Limits and freshness

- 256 MiB total retained media; least recently used objects are evicted.
- 64 MiB maximum per file/range; downloads stream to disk rather than memory.
- At most seven days of validity, shortened by origin `max-age` and SAS expiry.
- `no-store`, `no-cache`, and `private` responses are never retained.
- Expired objects, interrupted downloads, and orphan files are cleaned on startup.
- Concurrent requests for the same cache object share one download.

Azure SAS authorization fields are excluded from object identity to allow reuse
after playlist signatures rotate. Before using cached bytes with a different
signed URL, the proxy sends a HEAD request to the CDN: the URL must be accepted
and its ETag must match. Other query parameters remain part of the cache key.
An unchanged signed URL can reuse its still-valid entry without another request.

Disk errors leave network streaming available. If proxy initialization fails,
the shared player retries the original CDN source, preserving HLS format-hint
fallback. Controller source comparisons resolve loopback URLs back to their
original URL so prewarming and playback upgrades keep working.

Android allows cleartext only for loopback and the local emulator API address;
iOS allows local networking. Remote CDN traffic remains HTTPS.

## Verification

```sh
flutter test --no-pub test/shared/media test/shared/image
flutter analyze --no-pub lib/shared/media/cdn_video_cache.dart lib/shared/media/video_stream_support.dart test/shared/media/cdn_video_cache_test.dart
```

The cache tests use a local HTTP server and temporary directory to verify reuse
across instances, range responses, playlist rewriting, rotating/denied signatures,
ETag changes, credential isolation, concurrency, eviction, corruption, and disk
failure. Native Android/iOS playback still needs device verification.
