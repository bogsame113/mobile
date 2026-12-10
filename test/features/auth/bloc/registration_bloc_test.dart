import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/data/repositories/registration_repository.dart';
import 'package:veryfyd/features/auth/bloc/registration_bloc.dart';
import 'package:veryfyd/features/auth/bloc/registration_event.dart';
import 'package:veryfyd/features/auth/bloc/registration_state.dart';

class MockRegistrationRepository extends Mock implements RegistrationRepository {}

void main() {
  late MockRegistrationRepository mockRepository;

  setUp(() {
    mockRepository = MockRegistrationRepository();
  });

  blocTest<RegistrationBloc, RegistrationState>(
    'forwards termsAccepted and attested versions to the repository on submit',
    build: () {
      when(
        () => mockRepository.register(
          firstName: any(named: 'firstName'),
          lastName: any(named: 'lastName'),
          birthdate: any(named: 'birthdate'),
          gender: any(named: 'gender'),
          email: any(named: 'email'),
          password: any(named: 'password'),
          termsAccepted: any(named: 'termsAccepted'),
          termsVersion: any(named: 'termsVersion'),
          privacyVersion: any(named: 'privacyVersion'),
          inviteToken: any(named: 'inviteToken'),
          claimToken: any(named: 'claimToken'),
        ),
      ).thenAnswer((_) async => true);
      return RegistrationBloc(registrationRepository: mockRepository);
    },
    act:
        (bloc) => bloc.add(
          const RegistrationSubmitEvent(
            firstName: 'John',
            lastName: 'Doe',
            birthDate: '1990-05-15T00:00:00.000',
            gender: 'Male',
            email: 'john@example.com',
            password: 'Password123!',
            termsAccepted: true,
            termsVersion: '1.0',
            privacyVersion: '1.0',
            inviteToken: 'CODE0',
            claimToken: 'ct-0',
          ),
        ),
    expect: () => [isA<RegistrationLoadingState>(), isA<RegistrationSuccessState>()],
    verify: (_) {
      verify(
        () => mockRepository.register(
          firstName: 'John',
          lastName: 'Doe',
          birthdate: '1990-05-15T00:00:00.000',
          gender: 'Male',
          email: 'john@example.com',
          password: 'Password123!',
          termsAccepted: true,
          termsVersion: '1.0',
          privacyVersion: '1.0',
          inviteToken: 'CODE0',
          claimToken: 'ct-0',
        ),
      ).called(1);
    },
  );

  blocTest<RegistrationBloc, RegistrationState>(
    'forwards inviteToken to the repository on submit',
    build: () {
      when(
        () => mockRepository.register(
          firstName: any(named: 'firstName'),
          lastName: any(named: 'lastName'),
          birthdate: any(named: 'birthdate'),
          gender: any(named: 'gender'),
          email: any(named: 'email'),
          password: any(named: 'password'),
          termsAccepted: any(named: 'termsAccepted'),
          termsVersion: any(named: 'termsVersion'),
          privacyVersion: any(named: 'privacyVersion'),
          inviteToken: any(named: 'inviteToken'),
          claimToken: any(named: 'claimToken'),
        ),
      ).thenAnswer((_) async => true);
      return RegistrationBloc(registrationRepository: mockRepository);
    },
    act:
        (bloc) => bloc.add(
          const RegistrationSubmitEvent(
            firstName: 'John',
            lastName: 'Doe',
            birthDate: '1990-05-15T00:00:00.000',
            gender: 'Male',
            email: 'john@example.com',
            password: 'Password123!',
            termsAccepted: true,
            termsVersion: '1.0',
            privacyVersion: '1.0',
            inviteToken: 'CODE1',
            claimToken: null,
          ),
        ),
    expect: () => [isA<RegistrationLoadingState>(), isA<RegistrationSuccessState>()],
    verify: (_) {
      verify(
        () => mockRepository.register(
          firstName: 'John',
          lastName: 'Doe',
          birthdate: '1990-05-15T00:00:00.000',
          gender: 'Male',
          email: 'john@example.com',
          password: 'Password123!',
          termsAccepted: true,
          termsVersion: '1.0',
          privacyVersion: '1.0',
          inviteToken: 'CODE1',
          claimToken: null,
        ),
      ).called(1);
    },
  );

  const claimEvent = RegistrationSubmitEvent(
    firstName: 'John',
    lastName: 'Doe',
    birthDate: '1990-05-15T00:00:00.000',
    gender: 'Male',
    email: 'john@example.com',
    password: 'Password123!',
    termsAccepted: true,
    termsVersion: '1.0',
    privacyVersion: '1.0',
    inviteToken: 'CODE2',
    claimToken: 'ct-2',
  );

  Future<bool> registerAny() => mockRepository.register(
    firstName: any(named: 'firstName'),
    lastName: any(named: 'lastName'),
    birthdate: any(named: 'birthdate'),
    gender: any(named: 'gender'),
    email: any(named: 'email'),
    password: any(named: 'password'),
    termsAccepted: any(named: 'termsAccepted'),
    termsVersion: any(named: 'termsVersion'),
    privacyVersion: any(named: 'privacyVersion'),
    inviteToken: any(named: 'inviteToken'),
    claimToken: any(named: 'claimToken'),
  );

  test('an error state with claimRejected differs from one without', () {
    expect(
      const RegistrationErrorState(message: 'm', claimRejected: true),
      isNot(const RegistrationErrorState(message: 'm')),
    );
  });

  final slowResponse = Completer<bool>();

  blocTest<RegistrationBloc, RegistrationState>(
    'a second submit while the first is loading is ignored',
    build: () {
      when(registerAny).thenAnswer((_) => slowResponse.future);
      return RegistrationBloc(registrationRepository: mockRepository);
    },
    act: (bloc) async {
      bloc.add(claimEvent);
      bloc.add(claimEvent);
      // Both events are handled while the repository call is still open.
      await pumpEventQueue();
      slowResponse.complete(true);
    },
    expect: () => [isA<RegistrationLoadingState>(), isA<RegistrationSuccessState>()],
    verify: (_) {
      verify(registerAny).called(1);
    },
  );

  blocTest<RegistrationBloc, RegistrationState>(
    'a rejected claim token becomes a claimRejected error with the fixed text',
    build: () {
      when(registerAny).thenThrow(const RegistrationClaimRejectedException());
      return RegistrationBloc(registrationRepository: mockRepository);
    },
    act: (bloc) => bloc.add(claimEvent),
    expect:
        () => [
          isA<RegistrationLoadingState>(),
          isA<RegistrationErrorState>()
              .having((s) => s.claimRejected, 'claimRejected', true)
              .having(
                (s) => s.message,
                'message',
                'Your email verification has expired or was already used. Please verify your email again.',
              ),
        ],
  );

  blocTest<RegistrationBloc, RegistrationState>(
    'any other failure stays a plain error that is not claimRejected',
    build: () {
      when(registerAny).thenThrow('Some server text');
      return RegistrationBloc(registrationRepository: mockRepository);
    },
    act: (bloc) => bloc.add(claimEvent),
    expect:
        () => [
          isA<RegistrationLoadingState>(),
          isA<RegistrationErrorState>()
              .having((s) => s.claimRejected, 'claimRejected', false)
              .having((s) => s.message, 'message', 'Some server text'),
        ],
  );
}
