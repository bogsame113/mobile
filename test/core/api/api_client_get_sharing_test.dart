import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';
import 'package:veryfyd/main.dart' show getIt;

void main() {
  late HttpServer server;
  late ApiClient client;
  late int hits;
  late Completer<void> release;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'access_token': 'token'});
    hits = 0;
    release = Completer<void>();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.headers.contentType = ContentType.json;
      hits++;
      await release.future;
      request.response.write(jsonEncode({'hit': hits}));
      await request.response.close();
    });
    client = ApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
      onSessionExpired: () {},
      onErrorMessage: (_) {},
      onLogoutMessage: (_, _) {},
    );
  });

  tearDown(() async => server.close(force: true));

  test('the same GET asked together reaches the server once', () async {
    final calls = [
      client.get('/connection/list', queryParameters: {'page': 1}),
      client.get('/connection/list', queryParameters: {'page': 1}),
      client.get('/connection/list', queryParameters: {'page': 1}),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 100));
    release.complete();
    final responses = await Future.wait(calls);

    expect(hits, 1);
    expect(responses.map((r) => r.statusCode), everyElement(200));
  });

  test('a different page or path is its own request', () async {
    final calls = [
      client.get('/connection/list', queryParameters: {'page': 1}),
      client.get('/connection/list', queryParameters: {'page': 2}),
      client.get('/connection/other'),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 100));
    release.complete();
    await Future.wait(calls);

    expect(hits, 3);
  });

  test('a GET after the first one finished goes to the server again', () async {
    release.complete();
    await client.get('/connection/list');
    await client.get('/connection/list');

    expect(hits, 2);
  });

  test('a request with its own options is never shared', () async {
    final calls = [
      client.get('/connection/list', options: Options()),
      client.get('/connection/list', options: Options()),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 100));
    release.complete();
    await Future.wait(calls);

    expect(hits, 2);
  });

  test('a failure is given to everyone who shared the request', () async {
    await server.close(force: true);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.statusCode = 500;
      await request.response.close();
    });
    final failing = ApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
      onSessionExpired: () {},
      onErrorMessage: (_) {},
      onLogoutMessage: (_, _) {},
    );

    final a = failing.get('/connection/list').then<Object?>((_) => null);
    final b = failing.get('/connection/list').then<Object?>((_) => null);

    await expectLater(a, throwsA(isA<DioException>()));
    await expectLater(b, throwsA(isA<DioException>()));
  });

  test('a GET left in flight by the last account is not shared with the next',
      () async {
    final prefs = await SharedPreferences.getInstance();
    await server.close(force: true);
    final releaseA = Completer<void>();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final cookie = request.headers.value('cookie') ?? '';
      if (cookie.contains('token-A')) await releaseA.future;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'owner': cookie}));
      await request.response.close();
    });
    final shared = ApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
      onSessionExpired: () {},
      onErrorMessage: (_) {},
      onLogoutMessage: (_, _) {},
    );
    await prefs.setString('access_token', 'token-A');

    final aFeed = shared.get('/post/feed', queryParameters: {'page': 1});
    await Future<void>.delayed(const Duration(milliseconds: 100));
    SessionCleanup.run();
    await prefs.setString('access_token', 'token-B');
    final bFeed = shared.get('/post/feed', queryParameters: {'page': 1});
    releaseA.complete();
    await aFeed;

    expect((await bFeed).data['owner'], contains('token-B'));
  });

  test('shared() is the client registered in GetIt', () {
    getIt.registerSingleton<ApiClient>(client);
    addTearDown(getIt.reset);

    expect(ApiClient.shared(), same(client));
  });
}
