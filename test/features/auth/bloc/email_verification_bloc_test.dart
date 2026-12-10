import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/data/models/email_verification_models.dart';
import 'package:veryfyd/data/repositories/email_verification_repository.dart';
import 'package:veryfyd/features/auth/bloc/email_verification_bloc.dart';
import 'package:veryfyd/features/auth/bloc/email_verification_event.dart';
import 'package:veryfyd/features/auth/bloc/email_verification_state.dart';

class MockEmailVerificationRepository extends Mock implements EmailVerificationRepository {}

void main() {
  late MockEmailVerificationRepository repository;

  setUp(() {
    repository = MockEmailVerificationRepository();
  });

  blocTest<EmailVerificationBloc, EmailVerificationState>(
    'requesting an OTP emits loading then sent state',
    build: () {
      when(
        () => repository.requestRegistrationOtp('new.user@example.com'),
      ).thenAnswer(
        (_) async => EmailOtpRequestResponse(
          emailAddress: 'new.user@example.com',
          purpose: EmailOtpPurpose.registration,
          claimStatus: 'PENDING',
          expiresAt: DateTime(2026, 6, 30, 12, 34, 56),
          attemptCount: 0,
          resendCount: 0,
          message: 'OTP sent successfully',
        ),
      );
      return EmailVerificationBloc(repository: repository);
    },
    act: (bloc) => bloc.add(const EmailOtpRequested(emailAddress: 'new.user@example.com')),
    expect:
        () => [
          isA<EmailVerificationLoadingState>(),
          isA<EmailOtpSentState>()
              .having((state) => state.emailAddress, 'emailAddress', 'new.user@example.com')
              .having((state) => state.resendCount, 'resendCount', 0),
        ],
  );

  blocTest<EmailVerificationBloc, EmailVerificationState>(
    'claiming an OTP emits loading then claim success state',
    build: () {
      when(
        () => repository.claimRegistrationOtp(
          emailAddress: 'new.user@example.com',
          otp: '123456',
        ),
      ).thenAnswer(
        (_) async => EmailOtpClaimResponse(
          emailAddress: 'new.user@example.com',
          purpose: EmailOtpPurpose.registration,
          claimStatus: 'CLAIMED',
          claimToken: 'claim-token-123',
          expiresAt: DateTime(2026, 6, 30, 12, 34, 56),
          message: 'OTP claimed successfully',
        ),
      );
      return EmailVerificationBloc(repository: repository);
    },
    act:
        (bloc) => bloc.add(
          const EmailOtpSubmitted(emailAddress: 'new.user@example.com', otp: '123456'),
        ),
    expect:
        () => [
          isA<EmailVerificationLoadingState>(),
          isA<EmailOtpClaimSuccessState>()
              .having((state) => state.claimToken, 'claimToken', 'claim-token-123'),
        ],
  );

  blocTest<EmailVerificationBloc, EmailVerificationState>(
    'resending an OTP emits loading then sent state',
    build: () {
      when(
        () => repository.resendRegistrationOtp('new.user@example.com'),
      ).thenAnswer(
        (_) async => EmailOtpRequestResponse(
          emailAddress: 'new.user@example.com',
          purpose: EmailOtpPurpose.registration,
          claimStatus: 'PENDING',
          expiresAt: DateTime(2026, 6, 30, 13, 34, 56),
          attemptCount: 0,
          resendCount: 1,
          message: 'OTP resent successfully',
        ),
      );
      return EmailVerificationBloc(repository: repository);
    },
    act: (bloc) => bloc.add(const EmailOtpResent(emailAddress: 'new.user@example.com')),
    expect:
        () => [
          isA<EmailVerificationLoadingState>(),
          isA<EmailOtpSentState>().having((state) => state.resendCount, 'resendCount', 1),
        ],
  );

  blocTest<EmailVerificationBloc, EmailVerificationState>(
    'request failures emit an error state',
    build: () {
      when(
        () => repository.requestRegistrationOtp('bad@example.com'),
      ).thenThrow(
        const EmailVerificationRepositoryException('Email already registered', statusCode: 400),
      );
      return EmailVerificationBloc(repository: repository);
    },
    act: (bloc) => bloc.add(const EmailOtpRequested(emailAddress: 'bad@example.com')),
    expect:
        () => [
          isA<EmailVerificationLoadingState>(),
          isA<EmailVerificationErrorState>()
              .having((state) => state.message, 'message', 'Email already registered')
              .having((state) => state.statusCode, 'statusCode', 400),
        ],
  );
}
