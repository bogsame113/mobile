import 'dart:async';

import 'package:flutter/widgets.dart';

/// Work that must run once after a sign-in, but not while the first screen is
/// still loading (the presence beat, the notification stream and its unread
/// count, the push token). Starting it with the sign-in put its requests and
/// its rebuilds into the same frames as the first posts.
///
/// [schedule] waits for the next frame, then [delay], then starts every task
/// once. Calling it again before that restarts the wait (still one run).
/// [cancel] (sign-out) drops a run that has not started. A task that throws
/// never stops the others and never reaches the caller.
class DeferredSessionWork {
  DeferredSessionWork({
    required List<FutureOr<void> Function()> tasks,
    this.delay = defaultDelay,
  }) : _tasks = tasks;

  /// Long enough for the first feed page to be asked for and drawn first.
  static const Duration defaultDelay = Duration(milliseconds: 1500);

  final List<FutureOr<void> Function()> _tasks;
  final Duration delay;

  Timer? _timer;
  int _generation = 0;

  bool get isPending => _timer != null;

  void schedule() {
    cancel();
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (generation != _generation) return;
      _timer = Timer(delay, _run);
    });
    // A callback alone does not ask for a frame; make sure one comes.
    WidgetsBinding.instance.scheduleFrame();
  }

  void cancel() {
    _generation++;
    _timer?.cancel();
    _timer = null;
  }

  void _run() {
    _timer = null;
    for (final task in _tasks) {
      // Future.sync also catches a task that throws before its first await.
      unawaited(Future<void>.sync(task).catchError((Object _) {}));
    }
  }
}
