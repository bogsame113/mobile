import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/repositories/email_verification_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  late MockApiClient apiClient;
  late EmailVerificationRepository repository;

  setUp(() {
    apiClient = MockApiClient();
    repository = EmailVerificationRepository(apiClient: apiClient);
  });

  test('requestRegistrationOtp posts the registration payload', () async {
    when(
      () => apiClient.post(
        '/auth/email-otp/request',
        data: {
          'email_address': 'new.user@example.com',
          'purpose': 'registration',
        },
      ),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(path: '/auth/email-otp/request'),
        statusCode: 200,
        data: {
          'email_address': 'new.user@example.com',
          'purpose': 'registration',
          'claim_status': 'PENDING',
          'expires_at': '2026-06-30T12:34:56.000Z',
          'attempt_count': 0,
          'resend_count': 0,
          'message': 'OTP sent successfully',
        },
      ),
    );

    final response = await repository.requestRegistrationOtp('new.user@example.com');

    expect(response.emailAddress, 'new.user@example.com');
    expect(response.purpose, 'registration');
    expect(response.claimStatus, 'PENDING');
    verify(
      () => apiClient.post(
        '/auth/email-otp/request',
        data: {
          'email_address': 'new.user@example.com',
          'purpose': 'registration',
        },
      ),
    ).called(1);
  });

  test('claimRegistrationOtp posts the otp and parses the claim token', () async {
    when(
      () => apiClient.post(
        '/auth/email-otp/claim',
        data: {
          'email_address': 'new.user@example.com',
          'otp': '123456',
          'purpose': 'registration',
        },
      ),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(path: '/auth/email-otp/claim'),
        statusCode: 200,
        data: {
          'email_address': 'new.user@example.com',
          'purpose': 'registration',
          'claim_status': 'CLAIMED',
          'claim_token': 'claim-token-123',
          'expires_at': '2026-06-30T12:34:56.000Z',
          'message': 'OTP claimed successfully',
        },
      ),
    );

    final response = await repository.claimRegistrationOtp(
      emailAddress: 'new.user@example.com',
      otp: '123456',
    );

    expect(response.claimToken, 'claim-token-123');
    expect(response.claimStatus, 'CLAIMED');
    verify(
      () => apiClient.post(
        '/auth/email-otp/claim',
        data: {
          'email_address': 'new.user@example.com',
          'otp': '123456',
          'purpose': 'registration',
        },
      ),
    ).called(1);
  });

  test('resendRegistrationOtp posts the registration payload again', () async {
    when(
      () => apiClient.post(
        '/auth/email-otp/resend',
        data: {
          'email_address': 'new.user@example.com',
          'purpose': 'registration',
        },
      ),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(path: '/auth/email-otp/resend'),
        statusCode: 200,
        data: {
          'email_address': 'new.user@example.com',
          'purpose': 'registration',
          'claim_status': 'PENDING',
          'expires_at': '2026-06-30T13:34:56.000Z',
          'attempt_count': 0,
          'resend_count': 1,
          'message': 'OTP resent successfully',
        },
      ),
    );

    final response = await repository.resendRegistrationOtp('new.user@example.com');

    expect(response.resendCount, 1);
    verify(
      () => apiClient.post(
        '/auth/email-otp/resend',
        data: {
          'email_address': 'new.user@example.com',
          'purpose': 'registration',
        },
      ),
    ).called(1);
  });
}
