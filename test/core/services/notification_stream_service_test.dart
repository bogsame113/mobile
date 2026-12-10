import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/runtime_flags.dart';
import 'package:veryfyd/core/services/notification_stream_service.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  setUpAll(() {
    registerFallbackValue(Options());
  });

  late MockApiClient apiClient;

  setUp(() {
    apiClient = MockApiClient();
  });

  NotificationStreamService buildService({
    Duration heartbeatTimeout = const Duration(seconds: 30),
  }) => NotificationStreamService(
    apiClient: apiClient,
    baseUrl: 'https://example.test/notify',
    retryBaseDelay: const Duration(milliseconds: 5),
    retryMaxDelay: const Duration(milliseconds: 20),
    heartbeatTimeout: heartbeatTimeout,
  );

  DioException connectionError() => DioException(
    requestOptions: RequestOptions(path: '/notifications/stream'),
    type: DioExceptionType.connectionError,
  );

  Response<dynamic> streamedResponse(Stream<Uint8List> body) => Response(
    requestOptions: RequestOptions(path: '/notifications/stream'),
    statusCode: 200,
    data: ResponseBody(body, 200),
  );

  test('keeps retrying the connection while the network stays down', () async {
    var attempts = 0;
    when(() => apiClient.get(any(), options: any(named: 'options'))).thenAnswer((_) async {
      attempts++;
      throw connectionError();
    });

    final service = buildService();
    await service.startStream();

    // Give the self-healing retry loop time to run several backoff cycles.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await service.stopStream();

    expect(
      attempts,
      greaterThanOrEqualTo(3),
      reason:
          'service must keep retrying, not give up after one failed '
          'reconnect attempt while the network is still down',
    );
  });

  test('emits a connected status each time the stream (re)connects', () async {
    final firstBody = StreamController<Uint8List>();
    final secondBody = StreamController<Uint8List>();
    final bodies = <StreamController<Uint8List>>[firstBody, secondBody];
    var attempt = 0;
    when(() => apiClient.get(any(), options: any(named: 'options'))).thenAnswer((_) async {
      final index = attempt < bodies.length ? attempt : bodies.length - 1;
      attempt++;
      return streamedResponse(bodies[index].stream);
    });

    final service = buildService();
    final connects = <bool>[];
    final sub = service.connectionStatusStream.where((connected) => connected).listen(connects.add);

    await service.startStream();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(connects.length, 1, reason: 'the first successful connection should report connected');

    // Drop the live connection: the service must reconnect and report again
    // so the UI can re-sync the unread count it missed while offline.
    await firstBody.close();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(
      connects.length,
      greaterThanOrEqualTo(2),
      reason: 'reconnecting after a drop must report connected again',
    );

    await sub.cancel();
    await service.stopStream();
    await secondBody.close();
  });

  test('reconnects when no heartbeat arrives within the watchdog window', () async {
    // A half-open connection: it never delivers data, never errors and never
    // closes, so onError/onDone never fire. Only a watchdog can recover it.
    final deadBody = StreamController<Uint8List>();
    final liveBody = StreamController<Uint8List>();
    final bodies = <StreamController<Uint8List>>[deadBody, liveBody];
    var attempt = 0;
    when(() => apiClient.get(any(), options: any(named: 'options'))).thenAnswer((_) async {
      final index = attempt < bodies.length ? attempt : bodies.length - 1;
      attempt++;
      return streamedResponse(bodies[index].stream);
    });

    final service = buildService(heartbeatTimeout: const Duration(milliseconds: 30));
    await service.startStream();
    await Future<void>.delayed(const Duration(milliseconds: 15));
    expect(attempt, 1, reason: 'connected to the first (silent) stream');

    // No data and no heartbeat arrive; the watchdog must declare the
    // connection dead and open a fresh one.
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(
      attempt,
      greaterThanOrEqualTo(2),
      reason: 'a silent half-open connection must be detected and replaced',
    );

    await service.stopStream();
    await deadBody.close();
    await liveBody.close();
  });

  test('reconnectNow() retries immediately instead of waiting for backoff', () async {
    var attempts = 0;
    when(() => apiClient.get(any(), options: any(named: 'options'))).thenAnswer((_) async {
      attempts++;
      throw connectionError();
    });

    // Long backoff: without an explicit nudge the next retry is ~10s away,
    // far outside this test's window.
    final service = NotificationStreamService(
      apiClient: apiClient,
      baseUrl: 'https://example.test/notify',
      retryBaseDelay: const Duration(seconds: 10),
      retryMaxDelay: const Duration(seconds: 10),
      heartbeatTimeout: const Duration(seconds: 30),
    );

    await service.startStream();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(attempts, 1, reason: 'first attempt failed; backoff is far away');

    // Simulates returning to the foreground after the socket died silently.
    service.reconnectNow();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      attempts,
      greaterThanOrEqualTo(2),
      reason: 'reconnectNow must trigger an immediate attempt, not wait',
    );

    await service.stopStream();
  });

  test('stays closed while the notification_stream flag is off', () async {
    await RuntimeFlags.set(RuntimeFlags.notificationStream, false);
    addTearDown(() => RuntimeFlags.set(RuntimeFlags.notificationStream, true));
    final service = buildService();

    await service.startStream();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    verifyNever(() => apiClient.get(any(), options: any(named: 'options')));
    verifyNever(() => apiClient.post(any()));
    service.dispose();
  });
}
