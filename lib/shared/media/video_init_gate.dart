import 'dart:async';
import 'dart:collection';

import 'feed_media_diagnostics.dart';

/// Limits how many feed video players are created at once.
///
/// Every player claims a native decoder and starts a network fetch. Scrolling
/// fast makes dozens of videos cross the visibility threshold within a second,
/// and starting (then immediately disposing) all of them at once exhausts
/// decoders and memory. Starts wait here instead, and a start whose card has
/// already scrolled away is dropped without ever creating a player.
///
/// Warm-ups (players created ahead of time) have a lane of their own, so a
/// slow warm-up can never hold up the video the user is looking at.
class VideoInitGate {
  VideoInitGate._();

  /// Players for videos on screen.
  static const int maxConcurrent = 2;

  /// Players created ahead of time.
  ///
  /// Two, so the second upcoming video is prepared while the first is, instead
  /// of waiting for it (on a slow network each one takes seconds). They are
  /// still behind what is on screen: that has its own lane.
  static const int maxConcurrentWarmups = 2;

  static final _Lane _visible = _Lane(maxConcurrent, 'visible');
  static final _Lane _warmup = _Lane(maxConcurrentWarmups, 'warmup');

  /// Number of on-screen players being created right now.
  static int get running => _visible.running;

  /// Number of warm-up players being created right now.
  static int get runningWarmups => _warmup.running;

  /// Runs [task] once a slot is free. Returns null, without running it, when
  /// [shouldRun] is false by then (the card scrolled away or was disposed).
  static Future<T?> run<T>(
    Future<T> Function() task, {
    bool Function()? shouldRun,
  }) => _visible.run(task, shouldRun: shouldRun);

  /// Same as [run], in the warm-up lane.
  static Future<T?> runWarmup<T>(
    Future<T> Function() task, {
    bool Function()? shouldRun,
  }) => _warmup.run(task, shouldRun: shouldRun);
}

class _Lane {
  _Lane(this.limit, this.name);

  final String name;

  final int limit;
  int running = 0;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

  Future<T?> run<T>(
    Future<T> Function() task, {
    bool Function()? shouldRun,
  }) async {
    if (shouldRun != null && !shouldRun()) return null;

    final asked = Stopwatch()..start();
    if (running < limit) {
      running++;
    } else {
      final waiter = Completer<void>();
      _waiters.add(waiter);
      FeedMediaDiagnostics.log('gate.$name.queued', 'running=$running waiting=${_waiters.length}');
      await waiter.future;
      // The slot was handed over by _release; running already counts it.
    }
    final waitedMs = asked.elapsedMilliseconds;

    try {
      if (shouldRun != null && !shouldRun()) {
        FeedMediaDiagnostics.log('gate.$name.dropped', 'waited=${waitedMs}ms (card gone)');
        return null;
      }
      final result = await task();
      FeedMediaDiagnostics.log('gate.$name.done', 'waited=${waitedMs}ms ran=${asked.elapsedMilliseconds - waitedMs}ms');
      return result;
    } catch (error) {
      FeedMediaDiagnostics.log('gate.$name.failed', 'waited=${waitedMs}ms ran=${asked.elapsedMilliseconds - waitedMs}ms error=${error.runtimeType}');
      rethrow;
    } finally {
      _release();
    }
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete();
    } else {
      running--;
    }
  }
}
