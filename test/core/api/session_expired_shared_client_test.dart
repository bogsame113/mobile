import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:veryfyd/features/auth/widgets/session_expired_dialog.dart';
import 'package:veryfyd/main.dart' show getIt, navigatorKey;

void main() {
  late HttpServer server;
  late List<RefreshErrorType?> types;

  /// A server that refuses every request with [detail], and the app's client
  /// registered as main.dart does: a logout message that shows the dialog.
  Future<void> setUpApp(WidgetTester tester, String detail) async {
    // testWidgets answers every real HTTP request with 400; use the local server.
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'access_token': 'old', 'refresh_token': 'refresh'});
    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.statusCode = 401;
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"detail":"$detail"}');
        await request.response.close();
      });
    });
    addTearDown(() => tester.runAsync(() => server.close(force: true)));
    // The default base URL, so a client built without one reaches the server too.
    Environment.initialize(apiBaseUrl: 'http://127.0.0.1:${server.port}/v1');
    types = [];
    getIt.registerSingleton<ApiClient>(
      ApiClient(
        onErrorMessage: (_) {},
        onLogoutMessage: (type, _) {
          types.add(type);
          showDialog<void>(
            context: navigatorKey.currentContext!,
            builder: (_) => const SessionExpiredDialog(),
          );
        },
      ),
    );
    addTearDown(getIt.reset);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Scaffold(body: Text('splash')),
        routes: {'/login': (_) => const Scaffold(body: Text('login'))},
      ),
    );
  }

  Future<void> getIgnoringError(String path) async {
    try {
      await ApiClient.shared().get(path);
    } catch (_) {}
  }

  testWidgets('a session that ends on a shared() call site shows the expiry dialog, once', (
    tester,
  ) async {
    await setUpApp(tester, 'session_revoked');

    await tester.runAsync(
      () => Future.wait([getIgnoringError('/connection/list'), getIgnoringError('/post/feed')]),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SessionExpiredDialog), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('login'), findsOneWidget);
    expect(types, hasLength(1));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('access_token'), isNull);
    expect(prefs.getString('refresh_token'), isNull);
  });

  testWidgets('an idle timeout on a shared() call site reaches onLogoutMessage as idleTimeout', (
    tester,
  ) async {
    await setUpApp(tester, 'session_idle_timeout');

    await tester.runAsync(() => getIgnoringError('/connection/list'));
    await tester.pumpAndSettle();

    expect(types, [RefreshErrorType.idleTimeout]);
  });

  testWidgets('an expired session removes what the account stored on the phone, nothing else', (
    tester,
  ) async {
    await setUpApp(tester, 'session_revoked');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('recent_searches', '["alice"]');
    await prefs.setString('recent_community_searches', '["chess club"]');
    await prefs.setString('pending_outgoing_requests', '["user-9"]');
    await prefs.setString('auth_capabilities', '{"canInvite":true}');
    await prefs.setString('theme_mode', 'dark');

    await tester.runAsync(() => getIgnoringError('/connection/list'));
    await tester.pumpAndSettle();

    expect(prefs.containsKey('recent_searches'), isFalse);
    expect(prefs.containsKey('recent_community_searches'), isFalse);
    expect(prefs.containsKey('pending_outgoing_requests'), isFalse);
    expect(prefs.containsKey('auth_capabilities'), isFalse);
    expect(prefs.getString('theme_mode'), 'dark');
  });
}
