import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/runtime_flags.dart';
import 'package:veryfyd/core/services/deferred_session_work.dart';
import 'package:veryfyd/core/services/notification_stream_service.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  const delay = Duration(milliseconds: 1500);

  setUpAll(() {
    registerFallbackValue(Options());
    SharedPreferences.setMockInitialValues({});
  });

  setUp(RuntimeFlags.resetForTesting);

  group('DeferredSessionWork', () {
    testWidgets('runs each task once, only after the frame and the delay', (
      tester,
    ) async {
      var runs = 0;
      final work = DeferredSessionWork(tasks: [() => runs++]);

      work.schedule();
      expect(runs, 0, reason: 'nothing starts with the sign-in itself');

      await tester.pump(); // the first frame
      await tester.pump(delay - const Duration(milliseconds: 1));
      expect(runs, 0, reason: 'still inside the wait');

      await tester.pump(const Duration(milliseconds: 1));
      expect(runs, 1);

      await tester.pump(const Duration(seconds: 10));
      expect(runs, 1, reason: 'one run per sign-in, not a poll');
    });

    testWidgets('scheduling again before it runs is still one run', (
      tester,
    ) async {
      var runs = 0;
      final work = DeferredSessionWork(tasks: [() => runs++]);

      work.schedule();
      work.schedule();
      await tester.pump();
      await tester.pump(delay);

      expect(runs, 1);
    });

    testWidgets('a sign-out before the frame drops the run', (tester) async {
      var runs = 0;
      final work = DeferredSessionWork(tasks: [() => runs++]);

      work.schedule();
      work.cancel();
      await tester.pump();
      await tester.pump(delay * 2);

      expect(runs, 0);
      expect(work.isPending, isFalse);
    });

    testWidgets('a sign-out during the wait drops the run', (tester) async {
      var runs = 0;
      final work = DeferredSessionWork(tasks: [() => runs++]);

      work.schedule();
      await tester.pump();
      expect(work.isPending, isTrue);
      work.cancel();
      await tester.pump(delay * 2);

      expect(runs, 0);
    });

    testWidgets('a second sign-in after a sign-out runs once more', (
      tester,
    ) async {
      var runs = 0;
      final work = DeferredSessionWork(tasks: [() => runs++]);

      work.schedule();
      await tester.pump();
      await tester.pump(delay);
      work.cancel();
      work.schedule();
      await tester.pump();
      await tester.pump(delay);

      expect(runs, 2);
    });

    testWidgets('a failing task neither stops the others nor throws', (
      tester,
    ) async {
      var ran = false;
      final work = DeferredSessionWork(
        tasks: [
          () => throw StateError('sync failure'),
          () async => throw StateError('async failure'),
          () => ran = true,
        ],
      );

      work.schedule();
      await tester.pump();
      await tester.pump(delay);
      await tester.pump();

      expect(ran, isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('request budget of the deferred sign-in work', () {
    testWidgets(
      'presence beat and notification stream: none before the delay, '
      'one of each after it, none after sign-out',
      (tester) async {
        final apiClient = MockApiClient();
        final body = StreamController<Uint8List>();
        when(() => apiClient.post(any())).thenAnswer(
          (_) async => Response(requestOptions: RequestOptions(path: '/')),
        );
        when(() => apiClient.get(any(), options: any(named: 'options')))
            .thenAnswer(
          (_) async => Response(
            requestOptions: RequestOptions(path: '/notifications/stream'),
            statusCode: 200,
            data: ResponseBody(body.stream, 200),
          ),
        );
        final service = NotificationStreamService(
          apiClient: apiClient,
          baseUrl: 'https://example.test/notify',
        );
        final work = DeferredSessionWork(tasks: [service.startStream]);

        work.schedule(); // AuthAuthenticatedState
        await tester.pump();
        await tester.pump(delay - const Duration(milliseconds: 1));
        verifyNever(() => apiClient.post(any()));
        verifyNever(() => apiClient.get(any(), options: any(named: 'options')));

        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump();
        verify(
          () => apiClient.post('https://example.test/notify/notifications/presence/heartbeat'),
        ).called(1);
        verify(
          () => apiClient.get(
            'https://example.test/notify/notifications/stream',
            options: any(named: 'options'),
          ),
        ).called(1);

        // Not awaited: testWidgets runs in fake time, which only pump() moves.
        work.cancel();
        unawaited(service.stopStream());
        unawaited(body.close());
        await tester.pump();
        service.dispose();
      },
    );

    testWidgets('a switched-off stream still makes no request after the delay', (
      tester,
    ) async {
      final apiClient = MockApiClient();
      // The switch is set before the first await inside set().
      unawaited(RuntimeFlags.set(RuntimeFlags.notificationStream, false));
      final service = NotificationStreamService(
        apiClient: apiClient,
        baseUrl: 'https://example.test/notify',
      );
      final work = DeferredSessionWork(tasks: [service.startStream]);

      work.schedule();
      await tester.pump();
      await tester.pump(delay);
      await tester.pump();

      verifyZeroInteractions(apiClient);
      service.dispose();
    });
  });
}
