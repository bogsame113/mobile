import 'dart:async';

import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/foundation.dart'
    show FlutterMemoryAllocations, ObjectCreated, ObjectDisposed, ObjectEvent;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/services/screen_open_trace.dart';

class _MockTrace extends Mock implements Trace {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The app lifecycle listeners that were created and not yet disposed.
  final aliveListeners = <AppLifecycleListener>{};

  void trackListeners(ObjectEvent event) {
    final object = event.object;
    if (object is! AppLifecycleListener) return;
    if (event is ObjectCreated) aliveListeners.add(object);
    if (event is ObjectDisposed) aliveListeners.remove(object);
  }

  setUp(() {
    aliveListeners.clear();
    FlutterMemoryAllocations.instance.addListener(trackListeners);
  });

  tearDown(() {
    FlutterMemoryAllocations.instance.removeListener(trackListeners);
    // Whatever a test did, the trace must not leave its listener behind.
    expect(aliveListeners, isEmpty);
  });

  /// A trace whose start finishes when [started] completes. Create the completer
  /// inside the test body: only then does `tester.pump` run its callbacks.
  _MockTrace mockTrace(Completer<void> started) {
    final trace = _MockTrace();
    when(() => trace.start()).thenAnswer((_) => started.future);
    when(() => trace.stop()).thenAnswer((_) async {});
    return trace;
  }

  /// Builds a tree whose build reports its content, as the feed does.
  Future<void> paintContent(WidgetTester tester, ScreenOpenTrace open) {
    return tester.pumpWidget(
      Builder(
        builder: (context) {
          open.contentPainted();
          return const SizedBox();
        },
      ),
    );
  }

  /// The app goes to the background and comes back, through the states a phone reports.
  void hideApp(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  }

