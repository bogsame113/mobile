import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

/// Measures "screen created → first frame with real content" as a
/// `screen_open` custom trace with attribute `screen`, and `start` when given
/// (`warm` when the content was already there as the screen was created, `cold`
/// when it had to be loaded). Inert in debug builds and without Firebase. Stop
/// always waits for start to finish, so a screen whose content is already there
/// on its first frame is still measured.
///
/// The trace is dropped when the app is hidden before the content arrives: its
/// stop would run only after the user comes back, and the sample would hold the
/// whole time in the background.
class ScreenOpenTrace {
  ScreenOpenTrace(String screen, {String? start}) : this._(_newTrace(screen), screen, start);

  /// Tests set this to give the public constructor a trace of their own: the
  /// real one is inert in debug builds and without Firebase, which is where
  /// every test runs. A null from it falls through to the real rules.
  @visibleForTesting
  static Trace? Function(String screen)? newTraceForTesting;

  static Trace? _newTrace(String screen) {
    final forTesting = newTraceForTesting?.call(screen);
    if (forTesting != null) return forTesting;
    if (kDebugMode || Firebase.apps.isEmpty) return null;
    return FirebasePerformance.instance.newTrace('screen_open');
  }

  @visibleForTesting
  ScreenOpenTrace.forTrace(Trace trace, String screen, {String? start})
    : this._(trace, screen, start);

  ScreenOpenTrace._(Trace? trace, String screen, String? start) : _trace = trace {
    final t = trace;
    if (t == null) return;
    _lifecycle = AppLifecycleListener(onHide: cancel);
    _started = t
        .start()
        .then((_) {
          t.putAttribute('screen', screen);
          if (start != null) t.putAttribute('start', start);
        })
        .catchError((Object error) {
          debugPrint('screen_open not started: $error');
          cancel();
        });
  }

  Trace? _trace;
  Future<void>? _started;
  AppLifecycleListener? _lifecycle;

  bool get isActive => _trace != null;

  /// Call when the first real content is in the tree; stops after that frame paints.
  void contentPainted() {
    final trace = _trace;
    final started = _started;
    if (trace == null || started == null) return;
    _trace = null;
    _stopWatchingLifecycle();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      unawaited(
        started.then((_) => trace.stop()).catchError((Object error) {
          debugPrint('screen_open not sent: $error');
        }),
      );
    });
  }

  /// Drops the trace without recording it (the screen closed before content, or
  /// the app was hidden before it).
  void cancel() {
    _trace = null;
    _stopWatchingLifecycle();
  }

  void _stopWatchingLifecycle() {
    _lifecycle?.dispose();
    _lifecycle = null;
  }
}
