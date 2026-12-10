import 'dart:ui' show FlutterView, FrameTiming;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/services/frame_jank_reporter.dart';

Duration ms(int milliseconds) => Duration(milliseconds: milliseconds);

Duration us(int microseconds) => Duration(microseconds: microseconds);

/// A frame whose vsync was [vsync] on the frame clock, with the given build and
/// raster times.
FrameTiming _frame({Duration? vsync, Duration? build, Duration? raster}) {
  final start = (vsync ?? ms(1)).inMicroseconds;
  final buildFinish = start + (build ?? ms(5)).inMicroseconds;
  final rasterFinish = buildFinish + (raster ?? ms(5)).inMicroseconds;
  return FrameTiming(
    vsyncStart: start,
    buildStart: start,
    buildFinish: buildFinish,
    rasterStart: buildFinish,
    rasterFinish: rasterFinish,
    rasterFinishWallTime: rasterFinish,
  );
}

void main() {
  late List<(String, FrameStats)> flushed;

  /// The frame clock the reporter stamps screen changes with, in microseconds.
  var clock = 0;
  void clockAt(Duration time) => clock = time.inMicroseconds;

  FrameJankReporter build({double hz = 60, Duration flushEvery = const Duration(seconds: 30)}) {
    return FrameJankReporter(
      sink: (screen, stats) async => flushed.add((screen, stats)),
      flushEvery: flushEvery,
      refreshRate: () => hz,
      frameClockMicros: () => clock,
    );
  }

  /// What was sent so far, as `screen: total/janky/frozen`.
  List<String> sent() => [
    for (final (screen, stats) in flushed) '$screen: ${stats.total}/${stats.janky}/${stats.frozen}',
  ];

  setUp(() {
    flushed = [];
    clock = 0;
  });

  group('counting', () {
    test('counts frames over the 60 Hz budget as janky and over 700 ms as frozen', () async {
      final reporter = build()..screen = 'feed';
      reporter.onTimings([
        _frame(build: ms(5), raster: ms(5)),
        _frame(build: ms(20), raster: ms(5)),
        _frame(build: ms(5), raster: ms(17)),
        _frame(build: ms(400), raster: ms(400)),
      ]);
      await reporter.flush();

      expect(sent(), ['feed: 4/3/1']);
    });

    test('an empty batch is ignored', () async {
      final reporter = build()..screen = 'feed';

      expect(() => reporter.onTimings(const []), returnsNormally);
      await reporter.flush();

      expect(flushed, isEmpty);
      expect(reporter.screen, 'feed');
    });

    test('a frame exactly on the budget is not janky, one microsecond over it is', () async {
      const budget = Duration(microseconds: 16667);
      final reporter = build();
      reporter.onTimings([
        _frame(build: budget, raster: ms(1)),
        _frame(build: ms(1), raster: budget),
        _frame(build: budget + const Duration(microseconds: 1), raster: ms(1)),
        _frame(build: ms(1), raster: budget + const Duration(microseconds: 1)),
      ]);
      await reporter.flush();

      expect(sent(), ['other: 4/2/0']);
    });

    test('a frame is frozen only above 700 ms', () async {
      final reporter = build();
      reporter.onTimings([
        _frame(build: ms(350), raster: ms(350)),
        _frame(build: ms(350), raster: ms(350) + const Duration(microseconds: 1)),
      ]);
      await reporter.flush();

      expect(sent(), ['other: 2/2/1']);
    });

    test('uses the 120 Hz budget on a faster display', () async {
      final reporter = build(hz: 120);
      reporter.onTimings([_frame(build: ms(10), raster: ms(2))]);
      await reporter.flush();

      expect(sent(), ['other: 1/1/0']);
    });

    group('the budget follows the cadence of the frames', () {
      /// Six frames [gap] apart, each built in [buildTime] and rastered in 2 ms.
      List<FrameTiming> cadence(Duration gap, Duration buildTime) => [
        for (var i = 0; i < 6; i++) _frame(vsync: gap * i, build: buildTime, raster: ms(2)),
      ];

      test('frames 16.7 ms apart count against 60 Hz even if the display said 120 Hz', () async {
        final reporter = build(hz: 120);
        reporter.onTimings(cadence(us(16700), ms(10)));
        await reporter.flush();

        expect(sent(), ['other: 6/0/0']);
      });

      test('frames 8.3 ms apart count against 120 Hz even if the display said 60 Hz', () async {
        final reporter = build(hz: 60);
        reporter.onTimings(cadence(us(8300), ms(10)));
        await reporter.flush();

        expect(sent(), ['other: 6/6/0']);
      });

      test('the smallest gap of the batch is the cadence, wherever it falls', () async {
        final reporter = build(hz: 60);
        FrameTiming slow(int vsyncMicros) =>
            _frame(vsync: us(vsyncMicros), build: ms(10), raster: ms(2));

        // Gaps 8.3 ms then 91.7 ms, and 100 ms then 8.3 ms: the display says 60 Hz.
        reporter.onTimings([slow(0), slow(8300), slow(100000)]);
        reporter.onTimings([slow(200000), slow(300000), slow(308300)]);
        await reporter.flush();

        expect(sent(), ['other: 6/6/0']);
      });

      test('the budget is never shorter than a frame at 120 Hz', () async {
        final reporter = build(hz: 60);
        reporter.onTimings(cadence(ms(4), ms(6)));
        await reporter.flush();

        expect(sent(), ['other: 6/0/0']);
      });

      test('the budget is never longer than a frame at 60 Hz', () async {
        final reporter = build(hz: 120);
        reporter.onTimings(cadence(ms(33), ms(20)));
        await reporter.flush();

        expect(sent(), ['other: 6/6/0']);
      });

      test('the limits are 8333 and 16667 microseconds, to the microsecond', () async {
        final reporter = build();
        reporter.onTimings(cadence(us(16700), us(16667)));
        reporter.onTimings(cadence(us(16700), us(16668)));
        reporter.onTimings(cadence(ms(4), us(8333)));
        reporter.onTimings(cadence(ms(4), us(8334)));
        await reporter.flush();

        expect(sent(), ['other: 24/12/0']);
      });

      test('a frame alone on a 144 Hz display is judged like one among others', () async {
        final alone = build(hz: 144)..onTimings([_frame(build: ms(8), raster: ms(2))]);
        final among = build(hz: 144)..onTimings(cadence(us(8300), ms(8)));
        await alone.flush();
        await among.flush();

        expect(sent(), ['other: 1/0/0', 'other: 6/0/0']);
      });

      test('a frame alone on a 30 Hz display is judged against 16.7 ms at most', () async {
        final reporter = build(hz: 30);
        reporter.onTimings([_frame(build: ms(20), raster: ms(2))]);
        await reporter.flush();

        expect(sent(), ['other: 1/1/0']);
      });

      test('the limits hold for a frame alone too, to the microsecond', () async {
        final at144 = build(hz: 144);
        at144.onTimings([_frame(build: us(8333), raster: ms(2))]);
        at144.onTimings([_frame(build: us(8334), raster: ms(2))]);
        final at30 = build(hz: 30);
        at30.onTimings([_frame(build: us(16667), raster: ms(2))]);
        at30.onTimings([_frame(build: us(16668), raster: ms(2))]);
        await at144.flush();
        await at30.flush();

        expect(sent(), ['other: 2/1/0', 'other: 2/1/0']);
      });

      test('a batch without two distinct frames uses the refresh rate the display gave', () async {
        final slowFrame = _frame(build: ms(10), raster: ms(2));
        final at120 = build(hz: 120);
        final at60 = build(hz: 60);

        at120.onTimings([slowFrame]);
        at60.onTimings([slowFrame]);
        // Two frames with the same vsync have no gap to read a cadence from.
        at60.onTimings([slowFrame, slowFrame]);
        await at120.flush();
        await at60.flush();

        expect(sent(), ['other: 1/1/0', 'other: 3/0/0']);
      });
    });

    testWidgets('takes the refresh rate from the display when none is given', (tester) async {
      final reporter = FrameJankReporter(
        sink: (screen, stats) async => flushed.add((screen, stats)),
        frameClockMicros: () => clock,
      );
      addTearDown(tester.view.display.resetRefreshRate);
      final tenMilliseconds = _frame(build: ms(10), raster: ms(2));

      tester.view.display.refreshRate = 60;
      reporter.onTimings([tenMilliseconds]);
      await reporter.flush();
      tester.view.display.refreshRate = 120;
      reporter.onTimings([tenMilliseconds]);
      await reporter.flush();

      expect(sent(), ['other: 1/0/0', 'other: 1/1/0']);
    });

    testWidgets('refreshRateOf falls back to 60 Hz without a view or a reported rate', (
      tester,
    ) async {
      addTearDown(tester.view.display.resetRefreshRate);

      expect(FrameJankReporter.refreshRateOf(const <FlutterView>[]), 60);

      tester.view.display.refreshRate = 0;
      expect(FrameJankReporter.refreshRateOf(tester.platformDispatcher.views), 60);

      tester.view.display.refreshRate = 90;
      expect(FrameJankReporter.refreshRateOf(tester.platformDispatcher.views), 90);
    });
  });

  group('attributing frames to screens', () {
    test('changing the screen sends nothing by itself; the next flush sends each screen', () async {
      final reporter = build()..screen = 'feed';
      reporter.onTimings([_frame(vsync: ms(1))]);
      clockAt(ms(10));
      reporter.screen = 'other';
      await Future<void>.delayed(Duration.zero);

      expect(sent(), isEmpty);

      reporter.onTimings([_frame(vsync: ms(11)), _frame(vsync: ms(12))]);
      await reporter.flush();

      expect(sent(), ['feed: 1/0/0', 'other: 2/0/0']);
    });

    test(
      'frames that arrive late but started before a screen change count for the old one',
      () async {
        final reporter = build()..screen = 'feed';
        clockAt(ms(100));
        reporter.screen = 'other';

        // The engine hands timings over late: these started while the feed was on top.
        reporter.onTimings([_frame(vsync: ms(40)), _frame(vsync: ms(90))]);
        await reporter.flush();

        expect(sent(), ['feed: 2/0/0']);
      },
    );

    test('frames from before the first screen change count under other', () async {
      final reporter = build();
      clockAt(ms(100));
      reporter.screen = 'feed';

      reporter.onTimings([_frame(vsync: ms(50)), _frame(vsync: ms(150))]);
      await reporter.flush();

      expect(sent(), ['other: 1/0/0', 'feed: 1/0/0']);
    });

    test('frames that start after a screen change count for the new screen', () async {
      final reporter = build()..screen = 'feed';
      clockAt(ms(100));
      reporter.screen = 'other';

      // A frame that starts exactly at the change already belongs to the new screen.
      reporter.onTimings([_frame(vsync: ms(100)), _frame(vsync: ms(120))]);
      await reporter.flush();

      expect(sent(), ['other: 2/0/0']);
    });

    test('a batch that straddles a screen change is split between the two screens', () async {
      final reporter = build()..screen = 'feed';
      clockAt(ms(100));
      reporter.screen = 'other';

      reporter.onTimings([
        _frame(vsync: ms(10), build: ms(20)),
        _frame(vsync: ms(20), build: ms(20)),
        _frame(vsync: ms(110)),
        _frame(vsync: ms(120)),
        _frame(vsync: ms(130)),
      ]);
      await reporter.flush();

      expect(sent(), ['feed: 2/2/0', 'other: 3/0/0']);
    });

    test('several screen changes split a batch into each of their screens', () async {
      final reporter = build()..screen = 'feed';
      clockAt(ms(100));
      reporter.screen = 'other';
      clockAt(ms(200));
      reporter.screen = 'feed';

      reporter.onTimings([
        _frame(vsync: ms(50)),
        _frame(vsync: ms(150)),
        _frame(vsync: ms(250)),
        _frame(vsync: ms(260)),
      ]);
      await reporter.flush();

      expect(sent(), ['feed: 3/0/0', 'other: 1/0/0']);
    });

    test('of two changes at the same time the later one wins', () async {
      final reporter = build()..screen = 'feed';
      clockAt(ms(100));
      reporter.screen = 'other';
      reporter.screen = 'feed';

      reporter.onTimings([_frame(vsync: ms(100))]);
      await reporter.flush();

      expect(reporter.screen, 'feed');
      expect(sent(), ['feed: 1/0/0']);
    });

    test('a late frame after a periodic flush still goes to the old screen', () async {
      final reporter = build()..screen = 'feed';
      clockAt(ms(100));
      reporter.screen = 'other';

      // The timer, or the app going to the background, with nothing counted yet.
      await reporter.flush();
      reporter.onTimings([_frame(vsync: ms(50))]);
      await reporter.flush();

      expect(sent(), ['feed: 1/0/0']);
      expect(reporter.screen, 'other');
    });

    test('tag changes that no later frame can need are dropped as frames arrive', () async {
      final reporter = build()..screen = 'feed';
      clockAt(ms(100));
      reporter.screen = 'other';
      clockAt(ms(200));
      reporter.screen = 'feed';

      // This batch ends at 250 ms, after the last change: the older changes go.
      reporter.onTimings([_frame(vsync: ms(50)), _frame(vsync: ms(250))]);
      // Timings arrive in order, so only a frame out of order shows what was dropped:
      // 150 ms belongs to the other screen, but its change is not known any more.
      reporter.onTimings([_frame(vsync: ms(150))]);
      await reporter.flush();

      expect(sent(), ['feed: 3/0/0']);
      expect(reporter.screen, 'feed');
    });

    test('setting the screen that is already set changes nothing', () async {
      final reporter = build()..screen = 'feed';
      reporter.onTimings([_frame(vsync: ms(1))]);
      clockAt(ms(100));

      reporter.screen = 'feed';
      await Future<void>.delayed(Duration.zero);

      expect(sent(), isEmpty);

      reporter.onTimings([_frame(vsync: ms(5))]);
      await reporter.flush();

      expect(sent(), ['feed: 2/0/0']);
    });
  });

  group('flushing', () {
    test('a flush with no frames sends nothing', () async {
      await build().flush();

      expect(flushed, isEmpty);
    });

    test('a sink that throws does not break flush, and the next flush still delivers', () async {
      var calls = 0;
      final reporter = FrameJankReporter(
        sink: (screen, stats) async {
          if (calls++ == 0) throw StateError('sink down');
          flushed.add((screen, stats));
        },
        refreshRate: () => 60,
        frameClockMicros: () => clock,
      );

      reporter.onTimings([_frame()]);
      await reporter.flush();

      expect(flushed, isEmpty);

      reporter.onTimings([_frame()]);
      await reporter.flush();

      expect(sent(), ['other: 1/0/0']);
    });

    test('a sink that fails for one screen does not stop the others', () async {
      final reporter = FrameJankReporter(
        sink: (screen, stats) async {
          if (screen == 'feed') throw StateError('sink down');
          flushed.add((screen, stats));
        },
        refreshRate: () => 60,
        frameClockMicros: () => clock,
      )..screen = 'feed';
      clockAt(ms(100));
      reporter.screen = 'other';

      reporter.onTimings([_frame(vsync: ms(10)), _frame(vsync: ms(110))]);
      await reporter.flush();

      expect(sent(), ['other: 1/0/0']);
    });

    testWidgets('start counts the frames the engine reports and stop ends it', (tester) async {
      final reporter = build()..screen = 'feed';
      addTearDown(reporter.stop);
      final engine = tester.binding.platformDispatcher;

      reporter.start();
      reporter.start();
      engine.onReportTimings!([_frame(vsync: ms(1))]);
      await reporter.flush();

      expect(sent(), ['feed: 1/0/0']);

      reporter.stop();
      engine.onReportTimings!([_frame(vsync: ms(2))]);
      await reporter.flush();

      expect(sent(), ['feed: 1/0/0']);
    });

    testWidgets('flushes every flushEvery until stopped', (tester) async {
      final reporter = build(flushEvery: const Duration(seconds: 30))..screen = 'feed';
      addTearDown(reporter.stop);
      reporter.start();
      reporter.onTimings([_frame(vsync: ms(1))]);

      await tester.pump(const Duration(seconds: 29));
      expect(flushed, isEmpty);

      await tester.pump(const Duration(seconds: 1));
      expect(sent(), ['feed: 1/0/0']);

      reporter.stop();
      reporter.onTimings([_frame(vsync: ms(2))]);
      await tester.pump(const Duration(seconds: 90));
      expect(sent(), ['feed: 1/0/0']);
    });

    testWidgets('a reporter built without flushEvery flushes at 30 seconds, not at 29', (
      tester,
    ) async {
      // Built the way main.dart builds it: the default period is what runs in production.
      final reporter = FrameJankReporter(
        sink: (screen, stats) async => flushed.add((screen, stats)),
        refreshRate: () => 60,
        frameClockMicros: () => clock,
      )..screen = 'feed';
      addTearDown(reporter.stop);
      reporter.start();
      reporter.onTimings([_frame(vsync: ms(1))]);

      await tester.pump(const Duration(seconds: 29));
      expect(flushed, isEmpty);

      await tester.pump(const Duration(seconds: 1));
      expect(sent(), ['feed: 1/0/0']);
      reporter.stop();
    });

    testWidgets('flushes when the app is hidden and when it is paused', (tester) async {
      final reporter = build()..screen = 'feed';
      reporter.start();
      addTearDown(reporter.stop);
      addTearDown(() => _backToResumed(tester));
      reporter.onTimings([_frame(vsync: ms(1))]);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(flushed, isEmpty);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(sent(), ['feed: 1/0/0']);

      reporter.onTimings([_frame(vsync: ms(2)), _frame(vsync: ms(3))]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(sent(), ['feed: 1/0/0', 'feed: 2/0/0']);

      // Coming back is no trigger: a late batch waits for the timer.
      reporter.onTimings([_frame(vsync: ms(4))]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(sent(), ['feed: 1/0/0', 'feed: 2/0/0']);

      reporter.stop();
    });

    testWidgets('hide and pause flush; inactive, restart, show and resume do not', (tester) async {
      final reporter = build()..screen = 'feed';
      reporter.start();
      addTearDown(reporter.stop);
      addTearDown(() => _backToResumed(tester));

      // A frame is waiting at every step, so a flush on any of them would show.
      var frames = 0;
      void goTo(AppLifecycleState state) {
        reporter.onTimings([_frame(vsync: ms(++frames))]);
        tester.binding.handleAppLifecycleStateChanged(state);
      }

      goTo(AppLifecycleState.inactive);
      expect(flushed, isEmpty, reason: 'inactive does not flush');
      goTo(AppLifecycleState.hidden);
      expect(sent(), ['feed: 2/0/0'], reason: 'hidden flushes');
      goTo(AppLifecycleState.paused);
      expect(sent(), ['feed: 2/0/0', 'feed: 1/0/0'], reason: 'paused flushes');

      // The way back: restart (paused to hidden), show (hidden to inactive), resume.
      goTo(AppLifecycleState.hidden);
      expect(flushed, hasLength(2), reason: 'restart does not flush');
      goTo(AppLifecycleState.inactive);
      expect(flushed, hasLength(2), reason: 'show does not flush');
      goTo(AppLifecycleState.resumed);
      expect(flushed, hasLength(2), reason: 'resume does not flush');

      await reporter.flush();
      expect(sent().last, 'feed: 3/0/0', reason: 'the frames of the way back were still waiting');
      reporter.stop();
    });

    testWidgets('keeps flushing every flushEvery after the app was hidden', (tester) async {
      final reporter = build(flushEvery: const Duration(seconds: 30))..screen = 'feed';
      reporter.start();
      addTearDown(reporter.stop);
      addTearDown(() => _backToResumed(tester));
      reporter.onTimings([_frame(vsync: ms(1))]);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(sent(), ['feed: 1/0/0']);

      reporter.onTimings([_frame(vsync: ms(2))]);
      await tester.pump(const Duration(seconds: 30));

      expect(sent(), ['feed: 1/0/0', 'feed: 1/0/0']);
      reporter.stop();
    });

    group('background sends in a minute (the request budget)', () {
      test('a screen with no frames since the last flush is not sent', () async {
        final reporter = build()..screen = 'feed';
        reporter.onTimings([_frame(vsync: ms(1))]);
        clockAt(ms(100));
        reporter.screen = 'other';
        reporter.onTimings([_frame(vsync: ms(101))]);
        await reporter.flush();

        clockAt(ms(200));
        reporter.screen = 'feed';
        reporter.onTimings([_frame(vsync: ms(201))]);
        await reporter.flush();
        await reporter.flush();

        expect(sent(), ['feed: 1/0/0', 'other: 1/0/0', 'feed: 1/0/0']);
      });

      testWidgets('two 30 s ticks and three trips to the background send ten traces', (
        tester,
      ) async {
        final reporter = build(flushEvery: const Duration(seconds: 30));
        reporter.start();
        addTearDown(reporter.stop);
        addTearDown(() => _backToResumed(tester));

        // A moment on the feed and a moment elsewhere, a frame each.
        var at = 0;
        void useTheApp() {
          at += 100;
          clockAt(ms(at));
          reporter.screen = 'feed';
          reporter.onTimings([_frame(vsync: ms(at + 1))]);
          at += 100;
          clockAt(ms(at));
          reporter.screen = 'other';
          reporter.onTimings([_frame(vsync: ms(at + 1))]);
        }

        // Hidden and paused both flush; the second finds nothing new to send.
        Future<void> tripToTheBackground() async {
          final binding = tester.binding;
          binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
          binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
          binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          // A flush sends one screen after the other: let the second go out.
          await tester.pump();
        }

        useTheApp();
        await tester.pump(const Duration(seconds: 10)); // 10 s
        await tripToTheBackground();
        expect(flushed, hasLength(2));

        useTheApp();
        await tester.pump(const Duration(seconds: 20)); // 30 s: the first tick
        expect(flushed, hasLength(4));

        useTheApp();
        await tester.pump(const Duration(seconds: 10)); // 40 s
        await tripToTheBackground();
        expect(flushed, hasLength(6));

        useTheApp();
        await tester.pump(const Duration(seconds: 10)); // 50 s
        await tripToTheBackground();
        expect(flushed, hasLength(8));

        useTheApp();
        await tester.pump(const Duration(seconds: 10)); // 60 s: the second tick

        expect(sent(), [
          for (var flush = 0; flush < 5; flush++) ...['feed: 1/0/0', 'other: 1/0/0'],
        ]);
        reporter.stop();
      });
    });

    testWidgets('does not flush on app lifecycle changes once stopped', (tester) async {
      final reporter = build()..screen = 'feed';
      reporter.start();
      reporter.stop();
      addTearDown(() => _backToResumed(tester));
      reporter.onTimings([_frame(vsync: ms(1))]);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);

      expect(flushed, isEmpty);
    });
  });

  test('the Firebase sink does nothing while Firebase is not initialised', () async {
    await expectLater(firebasePerformanceSink('feed', FrameStats()..total = 1), completes);
  });
}

/// Leaves the binding as a test starts: resumed, through the allowed steps.
void _backToResumed(WidgetTester tester) {
  final binding = tester.binding;
  switch (binding.lifecycleState) {
    case AppLifecycleState.paused:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    case AppLifecycleState.hidden:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    case AppLifecycleState.inactive:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    case AppLifecycleState.resumed || AppLifecycleState.detached || null:
      break;
  }
}