  void showApp(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  /// Runs [body] with `debugPrint` collected into [logs] instead of printed.
  Future<void> capturing(List<String> logs, Future<void> Function() body) async {
    final saved = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    try {
      await body();
    } finally {
      debugPrint = saved;
    }
  }

  test('the production constructor is inert in debug builds and without Firebase', () {
    final open = ScreenOpenTrace('feed');

    expect(open.isActive, isFalse);
    expect(open.contentPainted, returnsNormally);
    expect(open.cancel, returnsNormally);
  });

  testWidgets('stop waits for start to finish, with the screen attribute in between', (
    tester,
  ) async {
    final started = Completer<void>();
    final trace = mockTrace(started);
    final open = ScreenOpenTrace.forTrace(trace, 'feed');
    expect(open.isActive, isTrue);

    await paintContent(tester, open);
    verifyNever(() => trace.stop());

    started.complete();
    await tester.pump();

    verifyInOrder([
      () => trace.start(),
      () => trace.putAttribute('screen', 'feed'),
      () => trace.stop(),
    ]);
    verifyNoMoreInteractions(trace);
  });

  testWidgets('start resolved first: one stop over two paints', (tester) async {
    final started = Completer<void>();
    final trace = mockTrace(started);
    final open = ScreenOpenTrace.forTrace(trace, 'feed');
    started.complete();
    await tester.pump();

    await paintContent(tester, open);
    await paintContent(tester, open);

    verify(() => trace.stop()).called(1);
  });

  testWidgets('a trace cancelled before content is never stopped', (tester) async {
    final started = Completer<void>();
    final trace = mockTrace(started);
    final open = ScreenOpenTrace.forTrace(trace, 'feed');

    open.cancel();
    expect(open.isActive, isFalse);
    started.complete();
    await tester.pump();
    await paintContent(tester, open);

    verifyNever(() => trace.stop());
  });

  testWidgets('a start that fails switches the trace off and nothing escapes', (tester) async {
    final trace = mockTrace(Completer<void>());
    when(() => trace.start()).thenAnswer((_) => Future<void>.error(StateError('no channel')));
    final logs = <String>[];

    await capturing(logs, () async {
      final open = ScreenOpenTrace.forTrace(trace, 'feed');
      await tester.pump();
      expect(open.isActive, isFalse);

      await paintContent(tester, open);
    });

    verifyNever(() => trace.stop());
    expect(tester.takeException(), isNull);
    expect(logs.single, contains('screen_open not started'));
  });

  testWidgets('a stop that fails is logged and nothing escapes', (tester) async {
    final started = Completer<void>();
    final trace = mockTrace(started);
    when(() => trace.stop()).thenAnswer((_) => Future<void>.error(StateError('stop failed')));
    final logs = <String>[];

    await capturing(logs, () async {
      final open = ScreenOpenTrace.forTrace(trace, 'feed');
      started.complete();
      await tester.pump();

      await paintContent(tester, open);
    });

    expect(tester.takeException(), isNull);
    expect(logs.single, contains('screen_open not sent'));
  });

  testWidgets('the public constructor takes the trace the test hook gives for its screen', (
    tester,
  ) async {
    final started = Completer<void>();
    final trace = mockTrace(started);
    ScreenOpenTrace.newTraceForTesting = (screen) => screen == 'feed' ? trace : null;
    addTearDown(() => ScreenOpenTrace.newTraceForTesting = null);

    final feed = ScreenOpenTrace('feed', start: 'cold');
    final other = ScreenOpenTrace('other');

    // Nothing from the hook for `other`: the real rules apply, and they are inert under test.
    expect(feed.isActive, isTrue);
    expect(other.isActive, isFalse);

    started.complete();
    await tester.pump();
    await paintContent(tester, feed);

    verifyInOrder([
      () => trace.start(),
      () => trace.putAttribute('screen', 'feed'),
      () => trace.putAttribute('start', 'cold'),
      () => trace.stop(),
    ]);
    verifyNoMoreInteractions(trace);
  });

  for (final kind in ['warm', 'cold']) {
    testWidgets('puts the start attribute $kind after the screen when it is given', (tester) async {
      final started = Completer<void>();
      final trace = mockTrace(started);
      final open = ScreenOpenTrace.forTrace(trace, 'feed', start: kind);
      started.complete();
      await tester.pump();

      await paintContent(tester, open);

      verifyInOrder([
        () => trace.start(),
        () => trace.putAttribute('screen', 'feed'),
        () => trace.putAttribute('start', kind),
        () => trace.stop(),
      ]);
      verifyNoMoreInteractions(trace);
    });
  }

  testWidgets('a listener watches the app while the trace waits for content', (tester) async {
    final open = ScreenOpenTrace.forTrace(mockTrace(Completer<void>()), 'feed');

    expect(aliveListeners, hasLength(1));

    open.cancel();

    expect(aliveListeners, isEmpty);
  });

  testWidgets('cancelling again after the content or a hide is harmless', (tester) async {
    final started = Completer<void>();
    final trace = mockTrace(started);
    final painted = ScreenOpenTrace.forTrace(trace, 'feed');
    final hidden = ScreenOpenTrace.forTrace(mockTrace(Completer<void>()), 'feed');
    addTearDown(() => showApp(tester));
    started.complete();
    await tester.pump();

    await paintContent(tester, painted);
    hideApp(tester);

    // The page does this when it closes, whatever happened before.
    painted.cancel();
    hidden.cancel();
    painted.cancel();

    expect(tester.takeException(), isNull);
    verify(() => trace.stop()).called(1);
  });

  testWidgets('an app hidden before the content arrives drops the trace for good', (tester) async {
    final started = Completer<void>();
    final trace = mockTrace(started);
    final open = ScreenOpenTrace.forTrace(trace, 'feed');
    addTearDown(() => showApp(tester));

    hideApp(tester);

    expect(open.isActive, isFalse);
    expect(aliveListeners, isEmpty);

    showApp(tester);
    started.complete();
    await tester.pump();
    await paintContent(tester, open);

    verifyNever(() => trace.stop());
  });

  testWidgets('an app hidden after the content arrived still gets its one stop', (tester) async {
    final started = Completer<void>();
    final trace = mockTrace(started);
    final open = ScreenOpenTrace.forTrace(trace, 'feed');
    addTearDown(() => showApp(tester));

    await paintContent(tester, open);
    expect(aliveListeners, isEmpty);
    hideApp(tester);
    started.complete();
    await tester.pump();

    verify(() => trace.stop()).called(1);
  });
}
