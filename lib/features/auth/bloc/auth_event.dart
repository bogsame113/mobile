import 'package:equatable/equatable.dart';

abstract class AuthEvent extends Equatable {
  const AuthEvent();

  @override
  List<Object?> get props => [];
}

class AuthLoginEvent extends AuthEvent {
  final String email;
  final String password;

  const AuthLoginEvent({required this.email, required this.password});

  @override
  List<Object?> get props => [email, password];
}

class AuthLogoutEvent extends AuthEvent {}

class AuthCheckStatusEvent extends AuthEvent {}

/// Accepting the reactivation prompt shown after a deactivated-account login.
/// Carries the single-use token from the `409`; it lives only for the length of
/// this event and is never persisted.
class AuthReactivateRequested extends AuthEvent {
  final String reactivationToken;

  const AuthReactivateRequested({required this.reactivationToken});

  @override
  List<Object?> get props => [reactivationToken];
}
