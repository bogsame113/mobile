import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/auth/services/signup_invite_coordinator.dart';

void main() {
  group('SignupInviteCoordinator', () {
    late List<String> opened;
    late SignupInviteCoordinator coordinator;

    setUp(() {
      opened = <String>[];
      coordinator = SignupInviteCoordinator(openRegister: opened.add);
    });

    test('logged-out incoming code opens Register immediately', () {
      coordinator.handleIncomingCode('CODE', AuthUnauthenticatedState());

      expect(opened, ['CODE']);
    });

    test('code arriving on a login-error screen also opens Register', () {
      coordinator.handleIncomingCode('CODE', const AuthErrorState(message: 'x'));

      expect(opened, ['CODE']);
    });

    test('logged-in bloc state but no stored session (session expired) opens Register', () {
      coordinator.handleIncomingCode(
        'CODE',
        const AuthAuthenticatedState(),
        hasStoredSession: false,
      );

      expect(opened, ['CODE']);
    });

    test('logged-in incoming code is ignored', () {
      coordinator.handleIncomingCode('CODE', const AuthAuthenticatedState());
      coordinator.onAuthStateChanged(AuthUnauthenticatedState());

      expect(opened, isEmpty);
    });

    test('code arriving before auth resolves is deferred, then opens on logged-out', () {
      coordinator.handleIncomingCode('CODE', AuthInitialState());
      coordinator.onAuthStateChanged(AuthLoadingState());
      expect(opened, isEmpty);

      coordinator.onAuthStateChanged(AuthUnauthenticatedState());
      expect(opened, ['CODE']);
    });

    test('deferred code is dropped when auth resolves to logged-in', () {
      coordinator.handleIncomingCode('CODE', AuthLoadingState());
      coordinator.onAuthStateChanged(const AuthAuthenticatedState());
      coordinator.onAuthStateChanged(AuthUnauthenticatedState());

      expect(opened, isEmpty);
    });

    test('deferred code is dropped when a login attempt ends in an error/prompt', () {
      // Opening Register here would sit under LoginPage's error/reactivation
      // dialog, so the deferred code is discarded instead.
      for (final outcome in <AuthState>[
        const AuthErrorState(message: 'x'),
        const AuthAccountDeactivatedState(reactivationToken: 't', message: 'm'),
        const AuthReactivationFailedState(message: 'm'),
      ]) {
        coordinator.handleIncomingCode('CODE', AuthLoadingState());
        coordinator.onAuthStateChanged(outcome);
        coordinator.onAuthStateChanged(AuthUnauthenticatedState());
      }

      expect(opened, isEmpty);
    });

    test('deferred code opens only once across repeated auth transitions', () {
      coordinator.handleIncomingCode('CODE', AuthInitialState());
      coordinator.onAuthStateChanged(AuthUnauthenticatedState());
      coordinator.onAuthStateChanged(AuthUnauthenticatedState());

      expect(opened, ['CODE']);
    });

    test('newest deferred code wins', () {
      coordinator.handleIncomingCode('OLD', AuthInitialState());
      coordinator.handleIncomingCode('NEW', AuthInitialState());
      coordinator.onAuthStateChanged(AuthUnauthenticatedState());

      expect(opened, ['NEW']);
    });

    test('auth transitions with nothing pending are a no-op', () {
      coordinator.onAuthStateChanged(AuthUnauthenticatedState());

      expect(opened, isEmpty);
    });
  });
}
