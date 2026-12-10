import 'package:equatable/equatable.dart';

abstract class EmailVerificationEvent extends Equatable {
  const EmailVerificationEvent();

  @override
  List<Object?> get props => [];
}

class EmailOtpRequested extends EmailVerificationEvent {
  final String emailAddress;

  const EmailOtpRequested({required this.emailAddress});

  @override
  List<Object?> get props => [emailAddress];
}

class EmailOtpSubmitted extends EmailVerificationEvent {
  final String emailAddress;
  final String otp;

  const EmailOtpSubmitted({required this.emailAddress, required this.otp});

  @override
  List<Object?> get props => [emailAddress, otp];
}

class EmailOtpResent extends EmailVerificationEvent {
  final String emailAddress;

  const EmailOtpResent({required this.emailAddress});

  @override
  List<Object?> get props => [emailAddress];
}

class EmailVerificationReset extends EmailVerificationEvent {
  const EmailVerificationReset();
}
