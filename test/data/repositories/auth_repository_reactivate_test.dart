import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

DioException _dioError({
  int? statusCode,
  DioExceptionType type = DioExceptionType.badResponse,
  dynamic data,
  String path = '/auth/login',
}) {
  final requestOptions = RequestOptions(path: path);
  return DioException(
    requestOptions: requestOptions,
    type: type,
    response: statusCode == null
        ? null
        : Response(requestOptions: requestOptions, statusCode: statusCode, data: data),
  );
}

Response _response(String path, {int statusCode = 200, dynamic data, Map<String, List<String>>? headers}) {
  return Response(
    requestOptions: RequestOptions(path: path),
    statusCode: statusCode,
    data: data,
    headers: headers == null ? null : Headers.fromMap(headers),
  );
}

const _deactivated409 = {
  'detail': 'This account is deactivated. Reactivate it to carry on where you left off.',
  'code': 'account_deactivated',
  'reactivation_token': 'reactivate-me-123',
  'reactivation_token_expires_at': '2026-09-02T12:00:00Z',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockApiClient apiClient;
  late AuthRepository repository;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    apiClient = MockApiClient();
    repository = AuthRepository(apiClient: apiClient);
  });

  group('login() deactivated-account branch', () {
    test('throws AccountDeactivatedException carrying the reactivation token on 409 account_deactivated', () async {
      when(() => apiClient.post('/auth/login', data: any(named: 'data')))
          .thenThrow(_dioError(statusCode: 409, data: _deactivated409));

      await expectLater(
        repository.login('a@b.com', 'correct-password'),
        throwsA(
          isA<AccountDeactivatedException>()
              .having((e) => e.reactivationToken, 'reactivationToken', 'reactivate-me-123')
              .having((e) => e.statusCode, 'statusCode', 409),
        ),
      );
    });

    test('branches on the code, not the detail copy — an unknown 409 code is a generic AuthException', () async {
      when(() => apiClient.post('/auth/login', data: any(named: 'data'))).thenThrow(
        _dioError(statusCode: 409, data: {
          'detail': 'This account is deactivated. Reactivate it to carry on where you left off.',
          'code': 'something_else',
        }),
      );

      await expectLater(
        repository.login('a@b.com', 'correct-password'),
        throwsA(isA<AuthException>().having((e) => e is AccountDeactivatedException, 'is not deactivated', false)),
      );
    });

    test('a 409 with no reactivation token is not treated as a deactivated-account prompt', () async {
      when(() => apiClient.post('/auth/login', data: any(named: 'data'))).thenThrow(
        _dioError(statusCode: 409, data: {'code': 'account_deactivated'}),
      );

      await expectLater(
        repository.login('a@b.com', 'correct-password'),
        throwsA(isA<AuthException>().having((e) => e is AccountDeactivatedException, 'is not deactivated', false)),
      );
    });

    test('a wrong password on a deactivated account still surfaces the ordinary 401', () async {
      when(() => apiClient.post('/auth/login', data: any(named: 'data')))
          .thenThrow(_dioError(statusCode: 401, data: {'detail': 'Invalid credentials'}));

      await expectLater(
        repository.login('a@b.com', 'wrong-password'),
        throwsA(
          isA<AuthException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e is AccountDeactivatedException, 'is not deactivated', false),
        ),
      );
    });
  });

  group('reactivateAccount()', () {
    test('POSTs /auth/reactivate with the reactivation token and lands a session from cookies', () async {
      when(() => apiClient.post('/auth/reactivate', data: any(named: 'data'))).thenAnswer(
        (_) async => _response('/auth/reactivate', headers: {
          'set-cookie': ['access_token=aaa; Path=/', 'refresh_token=rrr; Path=/'],
        }),
      );

      final result = await repository.reactivateAccount('reactivate-me-123');

      expect(result, isTrue);
      verify(() => apiClient.post('/auth/reactivate', data: {'reactivation_token': 'reactivate-me-123'})).called(1);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('access_token'), 'aaa');
      expect(prefs.getString('refresh_token'), 'rrr');
    });

    test('lands a session from a JSON body when the server returns tokens inline', () async {
      when(() => apiClient.post('/auth/reactivate', data: any(named: 'data'))).thenAnswer(
        (_) async => _response('/auth/reactivate', data: {'access_token': 'json-a', 'refresh_token': 'json-r'}),
      );

      final result = await repository.reactivateAccount('reactivate-me-123');

      expect(result, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('access_token'), 'json-a');
    });

    test('never persists the reactivation token itself', () async {
      when(() => apiClient.post('/auth/reactivate', data: any(named: 'data'))).thenAnswer(
        (_) async => _response('/auth/reactivate', data: {'access_token': 'json-a'}),
      );

      await repository.reactivateAccount('reactivate-me-123');

      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        expect(prefs.get(key).toString(), isNot(contains('reactivate-me-123')));
      }
    });

    test('maps an expired / already-used token (401) to an AuthException with the status', () async {
      when(() => apiClient.post('/auth/reactivate', data: any(named: 'data')))
          .thenThrow(_dioError(statusCode: 401, path: '/auth/reactivate', data: {'detail': 'expired'}));

      await expectLater(
        repository.reactivateAccount('stale-token'),
        throwsA(isA<AuthException>().having((e) => e.statusCode, 'statusCode', 401)),
      );
    });

    test('maps an expired / already-used token (409) to an AuthException with the status', () async {
      when(() => apiClient.post('/auth/reactivate', data: any(named: 'data')))
          .thenThrow(_dioError(statusCode: 409, path: '/auth/reactivate', data: {'detail': 'used'}));

      await expectLater(
        repository.reactivateAccount('stale-token'),
        throwsA(isA<AuthException>().having((e) => e.statusCode, 'statusCode', 409)),
      );
    });

    test('maps a 5xx to a server-unavailable AuthException', () async {
      when(() => apiClient.post('/auth/reactivate', data: any(named: 'data')))
          .thenThrow(_dioError(statusCode: 503, path: '/auth/reactivate'));

      await expectLater(
        repository.reactivateAccount('a-token'),
        throwsA(isA<AuthException>().having((e) => e.statusCode, 'statusCode', 503)),
      );
    });

    test('maps a connection error to a network AuthException', () async {
      when(() => apiClient.post('/auth/reactivate', data: any(named: 'data')))
          .thenThrow(_dioError(type: DioExceptionType.connectionError, path: '/auth/reactivate'));

      await expectLater(
        repository.reactivateAccount('a-token'),
        throwsA(isA<AuthException>()),
      );
    });
  });
}
