import 'dart:math' as math;

/// How long to wait before asking again whether a video that is still being
/// prepared has become ready.
///
/// The server suggests an interval (1.5 s). Followed as it is, every phone that
/// shows such a video asks every 1.5 s until it is ready, however long that
/// takes. This keeps to the suggestion at the start but never asks more often
/// than [minInterval], waits longer after each unanswered ask up to
/// [maxInterval], spreads the wait by a random +-20% so phones do not ask at the
/// same moment, and stops after [maxDuration]: a video that takes longer is
/// looked at again when it is next shown.
class PlaybackPollSchedule {
  PlaybackPollSchedule({math.Random? random, DateTime Function()? now})
    : _random = random ?? math.Random(),
      _now = now ?? DateTime.now;

  static const Duration minInterval = Duration(seconds: 3);
  static const Duration maxInterval = Duration(seconds: 15);
  static const Duration maxDuration = Duration(minutes: 5);
  static const Duration defaultServerInterval = Duration(milliseconds: 1500);

  final math.Random _random;
  final DateTime Function() _now;
  DateTime? _startedAt;
  int _asked = 0;

  /// The wait before the next ask, or null when it is time to stop.
  /// [serverInterval] is what the server suggested (zero when it did not).
  Duration? next(Duration serverInterval) {
    final now = _now();
    final startedAt = _startedAt ??= now;
    if (now.difference(startedAt) >= maxDuration) return null;

    final suggested =
        serverInterval > Duration.zero ? serverInterval : defaultServerInterval;
    final base = suggested < minInterval ? minInterval : suggested;
    // base, then twice, four times... never beyond maxInterval, unless the
    // server itself asks for longer than that: its wait is never shortened.
    final steps = _asked > 4 ? 4 : _asked;
    final grown = base.inMilliseconds * (1 << steps);
    final ceiling = math.max(maxInterval.inMilliseconds, base.inMilliseconds);
    final capped = math.min(grown, ceiling);
    _asked++;

    final spread = 0.8 + _random.nextDouble() * 0.4;
    return Duration(milliseconds: (capped * spread).round());
  }

  /// A new video, or the poll was stopped: the next ask starts from the beginning.
  void reset() {
    _startedAt = null;
    _asked = 0;
  }
}
