import 'package:flutter/foundation.dart';

/// Tells background saving of upcoming videos when a video the user is
/// watching is waiting for data, so saving yields the network to it.
///
/// Players report here from their controller listeners. A report goes stale
/// after [staleAfter], so a player that vanished without releasing can never
/// hold saving back for long.
class PlaybackBufferingGate {
  PlaybackBufferingGate._();

  static const Duration staleAfter = Duration(seconds: 15);

  static final Map<Object, DateTime> _buffering = <Object, DateTime>{};

  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  /// Whether a playing video is waiting for data right now.
  static bool get isBuffering {
    final limit = now().subtract(staleAfter);
    _buffering.removeWhere((_, reportedAt) => reportedAt.isBefore(limit));
    return _buffering.isNotEmpty;
  }

  /// [owner] is waiting for data ([buffering]) or no longer is.
  static void report(Object owner, bool buffering) {
    if (buffering) {
      _buffering[owner] = now();
    } else {
      _buffering.remove(owner);
    }
  }

  /// [owner] is gone; it can no longer be waiting.
  static void release(Object owner) => _buffering.remove(owner);

  @visibleForTesting
  static void reset() => _buffering.clear();
}
