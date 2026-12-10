import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/data/models/auth_models.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/connection/blocked_users_store.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  late MockAuthRepository mockRepository;

  setUp(() {
    mockRepository = MockAuthRepository();
  });

  group('AuthBloc AuthCheckStatusEvent (cold start / app reopen)', () {
    blocTest<AuthBloc, AuthState>(
      'stays authenticated on a transient (non-401) validation failure when a session is stored',
      build: () {
        // A timeout / offline / 5xx while validating on resume. The server did
        // NOT reject the token, so a returning user must not be bounced to login.
        when(
          () => mockRepository.validateStoredToken(),
        ).thenAnswer((_) async => throw AuthException('Connection timeout. Please try again.'));
        when(
          () => mockRepository.getStoredCapabilities(),
        ).thenAnswer((_) async => const AuthCapabilities(canCreatePosts: true));
        return AuthBloc(authRepository: mockRepository);
      },
      act: (bloc) => bloc.add(AuthCheckStatusEvent()),
      expect: () => [isA<AuthLoadingState>(), isA<AuthAuthenticatedState>()],
      verify: (_) {
        verify(() => mockRepository.getStoredCapabilities()).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'logs out when validation fails with 401 (session genuinely rejected)',
      build: () {
        when(() => mockRepository.validateStoredToken()).thenAnswer(
          (_) async =>
              throw AuthException('Session expired. Please log in again.', statusCode: 401),
        );
        return AuthBloc(authRepository: mockRepository);
      },
      act: (bloc) => bloc.add(AuthCheckStatusEvent()),
      expect: () => [isA<AuthLoadingState>(), isA<AuthUnauthenticatedState>()],
    );

    blocTest<AuthBloc, AuthState>(
      'is unauthenticated when no token is stored',
      build: () {
        when(() => mockRepository.validateStoredToken()).thenAnswer((_) async => null);
        return AuthBloc(authRepository: mockRepository);
      },
      act: (bloc) => bloc.add(AuthCheckStatusEvent()),
      expect: () => [isA<AuthLoadingState>(), isA<AuthUnauthenticatedState>()],
    );

    blocTest<AuthBloc, AuthState>(
      'is authenticated when the stored token validates',
      build: () {
        when(() => mockRepository.validateStoredToken()).thenAnswer(
          (_) async => const TokenValidationResponse(
            isValid: true,
            capabilities: AuthCapabilities(canCreatePosts: true),
            rawData: <String, dynamic>{},
          ),
        );
        return AuthBloc(authRepository: mockRepository);
      },
      act: (bloc) => bloc.add(AuthCheckStatusEvent()),
      expect: () => [isA<AuthLoadingState>(), isA<AuthAuthenticatedState>()],
    );
  });

  group('AuthBloc reactivation (deactivated-account login)', () {
    blocTest<AuthBloc, AuthState>(
      'login on a deactivated account emits AuthAccountDeactivatedState carrying the token',
      build: () {
        when(() => mockRepository.login('a@b.com', 'correct')).thenThrow(
          AccountDeactivatedException(
            'This account is deactivated. Reactivate it to carry on where you left off.',
            reactivationToken: 'tok-123',
          ),
        );
        return AuthBloc(authRepository: mockRepository);
      },
      act: (bloc) => bloc.add(const AuthLoginEvent(email: 'a@b.com', password: 'correct')),
      expect: () => [
        isA<AuthLoadingState>(),
        isA<AuthAccountDeactivatedState>()
            .having((s) => s.reactivationToken, 'reactivationToken', 'tok-123'),
      ],
      verify: (_) {
        // A deactivated login must NOT validate a (non-existent) session.
        verifyNever(() => mockRepository.validateStoredToken());
      },
    );

    blocTest<AuthBloc, AuthState>(
      'a wrong password on a deactivated account is still an ordinary 401 error',
      build: () {
        when(() => mockRepository.login('a@b.com', 'wrong'))
            .thenThrow(AuthException('Invalid credentials', statusCode: 401));
        return AuthBloc(authRepository: mockRepository);
      },
      act: (bloc) => bloc.add(const AuthLoginEvent(email: 'a@b.com', password: 'wrong')),
      expect: () => [
        isA<AuthLoadingState>(),
        isA<AuthErrorState>().having((s) => s.statusCode, 'statusCode', 401),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'accepting the prompt reactivates and lands the same authenticated state as login',
      build: () {
        when(() => mockRepository.reactivateAccount('tok-123')).thenAnswer((_) async => true);
        when(() => mockRepository.validateStoredToken()).thenAnswer(
          (_) async => const TokenValidationResponse(
            isValid: true,
            capabilities: AuthCapabilities(canCreatePosts: true),
            rawData: <String, dynamic>{'user_level': 3},
          ),
        );
        return AuthBloc(authRepository: mockRepository);
      },
      act: (bloc) => bloc.add(const AuthReactivateRequested(reactivationToken: 'tok-123')),
      expect: () => [
        isA<AuthLoadingState>(),
        isA<AuthAuthenticatedState>().having((s) => s.userLevel, 'userLevel', 3),
      ],
      verify: (_) {
        verify(() => mockRepository.reactivateAccount('tok-123')).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'a transient validate blip after a successful reactivate keeps the user authenticated',
      build: () {
        // Reactivation succeeded (session stored, account active), then the
        // immediate token validation hits a non-401 blip. The user must NOT be
        // bounced back to login — mirror AuthCheckStatus resilience.
        when(() => mockRepository.reactivateAccount('tok-123')).thenAnswer((_) async => true);
        when(() => mockRepository.validateStoredToken())
            .thenThrow(AuthException('Connection timeout. Please try again.'));
        when(() => mockRepository.getStoredCapabilities())
            .thenAnswer((_) async => const AuthCapabilities(canCreatePosts: true));
        return AuthBloc(authRepository: mockRepository);
      },
      act: (bloc) => bloc.add(const AuthReactivateRequested(reactivationToken: 'tok-123')),
      expect: () => [isA<AuthLoadingState>(), isA<AuthAuthenticatedState>()],
      verify: (_) {
        verify(() => mockRepository.getStoredCapabilities()).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'an expired / used token surfaces AuthReactivationFailedState (route back to login)',
      build: () {
        when(() => mockRepository.reactivateAccount('stale')).thenThrow(
          AuthException(
            'This reactivation link has expired. Please sign in again to get a fresh one.',
            statusCode: 401,
          ),
        );
        return AuthBloc(authRepository: mockRepository);
      },
      act: (bloc) => bloc.add(const AuthReactivateRequested(reactivationToken: 'stale')),
      expect: () => [
        isA<AuthLoadingState>(),
        isA<AuthReactivationFailedState>()
            .having((s) => s.message, 'message', contains('expired')),
      ],
    );
  });

  group('AuthBloc logout', () {
    tearDown(BlockedUsersStore.instance.reset);

    blocTest<AuthBloc, AuthState>(
      'clears the session block list so the next account starts clean',
      build: () {
        when(() => mockRepository.logout()).thenAnswer((_) async {});
        BlockedUsersStore.instance.add('blocked-by-previous-account');
        return AuthBloc(authRepository: mockRepository);
      },
      act: (bloc) => bloc.add(AuthLogoutEvent()),
      expect: () => [isA<AuthLoadingState>(), isA<AuthUnauthenticatedState>()],
      verify: (_) => expect(BlockedUsersStore.instance.ids.value, isEmpty),
    );

    blocTest<AuthBloc, AuthState>(
      'keeps the session block list when the repository call throws (still signed in)',
      build: () {
        when(() => mockRepository.logout()).thenThrow(Exception('storage clear failed'));
        BlockedUsersStore.instance.add('blocked-by-previous-account');
        return AuthBloc(authRepository: mockRepository);
      },
      act: (bloc) => bloc.add(AuthLogoutEvent()),
      expect: () => [isA<AuthLoadingState>(), isA<AuthErrorState>()],
      verify: (_) => expect(BlockedUsersStore.instance.ids.value, {'blocked-by-previous-account'}),
    );
  });

  group('AuthBloc login', () {
    tearDown(BlockedUsersStore.instance.reset);

    blocTest<AuthBloc, AuthState>(
      'clears session blocks left by a previous account before authenticating',
      build: () {
        when(() => mockRepository.login('a@b.com', 'correct')).thenAnswer((_) async => true);
        when(() => mockRepository.validateStoredToken()).thenAnswer(
          (_) async => const TokenValidationResponse(
            isValid: true,
            capabilities: AuthCapabilities(canCreatePosts: true),
            rawData: <String, dynamic>{'user_level': 1},
          ),
        );
        BlockedUsersStore.instance.add('blocked-by-previous-account');
        return AuthBloc(authRepository: mockRepository);
      },
      act: (bloc) => bloc.add(const AuthLoginEvent(email: 'a@b.com', password: 'correct')),
      expect: () => [isA<AuthLoadingState>(), isA<AuthAuthenticatedState>()],
      verify: (_) => expect(BlockedUsersStore.instance.ids.value, isEmpty),
    );
  });
}
