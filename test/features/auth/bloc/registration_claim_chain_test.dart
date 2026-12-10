import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/repositories/registration_repository.dart';
import 'package:veryfyd/features/auth/bloc/registration_bloc.dart';
import 'package:veryfyd/features/auth/bloc/registration_event.dart';
import 'package:veryfyd/features/auth/bloc/registration_state.dart';

class _MockApiClient extends Mock implements ApiClient {}

const _claimRejectedMessage =
    'Your email verification has expired or was already used. Please verify your email again.';

/// Real bloc over the real repository: only the HTTP client is mocked, so a
/// regression in the repository's mapping reaches the bloc state under test.
void main() {
  late _MockApiClient api;

  setUp(() {
    api = _MockApiClient();
  });

  const submit = RegistrationSubmitEvent(
    firstName: 'John',
    lastName: 'Doe',
    birthDate: '1990-05-15T00:00:00.000',
    gender: 'Male',
    email: 'john@example.com',
    password: 'Password123!',
    termsAccepted: true,
    termsVersion: '1.0',
    privacyVersion: '1.0',
    inviteToken: 'CODE0',
    claimToken: 'ct-1',
  );

  blocTest<RegistrationBloc, RegistrationState>(
    'a 400 Invalid email claim token ends as a claimRejected error with the friendly text',
    build: () {
      when(() => api.post('/auth/register', data: any(named: 'data'))).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/auth/register'),
          response: Response(
            requestOptions: RequestOptions(path: '/auth/register'),
            statusCode: 400,
            data: {'detail': 'Invalid email claim token'},
          ),
          type: DioExceptionType.badResponse,
        ),
      );
      return RegistrationBloc(registrationRepository: RegistrationRepository(apiClient: api));
    },
    act: (bloc) => bloc.add(submit),
    expect:
        () => [
          isA<RegistrationLoadingState>(),
          isA<RegistrationErrorState>()
              .having((s) => s.claimRejected, 'claimRejected', true)
              .having((s) => s.message, 'message', _claimRejectedMessage),
        ],
    verify: (bloc) {
      final error = bloc.state as RegistrationErrorState;
      expect(error.message, isNot(contains('Invalid email claim token')));
      final body =
          verify(() => api.post('/auth/register', data: captureAny(named: 'data'))).captured.single
              as Map<String, dynamic>;
      expect(body['claim_token'], 'ct-1');
    },
  );

  blocTest<RegistrationBloc, RegistrationState>(
    'other server errors are not marked claimRejected',
    build: () {
      when(() => api.post('/auth/register', data: any(named: 'data'))).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/auth/register'),
          response: Response(
            requestOptions: RequestOptions(path: '/auth/register'),
            statusCode: 400,
            data: {'detail': 'Email already registered'},
          ),
          type: DioExceptionType.badResponse,
        ),
      );
      return RegistrationBloc(registrationRepository: RegistrationRepository(apiClient: api));
    },
    act: (bloc) => bloc.add(submit),
    expect:
        () => [
          isA<RegistrationLoadingState>(),
          isA<RegistrationErrorState>()
              .having((s) => s.claimRejected, 'claimRejected', false)
              .having(
                (s) => s.message,
                'message',
                'This email is already registered. Please sign in or use another email address.',
              ),
        ],
  );
}
