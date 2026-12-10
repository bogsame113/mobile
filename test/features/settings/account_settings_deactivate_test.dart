import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/settings/pages/account_settings_page.dart';

class MockApiClient extends Mock implements ApiClient {}

Response _ok(String path, [Map<String, dynamic>? data]) => Response(
  requestOptions: RequestOptions(path: path),
  statusCode: 200,
  data: data ?? {'status': 'success', 'message': 'ok'},
);

DioException _dio(String path, int statusCode) {
  final options = RequestOptions(path: path);
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(requestOptions: options, statusCode: statusCode, data: {'detail': 'Not Found'}),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final getIt = GetIt.instance;
  late MockApiClient apiClient;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'access_token': 'a-token',
      'refresh_token': 'r-token',
      'auth_capabilities': '{}',
    });
    apiClient = MockApiClient();
    if (getIt.isRegistered<ApiClient>()) {
      getIt.unregister<ApiClient>();
    }
    getIt.registerSingleton<ApiClient>(apiClient);
    // Logout (the shared path re-used after a successful deactivate) posts here.
    when(() => apiClient.post('/auth/logout')).thenAnswer((_) async => _ok('/auth/logout'));
  });

  tearDown(() {
    if (getIt.isRegistered<ApiClient>()) {
      getIt.unregister<ApiClient>();
    }
  });

  Future<void> pumpSettings(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeService>.value(value: ThemeService.instance),
          BlocProvider<AuthBloc>(create: (_) => AuthBloc(authRepository: AuthRepository())),
        ],
        child: MaterialApp(
          routes: {'/login': (_) => const Scaffold(body: Text('LOGIN'))},
          home: const AccountSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> confirmDeactivate(WidgetTester tester) async {
    await tester.tap(find.text('Deactivate account')); // the settings row
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deactivate')); // first dialog confirm
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deactivate')); // second dialog confirm
    await tester.pumpAndSettle();
  }

  testWidgets('shows one reversible deactivate action, distinct from permanent delete', (tester) async {
    await pumpSettings(tester);

    // Exactly one reversible "deactivate" row, and a separate permanent delete row.
    expect(find.text('Deactivate account'), findsOneWidget);
    expect(find.text('Delete account'), findsOneWidget);
    expect(find.textContaining('reactivate'), findsOneWidget); // deactivate copy
    expect(find.textContaining("can't be undone"), findsOneWidget); // delete copy
  });

  testWidgets('confirming deactivate calls POST /auth/me/deactivate once, with no password field', (tester) async {
    when(() => apiClient.post('/auth/me/deactivate'))
        .thenAnswer((_) async => _ok('/auth/me/deactivate'));

    await pumpSettings(tester);

    await tester.tap(find.text('Deactivate account'));
    await tester.pumpAndSettle();
    // No password is ever collected on the way to deactivating.
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Deactivate'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Deactivate'));
    await tester.pumpAndSettle();

    verify(() => apiClient.post('/auth/me/deactivate')).called(1);
    verifyNever(() => apiClient.post('/auth/me/deactivate', data: any(named: 'data')));
  });

  testWidgets('on success the user is logged out and returned to /login', (tester) async {
    when(() => apiClient.post('/auth/me/deactivate'))
        .thenAnswer((_) async => _ok('/auth/me/deactivate'));

    await pumpSettings(tester);
    await confirmDeactivate(tester);

    expect(find.text('LOGIN'), findsOneWidget);
    // The shared logout path ran (clears local tokens + capabilities).
    verify(() => apiClient.post('/auth/logout')).called(1);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('access_token'), isNull);
    expect(prefs.getString('auth_capabilities'), isNull);
  });

  testWidgets('a 404 (flag off) shows an unavailable message and leaves the user signed in', (tester) async {
    when(() => apiClient.post('/auth/me/deactivate')).thenThrow(_dio('/auth/me/deactivate', 404));

    await pumpSettings(tester);
    await confirmDeactivate(tester);

    // Still on the settings page — not bounced to login, not logged out.
    expect(find.text('LOGIN'), findsNothing);
    expect(find.text('Deactivate account'), findsOneWidget);
    expect(find.textContaining("isn't available yet"), findsOneWidget);
    verifyNever(() => apiClient.post('/auth/logout'));
  });

  testWidgets('a 5xx leaves the user signed in with a try-again message', (tester) async {
    when(() => apiClient.post('/auth/me/deactivate')).thenThrow(_dio('/auth/me/deactivate', 503));

    await pumpSettings(tester);
    await confirmDeactivate(tester);

    expect(find.text('LOGIN'), findsNothing);
    expect(find.text('Deactivate account'), findsOneWidget);
    expect(find.textContaining('Please try again'), findsOneWidget);
    verifyNever(() => apiClient.post('/auth/logout'));
  });
}
