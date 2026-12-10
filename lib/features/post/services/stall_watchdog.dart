/// Tells whether a job that reports signs of life (progress, log lines) has
/// gone quiet for too long.
///
/// A hardware decoder that is busy elsewhere can leave an encode waiting
/// without ever failing; only an overall timeout of many minutes would catch
/// it. This watches for the silence instead, so the caller can stop the job
/// and try another way within seconds.
class StallWatchdog {
  StallWatchdog({required this.stallTimeout, DateTime Function()? now})
    : _now = now ?? DateTime.now {
    _lastSignOfLife = _now();
  }

  /// How long without a sign of life counts as stalled.
  final Duration stallTimeout;

  final DateTime Function() _now;
  late DateTime _lastSignOfLife;

  /// The job showed it is alive.
  void touch() => _lastSignOfLife = _now();

  /// Time since the last sign of life.
  Duration get quietFor => _now().difference(_lastSignOfLife);

  bool get isStalled => quietFor >= stallTimeout;
}
