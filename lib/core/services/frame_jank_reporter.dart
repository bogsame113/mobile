import 'dart:async';
import 'dart:ui' show FlutterView, FramePhase;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Frame counts for one screen between two flushes.
class FrameStats {
  int total = 0;
  int janky = 0;
  int frozen = 0;
}

/// Receives the counts for [screen] at each flush.
typedef FrameStatsSink = Future<void> Function(String screen, FrameStats stats);

/// Counts janky and frozen frames per screen and hands the counts to a sink.
///
/// A frame is janky when its build or raster phase exceeds the frame budget
/// (16.7 ms at 60 Hz, 8.3 ms at 120 Hz) and frozen when the whole frame took
/// longer than 700 ms. The budget comes from the cadence of the frames in the
/// batch, because the engine reports the display's refresh rate to Dart only at
/// launch and a display can switch between 60 and 120 Hz while the app runs;
/// the reported rate is the fallback. Screens tag themselves through [screen];
/// untagged frames count under `other`.
///
/// A frame belongs to the screen that was tagged when the frame started, not
/// when its timing arrives: the engine hands timings over in batches of up to
/// a second, so the arrival time lags behind the screen by that much. Each tag
/// change is stamped with the frame clock and each frame is matched to the
/// latest tag change that is not after its vsync.
///
/// Counts are kept per screen and flush every [flushEvery], when the app is
/// hidden or paused (a visit shorter than [flushEvery], or a swipe-kill, would
/// lose them otherwise) and on an explicit [flush]; a screen change sends
/// nothing by itself.
class FrameJankReporter {
  FrameJankReporter({
    required FrameStatsSink sink,
    this.flushEvery = const Duration(seconds: 30),
    double Function()? refreshRate,
    int Function()? frameClockMicros,
  }) : _sink = sink,
       _refreshRate = refreshRate ?? _displayRefreshRate,
       _frameClockMicros = frameClockMicros ?? _schedulerClockMicros;

  /// The app-wide reporter. Null in debug builds and in tests that do not set it.
  static FrameJankReporter? instance;

  static const Duration frozenThreshold = Duration(milliseconds: 700);

  /// The budget never gets shorter than a frame at 120 Hz or longer than a
  /// frame at 60 Hz, whatever the cadence of the frames is.
  static const Duration _shortestBudget = Duration(microseconds: 8333);
  static const Duration _longestBudget = Duration(microseconds: 16667);

  final FrameStatsSink _sink;
  final Duration flushEvery;
  final double Function() _refreshRate;
  final int Function() _frameClockMicros;

  /// Tag changes in the order they happened, each with the frame clock at the
  /// time. The last entry is the current screen and is never dropped; [onTimings]
  /// drops the ones no later frame can need.
  final List<({int stamp, String name})> _tags = [(stamp: 0, name: 'other')];

  /// Counts by screen since the last flush. A screen with no frames has no entry.
  Map<String, FrameStats> _stats = <String, FrameStats>{};

  Timer? _timer;
  AppLifecycleListener? _lifecycle;

  String get screen => _tags.last.name;

  /// Tags the frames from now on with [name].
  ///
  /// Nothing is sent: frames of the previous screen that arrive later are still
  /// counted for it, by their vsync time, and leave with the next [flush]
  /// together with the new screen's.
  set screen(String name) {
    if (name == screen) return;
    _tags.add((stamp: _frameClockMicros(), name: name));
  }

  void start() {
    if (_timer != null) return;
    SchedulerBinding.instance.addTimingsCallback(onTimings);
    _timer = Timer.periodic(flushEvery, (_) => unawaited(flush()));
    _lifecycle = AppLifecycleListener(
      onHide: () => unawaited(flush()),
      onPause: () => unawaited(flush()),
    );
  }

