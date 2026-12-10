import 'package:equatable/equatable.dart';

abstract class EmailVerificationState extends Equatable {
  const EmailVerificationState();

  @override
  List<Object?> get props => [];
}

class EmailVerificationInitialState extends EmailVerificationState {}

class EmailVerificationLoadingState extends EmailVerificationState {}

class EmailOtpSentState extends EmailVerificationState {
  final String emailAddress;
  final DateTime expiresAt;
  final int attemptCount;
  final int resendCount;
  final String message;

  const EmailOtpSentState({
    required this.emailAddress,
    required this.expiresAt,
    required this.attemptCount,
    required this.resendCount,
    required this.message,
  });

  @override
  List<Object?> get props => [emailAddress, expiresAt, attemptCount, resendCount, message];
}

class EmailOtpClaimSuccessState extends EmailVerificationState {
  final String emailAddress;
  final String claimToken;
  final DateTime expiresAt;
  final String message;

  const EmailOtpClaimSuccessState({
    required this.emailAddress,
    required this.claimToken,
    required this.expiresAt,
    required this.message,
  });

  @override
  List<Object?> get props => [emailAddress, claimToken, expiresAt, message];
}

class EmailVerificationErrorState extends EmailVerificationState {
  final String message;
  final int? statusCode;

  const EmailVerificationErrorState({required this.message, this.statusCode});

  @override
  List<Object?> get props => [message, statusCode];
}
