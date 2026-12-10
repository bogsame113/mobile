import 'dart:async';
import 'dart:collection';

/// A job was dropped while it waited, because nobody wanted its answer any
/// more (the screen that asked for it was closed or scrolled away).
class RequestSkipped implements Exception {
  const RequestSkipped();

  @override
  String toString() => 'RequestSkipped: nobody wanted the answer any more';
}

/// Lets only [maxConcurrent] jobs run at once; the others wait for a turn.
///
/// A feed page builds dozens of pictures at the same moment and each one asks
/// the server for its address. Asked all together they reach the server as one
/// burst; asked through a limiter they arrive as a steady stream.
///
/// Waiting costs the last in line some time, so two things keep that short:
/// * with [newestFirst] the latest to ask goes first: while scrolling forward
///   that is what is on screen now, and what was scrolled past waits;
/// * a job given `stillWanted` is dropped when its turn comes and it returns
///   false, so nothing is asked for a screen that is gone.
class RequestLimiter {
  RequestLimiter({this.maxConcurrent = 6, this.newestFirst = false})
    : assert(maxConcurrent > 0, 'maxConcurrent must be positive');

  final int maxConcurrent;
  final bool newestFirst;
  int _running = 0;
  final ListQueue<_Waiting> _waiting = ListQueue<_Waiting>();

  /// Jobs running now.
  int get running => _running;

  /// Jobs waiting for a turn.
  int get waiting => _waiting.length;

  /// Runs [job] when a turn is free. A job that throws frees its turn too, and
  /// its error reaches the caller. Throws [RequestSkipped] when [stillWanted]
  /// says no at the moment its turn comes.
  Future<T> run<T>(
    Future<T> Function() job, {
    bool Function()? stillWanted,
  }) async {
    if (_running >= maxConcurrent) {
      final waiting = _Waiting(stillWanted);
      _waiting.addLast(waiting);
      // The turn is handed over by [_release]; [_running] already counts it.
      final go = await waiting.turn.future;
      if (!go) throw const RequestSkipped();
    } else {
      _running++;
    }

    try {
      return await job();
    } finally {
      _release();
    }
  }

  void _release() {
    while (_waiting.isNotEmpty) {
      final next = newestFirst ? _waiting.removeLast() : _waiting.removeFirst();
      if (!_isWanted(next)) {
        next.turn.complete(false);
        continue;
      }
      next.turn.complete(true);
      return;
    }
    _running--;
  }
}

bool _isWanted(_Waiting waiting) {
  final stillWanted = waiting.stillWanted;
  if (stillWanted == null) return true;
  try {
    return stillWanted();
  } catch (_) {
    // A check that fails must not leave the job (and its turn) waiting forever.
    return true;
  }
}

class _Waiting {
  _Waiting(this.stillWanted);

  final bool Function()? stillWanted;
  final Completer<bool> turn = Completer<bool>();
}
