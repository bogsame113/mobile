import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/email_verification_repository.dart';
import 'email_verification_event.dart';
import 'email_verification_state.dart';

class EmailVerificationBloc extends Bloc<EmailVerificationEvent, EmailVerificationState> {
  final EmailVerificationRepository _repository;

  EmailVerificationBloc({required EmailVerificationRepository repository})
      : _repository = repository,
        super(EmailVerificationInitialState()) {
    on<EmailOtpRequested>(_onRequested);
    on<EmailOtpSubmitted>(_onSubmitted);
    on<EmailOtpResent>(_onResent);
    on<EmailVerificationReset>(_onReset);
  }

  Future<void> _onRequested(
    EmailOtpRequested event,
    Emitter<EmailVerificationState> emit,
  ) async {
    emit(EmailVerificationLoadingState());
    try {
      final response = await _repository.requestRegistrationOtp(event.emailAddress);
      emit(
        EmailOtpSentState(
          emailAddress: response.emailAddress,
          expiresAt: response.expiresAt,
          attemptCount: response.attemptCount,
          resendCount: response.resendCount,
          message: response.message,
        ),
      );
    } on EmailVerificationRepositoryException catch (e) {
      emit(EmailVerificationErrorState(message: e.message, statusCode: e.statusCode));
    } catch (e) {
      emit(EmailVerificationErrorState(message: e.toString()));
    }
  }

  Future<void> _onSubmitted(
    EmailOtpSubmitted event,
    Emitter<EmailVerificationState> emit,
  ) async {
    emit(EmailVerificationLoadingState());
    try {
      final response = await _repository.claimRegistrationOtp(
        emailAddress: event.emailAddress,
        otp: event.otp,
      );
      emit(
        EmailOtpClaimSuccessState(
          emailAddress: response.emailAddress,
          claimToken: response.claimToken,
          expiresAt: response.expiresAt,
          message: response.message,
        ),
      );
    } on EmailVerificationRepositoryException catch (e) {
      emit(EmailVerificationErrorState(message: e.message, statusCode: e.statusCode));
    } catch (e) {
      emit(EmailVerificationErrorState(message: e.toString()));
    }
  }

  Future<void> _onResent(
    EmailOtpResent event,
    Emitter<EmailVerificationState> emit,
  ) async {
    emit(EmailVerificationLoadingState());
    try {
      final response = await _repository.resendRegistrationOtp(event.emailAddress);
      emit(
        EmailOtpSentState(
          emailAddress: response.emailAddress,
          expiresAt: response.expiresAt,
          attemptCount: response.attemptCount,
          resendCount: response.resendCount,
          message: response.message,
        ),
      );
    } on EmailVerificationRepositoryException catch (e) {
      emit(EmailVerificationErrorState(message: e.message, statusCode: e.statusCode));
    } catch (e) {
      emit(EmailVerificationErrorState(message: e.toString()));
    }
  }

  void _onReset(EmailVerificationReset event, Emitter<EmailVerificationState> emit) {
    emit(EmailVerificationInitialState());
  }
}
