import 'package:equatable/equatable.dart';

abstract class RegistrationState extends Equatable {
  const RegistrationState();

  @override
  List<Object?> get props => [];
}

class RegistrationInitialState extends RegistrationState {}

class RegistrationLoadingState extends RegistrationState {}

class RegistrationSuccessState extends RegistrationState {
  final String message;

  const RegistrationSuccessState({this.message = 'Registration successful'});

  @override
  List<Object?> get props => [message];
}

class RegistrationErrorState extends RegistrationState {
  final String message;

  /// The server refused the email claim token: the user must verify the email again.
  final bool claimRejected;

  const RegistrationErrorState({required this.message, this.claimRejected = false});

  @override
  List<Object?> get props => [message, claimRejected];
}
