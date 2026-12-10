import 'package:equatable/equatable.dart';
import 'package:veryfyd/data/models/auth_models.dart';

abstract class AuthState extends Equatable {
  const AuthState();

  @override
  List<Object?> get props => [];
}

class AuthInitialState extends AuthState {}

class AuthLoadingState extends AuthState {}

class AuthAuthenticatedState extends AuthState {
  final AuthCapabilities capabilities;
  final int userLevel;

  const AuthAuthenticatedState({
    this.capabilities = const AuthCapabilities(),
    this.userLevel = 1,
  });

  bool get isMinor => userLevel == 0;

  @override
  List<Object?> get props => [capabilities, userLevel];
}

class AuthUnauthenticatedState extends AuthState {}

/// Correct credentials on a deactivated account. Holds the single-use
/// [reactivationToken] in memory so the login screen can offer the way back;
/// nothing here is written to storage.
class AuthAccountDeactivatedState extends AuthState {
  final String reactivationToken;
  final String message;

  const AuthAccountDeactivatedState({
    required this.reactivationToken,
    required this.message,
  });

  @override
  List<Object?> get props => [reactivationToken, message];
}

/// Reactivation could not complete — most often an expired or already-used
/// token. The UI surfaces [message] and routes the user back to login to get a
/// fresh token rather than leaving a stuck dialog.
class AuthReactivationFailedState extends AuthState {
  final String message;

  const AuthReactivationFailedState({required this.message});

  @override
  List<Object?> get props => [message];
}

class AuthErrorState extends AuthState {
  final String message;
  final int? statusCode;

  const AuthErrorState({required this.message, this.statusCode});

  @override
  List<Object?> get props => [message, statusCode];
}
