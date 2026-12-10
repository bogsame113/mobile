import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/api/request_budget.dart';
import 'package:veryfyd/core/config/runtime_flags.dart';
import 'package:veryfyd/core/services/connection_request_stream_service.dart';

void main() {
  late HttpServer server;
  late int connections;
  late bool serverUp;
  late bool closeStreamAfterData;
  final open = <HttpResponse>[];

  Future<void> startServer(int port) async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    server.listen((request) async {
      connections++;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
      );
      request.response.write('data: {"Count":0,"Requests":[]}\n\n');
      await request.response.flush();
      if (closeStreamAfterData) {
        await request.response.close();
      } else {
        open.add(request.response);
      }
    });
  }

  ApiClient buildClient([int? port]) => ApiClient(
    baseUrl: 'http://127.0.0.1:${port ?? server.port}/v1',
    onSessionExpired: () {},
    onErrorMessage: (_) {},
    onLogoutMessage: (_, _) {},
  );

  Future<void> until(bool Function() condition) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (!condition()) {
      if (DateTime.now().isAfter(deadline)) fail('condition not met in time');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({'access_token': 'token'});
    RuntimeFlags.resetForTesting();
    RequestBudget.enabled = false;
    connections = 0;
    serverUp = true;
    closeStreamAfterData = false;
    open.clear();
    await startServer(0);
  });

  tearDown(() async {
    for (final response in open) {
      try {
        await response.close();
      } catch (_) {}
    }
    await server.close(force: true);
  });

  test('the wait grows from 5 s to 60 s and stays there', () {
    Duration at(int attempt) =>
        ConnectionRequestStreamService.reconnectDelay(attempt, jitter: 0);

    expect(at(0), const Duration(seconds: 5));
    expect(at(1), const Duration(seconds: 10));
    expect(at(2), const Duration(seconds: 20));
    expect(at(3), const Duration(seconds: 40));
    expect(at(4), const Duration(seconds: 60));
    expect(at(50), const Duration(seconds: 60));
  });

  test('the wait is spread so phones do not return together', () {
    Duration at(double random) =>
        ConnectionRequestStreamService.reconnectDelay(1, randomValue: random);

    expect(at(0), const Duration(seconds: 8));
    expect(at(0.5), const Duration(seconds: 10));
    expect(at(1), const Duration(seconds: 12));
  });

  test('a first attempt that fails is retried', () async {
    final port = server.port;
    await server.close(force: true);
    serverUp = false;

    final service = ConnectionRequestStreamService(
      apiClient: buildClient(port),
      delayFor: (_) => const Duration(milliseconds: 50),
    );
    await service.startStream();
    expect(service.isConnected, isFalse);

    await startServer(port);
    await until(() => service.isConnected);

    expect(serverUp, isFalse); // it was down for the first attempt
    expect(connections, greaterThanOrEqualTo(1));
    await service.stopStream();
    service.dispose();
  });

  test('a stream that ends is opened again', () async {
    closeStreamAfterData = true;
    final service = ConnectionRequestStreamService(
      apiClient: buildClient(),
      delayFor: (_) => const Duration(milliseconds: 50),
    );

    await service.startStream();
    await until(() => connections >= 3);

    await service.stopStream();
    final seen = connections;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(connections, seen, reason: 'stopped means no more reconnects');
    service.dispose();
  });

  test('it is closed in the background and opened again on return', () async {
    final service = ConnectionRequestStreamService(
      apiClient: buildClient(),
      delayFor: (_) => const Duration(milliseconds: 50),
    );
    await service.startStream();
    await until(() => service.isConnected);
    final before = connections;

    service.didChangeAppLifecycleState(AppLifecycleState.paused);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(service.isConnected, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(connections, before, reason: 'nothing reconnects in background');

    service.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await until(() => service.isConnected);
    expect(connections, before + 1);

    await service.stopStream();
    service.dispose();
  });

  test('a start while one is running does not open a second stream', () async {
    final service = ConnectionRequestStreamService(
      apiClient: buildClient(),
      delayFor: (_) => const Duration(milliseconds: 50),
    );

    await Future.wait([
      service.startStream(),
      service.startStream(),
      service.startStream(),
    ]);
    await until(() => service.isConnected);

    expect(connections, 1);
    await service.stopStream();
    service.dispose();
  });

  test('it stays closed when the flag is off', () async {
    await RuntimeFlags.set(RuntimeFlags.connectionStream, false);
    final service = ConnectionRequestStreamService(
      apiClient: buildClient(),
      delayFor: (_) => const Duration(milliseconds: 50),
    );

    await service.startStream();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(service.isConnected, isFalse);
    expect(connections, 0);
    service.dispose();
  });
}
