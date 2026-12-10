import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/repositories/registration_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

DioException _dio(int status, Object? body) => DioException(
  requestOptions: RequestOptions(path: '/auth/register'),
  response: Response(
    requestOptions: RequestOptions(path: '/auth/register'),
    statusCode: status,
    data: body,
  ),
  type: DioExceptionType.badResponse,
);

void main() {
  late _MockApiClient api;
  late RegistrationRepository repository;

  setUp(() {
    api = _MockApiClient();
    repository = RegistrationRepository(apiClient: api);
  });

  Future<bool> register({String? claimToken = 'ct-1'}) => repository.register(
    firstName: 'John',
    lastName: 'Doe',
    birthdate: '1990-05-15T00:00:00.000',
    gender: 'Male',
    email: 'john@example.com',
    password: 'Password123!',
    termsAccepted: true,
    termsVersion: '1.0',
    privacyVersion: '1.0',
    inviteToken: 'CODE0',
    claimToken: claimToken,
  );

  Future<Object?> registerError({String? claimToken = 'ct-1'}) async {
    try {
      await register(claimToken: claimToken);
    } catch (e) {
      return e;
    }
    return null;
  }

  void stubFailure(DioException error) {
    when(() => api.post('/auth/register', data: any(named: 'data'))).thenThrow(error);
  }

  group('claim token in the request body', () {
    test('sends claim_token to POST /auth/register', () async {
      when(() => api.post('/auth/register', data: any(named: 'data'))).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: '/auth/register'),
          statusCode: 200,
        ),
      );

      expect(await register(claimToken: 'ct-1'), isTrue);

      final body =
          verify(() => api.post('/auth/register', data: captureAny(named: 'data'))).captured.single
              as Map<String, dynamic>;
      expect(body['claim_token'], 'ct-1');
      expect(body['email'], 'john@example.com');
    });

    test('omits claim_token when there is no token', () async {
      when(() => api.post('/auth/register', data: any(named: 'data'))).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: '/auth/register'),
          statusCode: 200,
        ),
      );

      await register(claimToken: null);

      final body =
          verify(() => api.post('/auth/register', data: captureAny(named: 'data'))).captured.single
              as Map<String, dynamic>;
      expect(body.containsKey('claim_token'), isFalse);
    });
  });

  group('claim rejection', () {
    test('400 Invalid email claim token becomes the typed exception', () async {
      stubFailure(_dio(400, {'detail': 'Invalid email claim token'}));

      expect(await registerError(), isA<RegistrationClaimRejectedException>());
    });

    test('the match ignores case and surrounding spaces', () async {
      stubFailure(_dio(400, {'detail': '  invalid EMAIL claim token '}));

      expect(await registerError(), isA<RegistrationClaimRejectedException>());
    });

    test('a JSON string body is decoded before the match', () async {
      stubFailure(_dio(400, '{"detail":"Invalid email claim token"}'));

      expect(await registerError(), isA<RegistrationClaimRejectedException>());
    });

    test('a variant with a trailing dot does not match', () async {
      stubFailure(_dio(400, {'detail': 'Invalid email claim token.'}));

      final error = await registerError();
      expect(error, isNot(isA<RegistrationClaimRejectedException>()));
      expect(error, 'Invalid email claim token.');
    });

    test('a longer message that merely contains the phrase does not match', () async {
      stubFailure(_dio(400, {'detail': 'Invalid email claim token for this address'}));

      expect(await registerError(), isNot(isA<RegistrationClaimRejectedException>()));
    });

    test('the typed exception never carries the server text', () {
      expect(const RegistrationClaimRejectedException().toString(), isNot(contains('claim token')));
    });
  });

  group('other errors keep their mapping', () {
    test('Email already registered keeps the friendly message', () async {
      stubFailure(_dio(400, {'detail': 'Email already registered'}));

      expect(
        await registerError(),
        'This email is already registered. Please sign in or use another email address.',
      );
    });

    test('a 409 invite error is passed through as text, not as a claim rejection', () async {
      stubFailure(_dio(409, {'detail': 'Invitation code is no longer valid'}));

      expect(await registerError(), 'Invitation code is no longer valid');
    });

    test('a validation list takes the first msg', () async {
      stubFailure(
        _dio(422, {
          'detail': [
            {'msg': 'Password too weak'},
          ],
        }),
      );

      expect(await registerError(), 'Password too weak');
    });

    test('a plain text body is used as is', () async {
      stubFailure(_dio(502, 'Bad gateway'));

      expect(await registerError(), 'Bad gateway');
    });

    test('no response falls back to the connection message', () async {
      stubFailure(
        DioException(
          requestOptions: RequestOptions(path: '/auth/register'),
          type: DioExceptionType.connectionError,
        ),
      );

      expect(
        await registerError(),
        'No Internet Connection. Please check your connection and try again.',
      );
    });
  });
}