  void stop() {
    if (_timer == null) return;
    SchedulerBinding.instance.removeTimingsCallback(onTimings);
    _timer?.cancel();
    _timer = null;
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  @visibleForTesting
  void onTimings(List<FrameTiming> timings) {
    if (timings.isEmpty) return;
    final budget = _budgetFor(timings);
    for (final timing in timings) {
      final vsync = timing.timestampInMicroseconds(FramePhase.vsyncStart);
      final stats = _stats.putIfAbsent(_tags[_tagAt(vsync)].name, FrameStats.new);
      stats.total++;
      if (timing.buildDuration > budget || timing.rasterDuration > budget) {
        stats.janky++;
      }
      if (timing.totalSpan > frozenThreshold) stats.frozen++;
    }
    // Timings arrive in vsync order, so no later frame starts before this
    // batch's last one: the tag changes older than the one that applies to it
    // are not needed any more. This keeps the list short without the timer.
    _tags.removeRange(0, _tagAt(timings.last.timestampInMicroseconds(FramePhase.vsyncStart)));
  }

  /// The frame budget for one batch: while the app animates, the smallest gap
  /// between the vsync of two frames of the batch is one refresh interval. A
  /// batch without two distinct frames has no cadence to read, so it uses the
  /// refresh rate the display reported. Either way the budget is clamped to
  /// 120..60 Hz. So a lone frame is judged at the display's reported rate and a
  /// batch at its own cadence; the two agree only while the display runs at the
  /// rate it reported.
  Duration _budgetFor(List<FrameTiming> timings) {
    int? smallestGap;
    for (var i = 1; i < timings.length; i++) {
      final gap =
          timings[i].timestampInMicroseconds(FramePhase.vsyncStart) -
          timings[i - 1].timestampInMicroseconds(FramePhase.vsyncStart);
      if (gap > 0 && (smallestGap == null || gap < smallestGap)) smallestGap = gap;
    }
    final interval = smallestGap ?? (Duration.microsecondsPerSecond / _refreshRate()).round();
    return Duration(
      microseconds: interval.clamp(_shortestBudget.inMicroseconds, _longestBudget.inMicroseconds),
    );
  }

  /// The index of the tag change a frame that started at [vsyncMicros] belongs
  /// to: the latest one that is not after it, or the oldest known for older frames.
  int _tagAt(int vsyncMicros) {
    for (var i = _tags.length - 1; i > 0; i--) {
      if (_tags[i].stamp <= vsyncMicros) return i;
    }
    return 0;
  }

  /// Sends the counts gathered so far, one call per screen that had frames.
  /// A failing sink is logged and its counts are dropped; this never throws.
  Future<void> flush() async {
    final counted = _stats;
    _stats = <String, FrameStats>{};
    for (final entry in counted.entries) {
      try {
        await _sink(entry.key, entry.value);
      } catch (error) {
        // Telemetry must never hurt the app: drop the counts, never rethrow.
        debugPrint('Frame stats not sent: $error');
      }
    }
  }

  /// The frame clock of the scheduler: the engine's time stamp of the frame
  /// being built, or of the last one between frames. It shares an epoch with
  /// `FrameTiming.timestampInMicroseconds(FramePhase.vsyncStart)` but is the
  /// frame's target time, about one frame after its vsync, so the frame in
  /// progress at a tag change can land on the previous screen.
  static int _schedulerClockMicros() =>
      SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;

  static double _displayRefreshRate() =>
      refreshRateOf(WidgetsBinding.instance.platformDispatcher.views);

  /// The refresh rate of the first view's display; 60 Hz when there is no view
  /// or the display does not report one.
  @visibleForTesting
  static double refreshRateOf(Iterable<FlutterView> views) {
    final rate = views.isEmpty ? 0.0 : views.first.display.refreshRate;
    return rate > 0 ? rate : 60;
  }
}

/// Sends one `screen_frames` custom trace per flush: attribute `screen`,
/// metrics `frames_total`, `frames_janky`, `frames_frozen`.
Future<void> firebasePerformanceSink(String screen, FrameStats stats) async {
  if (Firebase.apps.isEmpty) return;
  final trace = FirebasePerformance.instance.newTrace('screen_frames');
  await trace.start();
  trace.putAttribute('screen', screen);
  trace.setMetric('frames_total', stats.total);
  trace.setMetric('frames_janky', stats.janky);
  trace.setMetric('frames_frozen', stats.frozen);
  await trace.stop();
}
