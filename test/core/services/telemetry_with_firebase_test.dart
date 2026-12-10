import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:firebase_crashlytics_platform_interface/firebase_crashlytics_platform_interface.dart';
import 'package:firebase_performance_platform_interface/firebase_performance_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:veryfyd/core/services/crash_reporter.dart';
import 'package:veryfyd/core/services/frame_jank_reporter.dart';
import 'package:veryfyd/core/services/global_route_observer.dart';
import 'package:veryfyd/core/services/screen_frame_tag.dart';

/// The native side of Firebase core: one default app, with the constant that
/// Crashlytics asserts on when it is created.
class _CoreHost extends MockFirebaseApp {
  CoreInitializeResponse _defaultApp(String name) => CoreInitializeResponse(
    name: name,
    options: CoreFirebaseOptions(
      apiKey: '123',
      projectId: '123',
      appId: '123',
      messagingSenderId: '123',
    ),
    pluginConstants: {
      'plugins.flutter.io/firebase_crashlytics': {'isCrashlyticsCollectionEnabled': true},
    },
  );

  @override
  Future<CoreInitializeResponse> initializeApp(
    String appName,
    CoreFirebaseOptions initializeAppRequest,
  ) async => _defaultApp(appName);

  @override
  Future<List<CoreInitializeResponse>> initializeCore() async => [_defaultApp('[DEFAULT]')];
}

class _MockCrashlytics extends Mock
    with MockPlatformInterfaceMixin
    implements FirebaseCrashlyticsPlatform {
  @override
  FirebaseCrashlyticsPlatform setInitialValues({required bool isCrashlyticsCollectionEnabled}) =>
      this;
}

class _MockPerformance extends Mock
    with MockPlatformInterfaceMixin
    implements FirebasePerformancePlatform {
  @override
  FirebasePerformancePlatform delegateFor({required FirebaseApp app}) => this;
}

class _MockTrace extends Mock implements TracePlatform {}

/// A stack with one frame to look for in what Crashlytics receives.
final probeStack = StackTrace.fromString('#0      probeFrame (package:veryfyd/probe.dart:1:1)');

