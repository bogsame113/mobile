import 'package:equatable/equatable.dart';

abstract class RegistrationEvent extends Equatable {
  const RegistrationEvent();

  @override
  List<Object?> get props => [];
}

class RegistrationSubmitEvent extends RegistrationEvent {
  final String firstName;
  final String lastName;
  final String birthDate;
  final String gender;
  final String email;
  final String password;
  final bool termsAccepted;
  final String termsVersion;
  final String privacyVersion;
  final String inviteToken;
  final String? claimToken;

  const RegistrationSubmitEvent({
    required this.firstName,
    required this.lastName,
    required this.birthDate,
    required this.gender,
    required this.email,
    required this.password,
    required this.termsAccepted,
    required this.termsVersion,
    required this.privacyVersion,
    required this.inviteToken,
    required this.claimToken,
  });

  @override
  List<Object?> get props => [
    firstName,
    lastName,
    birthDate,
    gender,
    email,
    password,
    termsAccepted,
    termsVersion,
    privacyVersion,
    inviteToken,
    claimToken,
  ];
}

class RegistrationResetEvent extends RegistrationEvent {}
