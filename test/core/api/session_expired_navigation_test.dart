import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';
import 'package:veryfyd/features/auth/widgets/session_expired_dialog.dart';
import 'package:veryfyd/main.dart' show navigatorKey;

void main() {
  testWidgets('a rejected refresh on cold start logs out and keeps the expiry dialog (#2257)', (
    tester,
  ) async {
    // testWidgets answers every real HTTP request with 400; use the local server.
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'access_token': 'old', 'refresh_token': 'refresh'});
    late HttpServer server;
    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.statusCode = 401;
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"detail":"session_revoked"}');
        await request.response.close();
      });
    });
    // Wired like main.dart: a logout message, no onSessionExpired, so the
    // fallback navigation to /login (which removes every route) is used.
    final client = ApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
      onErrorMessage: (_) {},
      onLogoutMessage: (_, _) {
        showDialog<void>(
          context: navigatorKey.currentContext!,
          builder: (_) => const SessionExpiredDialog(),
        );
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Text('splash'),
        routes: {'/login': (_) => const Scaffold(body: Text('login'))},
      ),
    );

    Object? error;
    await tester.runAsync(() async {
      try {
        await AuthRepository(apiClient: client).validateStoredToken();
      } catch (e) {
        error = e;
      }
    });
    await tester.pumpAndSettle();

    expect(error, isA<AuthException>().having((e) => e.statusCode, 'statusCode', 401));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('access_token'), isNull);
    expect(prefs.getString('refresh_token'), isNull);
    expect(find.text('login'), findsOneWidget);
    expect(find.byType(SessionExpiredDialog), findsOneWidget);
    expect(find.text('Your session has expired. Please log in again.'), findsOneWidget);
    await tester.runAsync(() => server.close(force: true));
  });
}
