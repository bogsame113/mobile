import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

DioException _dioError({int? statusCode, DioExceptionType type = DioExceptionType.badResponse, dynamic data}) {
  final requestOptions = RequestOptions(path: '/auth/me/deactivate');
  return DioException(
    requestOptions: requestOptions,
    type: type,
    response: statusCode == null
        ? null
        : Response(requestOptions: requestOptions, statusCode: statusCode, data: data),
  );
}

void main() {
  late MockApiClient apiClient;
  late AuthRepository repository;

  setUp(() {
    apiClient = MockApiClient();
    repository = AuthRepository(apiClient: apiClient);
  });

  test('deactivateAccount POSTs /auth/me/deactivate with no body and no password', () async {
    when(() => apiClient.post('/auth/me/deactivate')).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(path: '/auth/me/deactivate'),
        statusCode: 200,
        data: {'status': 'success', 'message': 'Your account is deactivated.'},
      ),
    );

    await repository.deactivateAccount();

    verify(() => apiClient.post('/auth/me/deactivate')).called(1);
    // No password/body variant is ever posted.
    verifyNever(() => apiClient.post('/auth/me/deactivate', data: any(named: 'data')));
  });

  test('deactivateAccount maps a 404 (pilot flag off) to a 404 AuthException', () async {
    when(() => apiClient.post('/auth/me/deactivate'))
        .thenThrow(_dioError(statusCode: 404, data: {'detail': 'Not Found'}));

    await expectLater(
      repository.deactivateAccount(),
      throwsA(isA<AuthException>().having((e) => e.statusCode, 'statusCode', 404)),
    );
  });

  test('deactivateAccount maps a 5xx to a server-unavailable AuthException', () async {
    when(() => apiClient.post('/auth/me/deactivate'))
        .thenThrow(_dioError(statusCode: 503));

    await expectLater(
      repository.deactivateAccount(),
      throwsA(isA<AuthException>().having((e) => e.statusCode, 'statusCode', 503)),
    );
  });

  test('deactivateAccount maps a connection error to a network AuthException (account untouched)', () async {
    when(() => apiClient.post('/auth/me/deactivate'))
        .thenThrow(_dioError(type: DioExceptionType.connectionError));

    await expectLater(
      repository.deactivateAccount(),
      throwsA(isA<AuthException>()),
    );
  });

  test('deactivateAccount maps a timeout to an AuthException', () async {
    when(() => apiClient.post('/auth/me/deactivate'))
        .thenThrow(_dioError(type: DioExceptionType.receiveTimeout));

    await expectLater(
      repository.deactivateAccount(),
      throwsA(isA<AuthException>()),
    );
  });
}