/// The Crashlytics and Performance plugins with Firebase initialised, and the
/// platform behind each of them replaced by a mock. The plugins keep the first
/// platform they see, so this runs once per test file.
void main() {
  late _MockCrashlytics crashlytics;
  late _MockPerformance performance;
  late bool Function(Object, StackTrace)? errorHookBefore;
  final recordedErrors = <Map<Symbol, dynamic>>[];

  When<Future<void>> whenRecordError() => when(
    () => crashlytics.recordError(
      exception: any(named: 'exception'),
      information: any(named: 'information'),
      reason: any(named: 'reason'),
      fatal: any(named: 'fatal'),
      buildId: any(named: 'buildId'),
      loadingUnits: any(named: 'loadingUnits'),
      stackTraceElements: any(named: 'stackTraceElements'),
    ),
  );

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerFallbackValue(<String>[]);
    TestFirebaseCoreHostApi.setUp(_CoreHost());
    await Firebase.initializeApp();
    crashlytics = _MockCrashlytics();
    performance = _MockPerformance();
    FirebaseCrashlyticsPlatform.instance = crashlytics;
    FirebasePerformancePlatform.instance = performance;
  });

  setUp(() {
    reset(crashlytics);
    reset(performance);
    when(() => crashlytics.setCrashlyticsCollectionEnabled(any())).thenAnswer((_) async {});
    when(() => crashlytics.deleteUnsentReports()).thenAnswer((_) async {});
    when(() => crashlytics.setCustomKey(any(), any())).thenAnswer((_) async {});
    whenRecordError().thenAnswer(
      (invocation) async => recordedErrors.add(invocation.namedArguments),
    );
    recordedErrors.clear();
    errorHookBefore = PlatformDispatcher.instance.onError;
  });

  tearDown(() {
    CrashReporter.resetForTesting();
    PlatformDispatcher.instance.onError = errorHookBefore;
    FrameJankReporter.instance = null;
  });

  /// The one report Crashlytics was given, as the platform received it.
  ({String exception, String information, String? reason, bool fatal, List<String> stackMethods})
  theRecordedError() {
    expect(recordedErrors, hasLength(1));
    final arguments = recordedErrors.single;
    final elements = arguments[#stackTraceElements] as List<Map<String, String>>? ?? const [];
    return (
      exception: arguments[#exception] as String,
      information: arguments[#information] as String,
      reason: arguments[#reason] as String?,
      fatal: arguments[#fatal] as bool,
      stackMethods: [for (final element in elements) element['method'] ?? ''],
    );
  }

  /// Collects what `FlutterError.presentError` is given into [presented], for the rest of the
  /// test.
  void capturingPresentedErrors(List<FlutterErrorDetails> presented) {
    final original = FlutterError.presentError;
    FlutterError.presentError = presented.add;
    addTearDown(() => FlutterError.presentError = original);
  }

  FlutterErrorDetails imageLoadFailure() => FlutterErrorDetails(
    exception: Exception(
      'Failed to load https://blob.example.net/user/a.jpg?sv=1&sig=PROBE-SECRET',
    ),
    stack: probeStack,
    context: ErrorDescription('while loading https://blob.example.net/c.jpg?token=PROBE-CONTEXT'),
    informationCollector:
        () => [ErrorDescription('see https://blob.example.net/i.jpg?sig=PROBE-INFO')],
  );

  group('in a release build', () {
    setUp(() => CrashReporter.isDebug = false);

    test('install turns collection on and routes uncaught async errors to Crashlytics', () async {
      await CrashReporter.install();

      verify(() => crashlytics.setCrashlyticsCollectionEnabled(true)).called(1);
      verifyNever(() => crashlytics.deleteUnsentReports());
      final hook = PlatformDispatcher.instance.onError;
      expect(hook, isNotNull);
      expect(hook, isNot(same(errorHookBefore)));

      final handled = hook!(
        Exception('upload failed: https://blob.example.net/a.jpg?sig=PROBE-SECRET'),
        probeStack,
      );

      expect(handled, isTrue);
      final recorded = theRecordedError();
      expect(recorded.fatal, isTrue);
      expect(
        recorded.exception,
        contains('upload failed: https://blob.example.net/a.jpg?<redacted>'),
      );
      expect(recorded.exception, isNot(contains('sig=')));
      expect(recorded.stackMethods, contains('probeFrame'));
    });

    test('before install a framework error is only presented and keys are not set', () {
      final presented = <FlutterErrorDetails>[];
      capturingPresentedErrors(presented);
      final details = imageLoadFailure();

      CrashReporter.recordFlutterError(details);
      CrashReporter.setKey('screen', 'feed');

      expect(presented, [details]);
      expect(recordedErrors, isEmpty);
      verifyNever(() => crashlytics.setCustomKey(any(), any()));
    });

    test('when install fails nothing is recorded or thrown afterwards', () async {
      when(
        () => crashlytics.setCrashlyticsCollectionEnabled(any()),
      ).thenAnswer((_) async => throw MissingPluginException('no Crashlytics'));
      final presented = <FlutterErrorDetails>[];
      capturingPresentedErrors(presented);
      final details = imageLoadFailure();

      await expectLater(CrashReporter.install(), throwsA(isA<MissingPluginException>()));
      CrashReporter.recordFlutterError(details);
      CrashReporter.setKey('screen', 'feed');

      expect(presented, [details]);
      expect(recordedErrors, isEmpty);
      verifyNever(() => crashlytics.setCustomKey(any(), any()));
      expect(PlatformDispatcher.instance.onError, same(errorHookBefore));
    });

    group('once installed', () {
      setUp(() async {
        await CrashReporter.install();
        clearInteractions(crashlytics);
      });

      test('a framework error is presented, and recorded as fatal with its text scrubbed', () {
        final presented = <FlutterErrorDetails>[];
        capturingPresentedErrors(presented);
        final details = imageLoadFailure();

        CrashReporter.recordFlutterError(details);

        expect(presented, [details]);
        final recorded = theRecordedError();
        expect(recorded.fatal, isTrue);
        expect(
          recorded.exception,
          contains('Failed to load https://blob.example.net/user/a.jpg?<redacted>'),
        );
        expect(recorded.exception, isNot(contains('sig=')));
        expect(recorded.exception, isNot(contains('PROBE-SECRET')));
        expect(recorded.reason, 'while loading https://blob.example.net/c.jpg?<redacted>');
        expect(recorded.stackMethods, contains('probeFrame'));
      });

      test('the information text of a framework error never reaches Crashlytics', () {
        capturingPresentedErrors([]);

        CrashReporter.recordFlutterError(imageLoadFailure());

        final recorded = theRecordedError();
        expect(recorded.information, isEmpty);
        expect('${recorded.exception} ${recorded.reason}', isNot(contains('PROBE-INFO')));
      });

      test('a framework error without a context is recorded without a reason', () {
        capturingPresentedErrors([]);

        CrashReporter.recordFlutterError(FlutterErrorDetails(exception: StateError('boom')));

        expect(theRecordedError().reason, isNull);
      });

      test('the plugin prints nothing: its own console report of the error stays off', () {
        capturingPresentedErrors([]);
        final printed = <String>[];

        runZoned(
          () => CrashReporter.recordFlutterError(imageLoadFailure()),
          zoneSpecification: ZoneSpecification(
            print: (self, parent, zone, line) => printed.add(line),
          ),
        );

        expect(printed, isEmpty);
      });

      test('setKey passes the key and the value to Crashlytics', () {
        CrashReporter.setKey('screen', 'feed');

        verify(() => crashlytics.setCustomKey('screen', 'feed')).called(1);
      });

      test('a Crashlytics call that fails is logged, not rethrown or recorded again', () async {
        capturingPresentedErrors([]);
        whenRecordError().thenAnswer((_) => Future<void>.error(MissingPluginException('down')));
        when(
          () => crashlytics.setCustomKey(any(), any()),
        ).thenAnswer((_) => Future<void>.error(MissingPluginException('down')));
        final logs = <String>[];
        final saved = debugPrint;
        debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
        addTearDown(() => debugPrint = saved);

        CrashReporter.recordFlutterError(imageLoadFailure());
        CrashReporter.setKey('screen', 'feed');
        // An error left unhandled would fail the test here.
        await Future<void>.delayed(Duration.zero);

        expect(logs, [
          'Crashlytics: MissingPluginException(down)',
          'Crashlytics: MissingPluginException(down)',
        ]);
      });
    });
  });

  group('in a debug build with Firebase initialised', () {
    test(
      'install turns collection off, deletes what was stored and leaves the hook alone',
      () async {
        await CrashReporter.install();

        verifyInOrder([
          () => crashlytics.setCrashlyticsCollectionEnabled(false),
          () => crashlytics.deleteUnsentReports(),
        ]);
        verifyNever(() => crashlytics.setCrashlyticsCollectionEnabled(true));
        expect(PlatformDispatcher.instance.onError, same(errorHookBefore));
      },
    );

    test('once installed nothing is recorded: errors are only presented, keys not set', () async {
      final presented = <FlutterErrorDetails>[];
      capturingPresentedErrors(presented);
      final details = imageLoadFailure();
      await CrashReporter.install();

      CrashReporter.recordFlutterError(details);
      CrashReporter.setKey('screen', 'feed');

      expect(presented, [details]);
      expect(recordedErrors, isEmpty);
      verifyNever(() => crashlytics.setCustomKey(any(), any()));
    });
  });

  group('the Firebase sink of the frame reporter', () {
    test(
      'starts a screen_frames trace, sets the screen and the three counts, and stops it',
      () async {
        final trace = _MockTrace();
        when(() => trace.start()).thenAnswer((_) async {});
        when(() => trace.stop()).thenAnswer((_) async {});
        when(() => performance.newTrace('screen_frames')).thenReturn(trace);

        await firebasePerformanceSink(
          'feed',
          FrameStats()
            ..total = 120
            ..janky = 7
            ..frozen = 2,
        );

        verifyInOrder([
          () => performance.newTrace('screen_frames'),
          () => trace.start(),
          () => trace.putAttribute('screen', 'feed'),
          () => trace.setMetric('frames_total', 120),
          () => trace.setMetric('frames_janky', 7),
          () => trace.setMetric('frames_frozen', 2),
          () => trace.stop(),
        ]);
        verifyNoMoreInteractions(trace);
      },
    );
  });

  group('the screen tag', () {
    testWidgets('sets the Crashlytics screen key: its screen on top, other when covered', (
      tester,
    ) async {
      CrashReporter.isDebug = false;
      await CrashReporter.install();
      clearInteractions(crashlytics);
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [globalRouteObserver],
          home: const Scaffold(body: ScreenFrameTag(screen: 'feed')),
        ),
      );
      verify(() => crashlytics.setCustomKey('screen', 'feed')).called(1);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('over'))));
      await tester.pumpAndSettle();
      verify(() => crashlytics.setCustomKey('screen', 'other')).called(1);

      navigator.pop();
      await tester.pumpAndSettle();
      verify(() => crashlytics.setCustomKey('screen', 'feed')).called(1);
    });
  });
}
