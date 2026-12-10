import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';

void main() {
  late HttpServer server;
  late ApiClient client;
  var refreshes = 0;
  var expired = 0;
  var rejectReplay = false;
  var offlineRefresh = false;
  var rejectRefresh = false;
  var failRefreshWithServerError = false;
  final validationTokens = <String?>[];
  late Completer<void> refreshStarted;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'access_token': 'old',
      'refresh_token': 'refresh',
    });
    refreshes = 0;
    expired = 0;
    rejectReplay = false;
    offlineRefresh = false;
    rejectRefresh = false;
    failRefreshWithServerError = false;
    validationTokens.clear();
    refreshStarted = Completer<void>();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path.endsWith('/auth/refresh-token')) {
        refreshes++;
        if (!refreshStarted.isCompleted) refreshStarted.complete();
        expect(
          request.headers.value(kClientAppHeaderName),
          kClientAppHeaderValue,
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (offlineRefresh) {
          final socket = await request.response.detachSocket();
          socket.destroy();
          return;
        }
        if (rejectRefresh) request.response.statusCode = 401;
        if (failRefreshWithServerError) request.response.statusCode = 500;
        request.response.write(jsonEncode({'access_token': 'new'}));
      } else if (request.uri.path.endsWith('/auth/validate-token')) {
        final token = request.uri.queryParameters['token'];
        validationTokens.add(token);
        if (token != 'new') {
          request.response.statusCode = 401;
          request.response.write('{"detail":"Token expired"}');
        } else {
          request.response.write(
            jsonEncode({
              'sub': 'returning-user@example.test',
              'user_id': 'returning-user',
              'exp':
                  DateTime.now()
                      .add(const Duration(minutes: 15))
                      .millisecondsSinceEpoch ~/
                  1000,
            }),
          );
        }
      } else if (rejectReplay ||
          request.headers.value('cookie') != 'access_token=new') {
        request.response.statusCode = 401;
        request.response.write('{}');
      } else {
        request.response.write('{"ok":true}');
      }
      await request.response.close();
    });
    client = ApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
      onSessionExpired: () => expired++,
      onErrorMessage: (_) {},
      onLogoutMessage: (_, _) {},
    );
  });

  tearDown(() async => server.close(force: true));

  test(
    'cold-start validation retries with the refreshed query token',
    () async {
      final repository = AuthRepository(apiClient: client);
      final result = await repository.validateStoredToken().timeout(
        const Duration(seconds: 5),
      );

      expect(result?.isValid, isTrue);
      expect(validationTokens, ['old', 'new']);
      expect(refreshes, 1);
      expect(expired, 0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('access_token'), 'new');
      expect(prefs.getString('refresh_token'), 'refresh');
    },
  );

  test('concurrent expired requests share refresh and all finish', () async {
    final responses = await Future.wait(
      List.generate(5, (_) => client.get('/feed')),
    ).timeout(const Duration(seconds: 5));
    expect(responses.every((response) => response.statusCode == 200), isTrue);
    expect(refreshes, 1);
    expect(expired, 0);
  });

  test(
    '401 after refresh settles without recursive refresh or loading forever',
    () async {
      rejectReplay = true;
      await expectLater(
        client.get('/feed').timeout(const Duration(seconds: 5)),
        throwsA(isA<DioException>()),
      );
      expect(refreshes, 1);
      // The refresh worked, so the session is kept: a session that is really
      // over is refused by the next refresh, which signs the user out.
      expect(expired, 0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('access_token'), 'new');
      expect(prefs.getString('refresh_token'), 'refresh');
    },
  );

  for (final failure in ['server error', 'network failure']) {
    test('validating a stored token keeps the session on a refresh $failure (#2257)', () async {
      failRefreshWithServerError = failure == 'server error';
      offlineRefresh = failure == 'network failure';

      await expectLater(
        AuthRepository(apiClient: client).validateStoredToken().timeout(const Duration(seconds: 20)),
        throwsA(isA<AuthException>().having((e) => e.statusCode, 'statusCode', isNot(401))),
      );

      expect(expired, 0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('access_token'), 'old');
      expect(prefs.getString('refresh_token'), 'refresh');
    });
  }

  test('a rejected refresh shows the expiry message once, after going to login (#2257)', () async {
    rejectRefresh = true;
    final events = <String>[];
    final other = ApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
      onSessionExpired: () => events.add('login'),
      onErrorMessage: (_) {},
      onLogoutMessage: (_, _) => events.add('message'),
    );
    await Future.wait(
      // Different paths: identical in-flight GETs would be shared as one request.
      ['/a', '/b', '/c'].map((path) async {
        await expectLater(
          other.get(path).timeout(const Duration(seconds: 5)),
          throwsA(isA<DioException>()),
        );
      }),
    );
    // Navigating to /login removes every route, so a message shown first is lost.
    expect(events, ['login', 'message']);
  });

  test('a server error while refreshing keeps the session', () async {
    failRefreshWithServerError = true;
    await expectLater(
      client.get('/feed').timeout(const Duration(seconds: 20)),
      throwsA(isA<DioException>()),
    );
    expect(expired, 0);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('access_token'), 'old');
    expect(prefs.getString('refresh_token'), 'refresh');

    failRefreshWithServerError = false;
    expect((await client.get('/feed')).statusCode, 200);
  });

  test(
    'a refresh rotated by another request does not end the session',
    () async {
      rejectRefresh = true;
      final pending = client.get('/feed');
      // Another refresh finished meanwhile and stored the new tokens.
      await refreshStarted.future.timeout(const Duration(seconds: 5));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('refresh_token', 'rotated');
      await prefs.setString('access_token', 'new');

      expect(
        (await pending.timeout(const Duration(seconds: 5))).statusCode,
        200,
      );
      expect(expired, 0);
    },
  );

  test(
    'a refresh rotated by another engine does not end the session',
    () async {
      rejectRefresh = true;
      // Warm this engine's preferences cache before the other engine writes.
      final prefs = await SharedPreferences.getInstance();
      final pending = client.get('/feed');
      await refreshStarted.future.timeout(const Duration(seconds: 5));
      // A second engine refreshed first: its tokens reach storage, but not
      // this engine's cache.
      SharedPreferences.setMockInitialValues({
        'access_token': 'new',
        'refresh_token': 'rotated',
      });
      expect(prefs.getString('refresh_token'), 'refresh');

      expect(
        (await pending.timeout(const Duration(seconds: 5))).statusCode,
        200,
      );
      expect(expired, 0);
      expect(prefs.getString('access_token'), 'new');
    },
  );

  test(
    'a refresh another engine saves just after the rejection keeps the session',
    () async {
      rejectRefresh = true;
      final prefs = await SharedPreferences.getInstance();
      final pending = client.get('/feed');
      await refreshStarted.future.timeout(const Duration(seconds: 5));
      // The rejection arrives after 50 ms; the other engine is still saving.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      SharedPreferences.setMockInitialValues({
        'access_token': 'new',
        'refresh_token': 'rotated',
      });

      expect(
        (await pending.timeout(const Duration(seconds: 5))).statusCode,
        200,
      );
      expect(expired, 0);
      expect(prefs.getString('refresh_token'), 'rotated');
    },
  );

  test('clients share one refresh', () async {
    final other = ApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
      onSessionExpired: () => expired++,
      onErrorMessage: (_) {},
      onLogoutMessage: (_, _) {},
    );
    final responses = await Future.wait([
      client.get('/feed'),
      other.get('/feed'),
      client.get('/feed'),
      other.get('/feed'),
    ]).timeout(const Duration(seconds: 5));

    expect(responses.every((response) => response.statusCode == 200), isTrue);
    expect(refreshes, 1);
    expect(expired, 0);
  });

  test('only a definite rejection ends the session', () {
    expect(endsSession(RefreshErrorType.authenticationError), isTrue);
    expect(endsSession(RefreshErrorType.idleTimeout), isTrue);
    expect(endsSession(RefreshErrorType.noRefreshToken), isTrue);
    expect(endsSession(RefreshErrorType.serverError), isFalse);
    expect(endsSession(RefreshErrorType.malformedResponse), isFalse);
    expect(endsSession(RefreshErrorType.unknown), isFalse);
    expect(endsSession(RefreshErrorType.networkError), isFalse);
    expect(endsSession(null), isFalse);
  });

  test('concurrent failed refresh notifies expiry once', () async {
    rejectRefresh = true;
    await Future.wait(
      List.generate(5, (_) async {
        await expectLater(
          client.get('/feed').timeout(const Duration(seconds: 5)),
          throwsA(isA<DioException>()),
        );
      }),
    );
    expect(refreshes, 1);
    expect(expired, 1);
  });

  test(
    'network failure during refresh preserves session and allows recovery',
    () async {
      offlineRefresh = true;
      await expectLater(
        client.get('/feed').timeout(const Duration(seconds: 5)),
        throwsA(isA<DioException>()),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('access_token'), 'old');
      expect(prefs.getString('refresh_token'), 'refresh');
      expect(expired, 0);
      offlineRefresh = false;
      expect((await client.get('/feed')).statusCode, 200);
      expect(refreshes, 2);
    },
  );
}
