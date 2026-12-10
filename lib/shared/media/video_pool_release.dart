/// Lets heavy work that needs the phone's video hardware (re-encoding a video
/// before upload) ask every pool of parked players to let go of theirs first.
///
/// Each parked player keeps a native decoder and buffers alive, and the
/// decoder is shared with everything else on the phone. Pools register a hook
/// when they start holding players; a pool that never started has nothing to
/// release. Releasing is best effort and never throws.
class VideoPoolRelease {
  const VideoPoolRelease._();

  static final Set<void Function()> _hooks = <void Function()>{};

  static void register(void Function() hook) => _hooks.add(hook);

  /// Releases every parked player. The next visit simply loads again.
  static void releaseAll() {
    for (final hook in List<void Function()>.of(_hooks)) {
      try {
        hook();
      } catch (_) {}
    }
  }
}
