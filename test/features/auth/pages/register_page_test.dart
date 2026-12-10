import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/features/auth/bloc/email_verification_bloc.dart';
import 'package:veryfyd/features/auth/bloc/email_verification_event.dart';
import 'package:veryfyd/features/auth/bloc/email_verification_state.dart';
import 'package:veryfyd/data/models/invitation_models.dart';
import 'package:veryfyd/data/repositories/invitation_repository.dart';
import 'package:veryfyd/features/auth/bloc/registration_bloc.dart';
import 'package:veryfyd/features/auth/bloc/registration_event.dart';
import 'package:veryfyd/features/auth/bloc/registration_state.dart';
import 'package:veryfyd/features/auth/pages/email_otp_verification_page.dart';
import 'package:veryfyd/features/auth/pages/register_page.dart';

class MockEmailVerificationBloc
    extends MockBloc<EmailVerificationEvent, EmailVerificationState>
    implements EmailVerificationBloc {}

class MockRegistrationBloc
    extends MockBloc<RegistrationEvent, RegistrationState>
    implements RegistrationBloc {}

class MockInvitationRepository extends Mock implements InvitationRepository {}

void main() {
  late MockEmailVerificationBloc mockEmailVerificationBloc;
  late MockRegistrationBloc mockRegistrationBloc;
  late MockInvitationRepository mockInvitationRepository;

  Widget legalRouteStub(BuildContext context, String label) {
    final args = ModalRoute.of(context)?.settings.arguments as Map?;
    final onAgree = args?['onAgree'] as VoidCallback?;
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () {
            onAgree?.call();
            Navigator.of(context).pop();
          },
          child: Text(label),
        ),
      ),
    );
  }

  setUpAll(() {
    registerFallbackValue(RegistrationResetEvent());
    registerFallbackValue(
      const EmailOtpRequested(emailAddress: 'fallback@example.com'),
    );
  });

  setUp(() {
    mockEmailVerificationBloc = MockEmailVerificationBloc();
    mockRegistrationBloc = MockRegistrationBloc();
    mockInvitationRepository = MockInvitationRepository();

    whenListen(
      mockEmailVerificationBloc,
      const Stream<EmailVerificationState>.empty(),
      initialState: EmailVerificationInitialState(),
    );
    whenListen(
      mockRegistrationBloc,
      const Stream<RegistrationState>.empty(),
      initialState: RegistrationInitialState(),
    );
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    String? initialInviteCode,
  }) async {
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<EmailVerificationBloc>.value(
            value: mockEmailVerificationBloc,
          ),
          BlocProvider<RegistrationBloc>.value(value: mockRegistrationBloc),
        ],
        // Providers sit above MaterialApp so routes pushed by RegisterPage
        // (e.g. the OTP page) can still resolve these blocs.
        child: MaterialApp(
          home: RegisterPage(
            invitationRepository: mockInvitationRepository,
            initialInviteCode: initialInviteCode,
          ),
          routes: {
            '/terms-conditions': (context) => legalRouteStub(context, 'TERMS'),
            '/privacy-policy': (context) => legalRouteStub(context, 'PRIVACY'),
            '/eula': (context) => legalRouteStub(context, 'EULA'),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> acceptLegalTerms(WidgetTester tester) async {
    await tester.tap(find.text('EULA'));
    await tester.pumpAndSettle();
  }

  /// Records every code sent for validation in [sent] and holds each response
  /// open; the returned completers are in request order.
  List<Completer<InviteValidation>> holdValidations(List<String> sent) {
    final responses = <Completer<InviteValidation>>[];
    when(() => mockInvitationRepository.validateInviteCode(any())).thenAnswer((
      invocation,
    ) {
      sent.add(invocation.positionalArguments.single as String);
      responses.add(Completer<InviteValidation>());
      return responses.last.future;
    });
    return responses;
  }

  testWidgets('opens EULA before the birthdate gate', (tester) async {
    await pumpPage(tester);

    expect(find.text('EULA'), findsOneWidget);
    expect(find.text("What's your date of birth?"), findsNothing);

    await acceptLegalTerms(tester);

    expect(find.text("What's your date of birth?"), findsOneWidget);
    expect(find.text('Invitation code'), findsOneWidget);
  });

  testWidgets('single register route is backed by RegisterPage', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        routes: {
          '/eula': (context) => legalRouteStub(context, 'EULA'),
          '/register':
              (_) => MultiBlocProvider(
                providers: [
                  BlocProvider<EmailVerificationBloc>.value(
                    value: mockEmailVerificationBloc,
                  ),
                  BlocProvider<RegistrationBloc>.value(
                    value: mockRegistrationBloc,
                  ),
                ],
                child: const RegisterPage(),
              ),
        },
        initialRoute: '/register',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('EULA'), findsOneWidget);
    expect(find.text('Middle Name'), findsNothing);
  });

  testWidgets('birthdate step shows an Invitation code field', (tester) async {
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    expect(find.text('Invitation code'), findsOneWidget);
    expect(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      findsOneWidget,
    );
  });

  testWidgets('a valid invitation code shows the applied status', (
    tester,
  ) async {
    when(
      () => mockInvitationRepository.validateInviteCode('GOODCODE1234'),
    ).thenAnswer(
      (_) async => const InviteValidation(
        valid: true,
        inviterFirstName: 'Sam',
        hasCapacity: true,
      ),
    );
    await pumpPage(tester);
    await acceptLegalTerms(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      'GOODCODE1234',
    );
    await tester.pump(const Duration(milliseconds: 450)); // fire the debounce
    await tester.pumpAndSettle();

    expect(find.text('Invitation code applied'), findsOneWidget);
  });

  testWidgets(
    'an initial invite code (from a signup link) is prefilled and validated',
    (tester) async {
      when(
        () => mockInvitationRepository.validateInviteCode('LINKCODE1234'),
      ).thenAnswer(
        (_) async => const InviteValidation(valid: true, hasCapacity: true),
      );
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<EmailVerificationBloc>.value(
              value: mockEmailVerificationBloc,
            ),
            BlocProvider<RegistrationBloc>.value(value: mockRegistrationBloc),
          ],
          child: MaterialApp(
            home: RegisterPage(
              invitationRepository: mockInvitationRepository,
              initialInviteCode: 'LINKCODE1234',
            ),
            routes: {
              '/terms-conditions':
                  (context) => legalRouteStub(context, 'TERMS'),
              '/privacy-policy':
                  (context) => legalRouteStub(context, 'PRIVACY'),
              '/eula': (context) => legalRouteStub(context, 'EULA'),
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 450)); // fire the debounce
      await tester.pumpAndSettle();
      await acceptLegalTerms(tester);

      expect(
        find.widgetWithText(TextFormField, 'LINKCODE1234'),
        findsOneWidget,
      );
      expect(find.text('Invitation code applied'), findsOneWidget);
      verify(
        () => mockInvitationRepository.validateInviteCode('LINKCODE1234'),
      ).called(1);
    },
  );

  group('opened from a signup link', () {
    testWidgets('Continue re-checks a link code whose first check failed', (
      tester,
    ) async {
      var calls = 0;
      when(
        () => mockInvitationRepository.validateInviteCode('LINKCODE1234'),
      ).thenAnswer((_) async {
        calls++;
        if (calls == 1) throw Exception('rate limited');
        return const InviteValidation(valid: true, hasCapacity: true);
      });
      await pumpPage(tester, initialInviteCode: 'LINKCODE1234');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      await acceptLegalTerms(tester);
      await tester.tap(find.byType(TextFormField).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(
        find.text('Unable to verify the invitation code. Please try again.'),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('Invitation code applied'), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Verify your email'), findsOneWidget);
    });

    testWidgets('typing a different code over the link code checks it once', (
      tester,
    ) async {
      when(() => mockInvitationRepository.validateInviteCode(any())).thenAnswer(
        (_) async => const InviteValidation(valid: true, hasCapacity: true),
      );
      await pumpPage(tester, initialInviteCode: 'LINKCODE1234');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      await acceptLegalTerms(tester);
      // The invitation field: second on this step, after the birthdate.
      final field = find.byType(TextFormField).last;

      for (var length = 1; length <= 12; length++) {
        await tester.enterText(field, 'Zz3dE5gH7jK9'.substring(0, length));
        await tester.pump(const Duration(milliseconds: 600));
      }
      await tester.pumpAndSettle();

      verify(
        () => mockInvitationRepository.validateInviteCode('LINKCODE1234'),
      ).called(1);
      verify(
        () => mockInvitationRepository.validateInviteCode('Zz3dE5gH7jK9'),
      ).called(1);
      verifyNoMoreInteractions(mockInvitationRepository);
    });

    testWidgets('a link code still being checked is not sent again', (
      tester,
    ) async {
      final sent = <String>[];
      holdValidations(sent);
      await pumpPage(tester, initialInviteCode: 'LINKCODE1234');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      await acceptLegalTerms(tester);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'LINKCODE1234'),
        'LINKCODE1234 ',
      );
      await tester.pump(const Duration(milliseconds: 450));

      expect(sent, ['LINKCODE1234']);
    });
  });

  testWidgets('an invalid invitation code shows the invalid status', (
    tester,
  ) async {
    when(
      () => mockInvitationRepository.validateInviteCode('BADCODE12345'),
    ).thenAnswer((_) async => const InviteValidation(valid: false));
    await pumpPage(tester);
    await acceptLegalTerms(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      'BADCODE12345',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();

    expect(find.text('This invitation code is invalid.'), findsOneWidget);
  });

  testWidgets('a validate failure surfaces a retry message', (tester) async {
    when(
      () => mockInvitationRepository.validateInviteCode('OOPSCODE1234'),
    ).thenThrow(Exception('network'));
    await pumpPage(tester);
    await acceptLegalTerms(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      'OOPSCODE1234',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();

    expect(
      find.text('Unable to verify the invitation code. Please try again.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'typing a code one character at a time validates only the full code',
    (tester) async {
      when(
        () => mockInvitationRepository.validateInviteCode(any()),
      ).thenAnswer((_) async => const InviteValidation(valid: false));
      when(
        () => mockInvitationRepository.validateInviteCode('aB3dE5gH7jK9'),
      ).thenAnswer(
        (_) async => const InviteValidation(
          valid: true,
          inviterFirstName: 'Sam',
          hasCapacity: true,
        ),
      );
      await pumpPage(tester);
      await acceptLegalTerms(tester);
      final field = find.widgetWithText(
        TextFormField,
        'Enter your invitation code',
      );

      // A slow typist: every keystroke outlasts the debounce.
      for (var length = 1; length <= 12; length++) {
        await tester.enterText(field, 'aB3dE5gH7jK9'.substring(0, length));
        await tester.pump(const Duration(milliseconds: 500));
      }
      await tester.pumpAndSettle();

      verify(
        () => mockInvitationRepository.validateInviteCode(any()),
      ).called(1);
      expect(find.text('Invitation code applied'), findsOneWidget);
    },
  );

  testWidgets('a partial invitation code is not sent for validation', (
    tester,
  ) async {
    when(
      () => mockInvitationRepository.validateInviteCode(any()),
    ).thenAnswer((_) async => const InviteValidation(valid: false));
    await pumpPage(tester);
    await acceptLegalTerms(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      'aB3dE5gH7jK  ', // 11 of 12 characters; the padding does not count
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();

    verifyNever(() => mockInvitationRepository.validateInviteCode(any()));
    expect(find.text('Checking…'), findsNothing);
    expect(find.text('This invitation code is invalid.'), findsNothing);
  });

  testWidgets('a code longer than 12 characters is still checked', (
    tester,
  ) async {
    when(
      () => mockInvitationRepository.validateInviteCode('aB3dE5gH7jK9X'),
    ).thenAnswer((_) async => const InviteValidation(valid: false));
    await pumpPage(tester);
    await acceptLegalTerms(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      'aB3dE5gH7jK9X',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();

    expect(find.text('This invitation code is invalid.'), findsOneWidget);
  });

  testWidgets('surrounding spaces are ignored when a code is typed', (
    tester,
  ) async {
    when(
      () => mockInvitationRepository.validateInviteCode('aB3dE5gH7jK9'),
    ).thenAnswer(
      (_) async => const InviteValidation(valid: true, hasCapacity: true),
    );
    await pumpPage(tester);
    await acceptLegalTerms(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      '  aB3dE5gH7jK9 ',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();

    verify(
      () => mockInvitationRepository.validateInviteCode('aB3dE5gH7jK9'),
    ).called(1);
    expect(find.text('Invitation code applied'), findsOneWidget);
  });

  testWidgets('shortening an accepted code drops the accepted status', (
    tester,
  ) async {
    when(
      () => mockInvitationRepository.validateInviteCode('GOODCODE1234'),
    ).thenAnswer(
      (_) async => const InviteValidation(valid: true, hasCapacity: true),
    );
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    final field = find.widgetWithText(
      TextFormField,
      'Enter your invitation code',
    );

    await tester.enterText(field, 'GOODCODE1234');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(find.text('Invitation code applied'), findsOneWidget);

    await tester.enterText(field, 'GOODCODE123');
    await tester.pump();

    expect(find.text('Invitation code applied'), findsNothing);
  });

  testWidgets('shortening a code clears a failed-check message', (
    tester,
  ) async {
    when(
      () => mockInvitationRepository.validateInviteCode('OOPSCODE1234'),
    ).thenThrow(Exception('network'));
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    final field = find.widgetWithText(
      TextFormField,
      'Enter your invitation code',
    );

    await tester.enterText(field, 'OOPSCODE1234');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(
      find.text('Unable to verify the invitation code. Please try again.'),
      findsOneWidget,
    );

    await tester.enterText(field, 'OOPSCODE123');
    await tester.pump();

    expect(
      find.text('Unable to verify the invitation code. Please try again.'),
      findsNothing,
    );
  });

  testWidgets('shortening a code before its check starts cancels the check', (
    tester,
  ) async {
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    final field = find.widgetWithText(
      TextFormField,
      'Enter your invitation code',
    );

    await tester.enterText(field, 'CHECKING1234');
    await tester.pump(); // debounce pending
    expect(find.text('Checking…'), findsOneWidget);

    await tester.enterText(field, 'CHECKING123');
    await tester.pump(const Duration(milliseconds: 450));

    verifyNever(() => mockInvitationRepository.validateInviteCode(any()));
    expect(find.text('Checking…'), findsNothing);
    final continueBtn = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Continue'),
    );
    expect(continueBtn.onPressed, isNotNull);
  });

  for (final (label, typed) in <(String, String)>[
    ('no', ''),
    ('a blank', '   '),
  ]) {
    testWidgets('Continue with $label invitation code asks for one', (
      tester,
    ) async {
      await pumpPage(tester);
      await acceptLegalTerms(tester);
      await tester.tap(find.byType(TextFormField).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Enter your invitation code'),
        typed,
      );
      await tester.pump(const Duration(milliseconds: 450));

      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();

      verifyNever(() => mockInvitationRepository.validateInviteCode(any()));
      expect(
        find.text('An invitation code is required to register.'),
        findsOneWidget,
      );
      expect(find.text('Verify your email'), findsNothing);
    });
  }

  testWidgets('clearing the field mid-validation discards the stale result', (
    tester,
  ) async {
    // Response we control the timing of, so we can resolve it after clearing.
    final completer = Completer<InviteValidation>();
    when(
      () => mockInvitationRepository.validateInviteCode('GOODCODE1234'),
    ).thenAnswer((_) => completer.future);
    await pumpPage(tester);
    await acceptLegalTerms(tester);

    final field = find.widgetWithText(
      TextFormField,
      'Enter your invitation code',
    );
    await tester.enterText(field, 'GOODCODE1234');
    await tester.pump(
      const Duration(milliseconds: 450),
    ); // fire debounce → in flight

    await tester.enterText(field, ''); // clear before the response lands
    await tester.pump();

    completer.complete(const InviteValidation(valid: true, hasCapacity: true));
    await tester.pumpAndSettle();

    // The stale valid result must NOT paint an accepted status onto an empty field.
    expect(find.text('Invitation code applied'), findsNothing);
  });

  testWidgets(
    'editing a validated code to a new value drops the accepted status',
    (tester) async {
      when(
        () => mockInvitationRepository.validateInviteCode('GOODCODE1234'),
      ).thenAnswer(
        (_) async => const InviteValidation(valid: true, hasCapacity: true),
      );
      // Second code's validation is held pending so it can't immediately re-apply.
      final pending = Completer<InviteValidation>();
      when(
        () => mockInvitationRepository.validateInviteCode('GOODCODE1234X'),
      ).thenAnswer((_) => pending.future);

      await pumpPage(tester);
      await acceptLegalTerms(tester);
      final field = find.widgetWithText(
        TextFormField,
        'Enter your invitation code',
      );

      await tester.enterText(field, 'GOODCODE1234');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(find.text('Invitation code applied'), findsOneWidget);

      // Append a char: the gate must not stay accepted on the old code's result.
      await tester.enterText(field, 'GOODCODE1234X');
      await tester.pump();
      expect(find.text('Invitation code applied'), findsNothing);

      pending.complete(const InviteValidation(valid: true, hasCapacity: true));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Continue is disabled while an invitation code is being verified',
    (tester) async {
      final pending = Completer<InviteValidation>();
      when(
        () => mockInvitationRepository.validateInviteCode('CHECKING1234'),
      ).thenAnswer((_) => pending.future);
      await pumpPage(tester);
      await acceptLegalTerms(tester);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Enter your invitation code'),
        'CHECKING1234',
      );
      await tester.pump(
        const Duration(milliseconds: 450),
      ); // debounce fires → in flight

      final continueBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Continue'),
      );
      expect(continueBtn.onPressed, isNull);

      pending.complete(const InviteValidation(valid: true, hasCapacity: true));
      await tester.pumpAndSettle();

      final reenabled = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Continue'),
      );
      expect(reenabled.onPressed, isNotNull);
    },
  );

  testWidgets(
    'Continue re-checks a code whose validation failed, then advances on the next tap',
    (tester) async {
      var calls = 0;
      when(
        () => mockInvitationRepository.validateInviteCode('RETRYCODE123'),
      ).thenAnswer((_) async {
        calls++;
        if (calls == 1) throw Exception('rate limited');
        return const InviteValidation(valid: true, hasCapacity: true);
      });
      await pumpPage(tester);
      await acceptLegalTerms(tester);
      await tester.tap(find.byType(TextFormField).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Enter your invitation code'),
        'RETRYCODE123',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(
        find.text('Unable to verify the invitation code. Please try again.'),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(find.text('Invitation code applied'), findsOneWidget);
      expect(find.text('Verify your email'), findsNothing);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(find.text('Verify your email'), findsOneWidget);
    },
  );

  testWidgets('Continue checks a code too short to be validated while typing', (
    tester,
  ) async {
    when(
      () => mockInvitationRepository.validateInviteCode('SHORT'),
    ).thenAnswer((_) async => const InviteValidation(valid: false));
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    await tester.tap(find.byType(TextFormField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      ' SHORT ', // surrounding spaces are not part of the code
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pumpAndSettle();

    verify(
      () => mockInvitationRepository.validateInviteCode('SHORT'),
    ).called(1);
    expect(find.text('This invitation code is invalid.'), findsOneWidget);
    expect(find.text('Verify your email'), findsNothing);
  });

  for (final (label, verdict, message) in <(String, InviteValidation, String)>[
    (
      'invalid',
      const InviteValidation(valid: false),
      'This invitation code is invalid.',
    ),
    (
      'at its limit',
      const InviteValidation(valid: true, hasCapacity: false),
      'This invitation code has reached its limit.',
    ),
  ]) {
    testWidgets('Continue does not re-check a code already found $label', (
      tester,
    ) async {
      when(
        () => mockInvitationRepository.validateInviteCode('REJECTED1234'),
      ).thenAnswer((_) async => verdict);
      await pumpPage(tester);
      await acceptLegalTerms(tester);
      await tester.tap(find.byType(TextFormField).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Enter your invitation code'),
        'REJECTED1234',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();

      verify(
        () => mockInvitationRepository.validateInviteCode('REJECTED1234'),
      ).called(1);
      expect(find.text(message), findsOneWidget);
      expect(find.text('Verify your email'), findsNothing);
    });
  }

  testWidgets('Continue is disabled while its own check is in flight', (
    tester,
  ) async {
    final pending = Completer<InviteValidation>();
    when(
      () => mockInvitationRepository.validateInviteCode('SHORT'),
    ).thenAnswer((_) => pending.future);
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    await tester.tap(find.byType(TextFormField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      'SHORT',
    );
    await tester.pump(const Duration(milliseconds: 450));

    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pump();

    expect(find.text('Checking…'), findsOneWidget);
    final continueBtn = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Continue'),
    );
    expect(continueBtn.onPressed, isNull);

    pending.complete(const InviteValidation(valid: false));
    await tester.pumpAndSettle();
    verify(
      () => mockInvitationRepository.validateInviteCode('SHORT'),
    ).called(1);
  });

  testWidgets('two Continue taps before the page rebuilds send one check', (
    tester,
  ) async {
    // Held in flight so the second tap lands before any verdict or rebuild.
    final pending = Completer<InviteValidation>();
    when(
      () => mockInvitationRepository.validateInviteCode('SHORT'),
    ).thenAnswer((_) => pending.future);
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    await tester.tap(find.byType(TextFormField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      'SHORT',
    );
    await tester.pump(const Duration(milliseconds: 450));

    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    pending.complete(const InviteValidation(valid: false));
    await tester.pumpAndSettle();

    verify(
      () => mockInvitationRepository.validateInviteCode('SHORT'),
    ).called(1);
  });

  testWidgets('Continue does not repeat a check still in flight for the code', (
    tester,
  ) async {
    final pending = Completer<InviteValidation>();
    when(
      () => mockInvitationRepository.validateInviteCode('SHORT'),
    ).thenAnswer((_) => pending.future);
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    await tester.tap(find.byType(TextFormField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final field = find.widgetWithText(
      TextFormField,
      'Enter your invitation code',
    );

    await tester.enterText(field, 'SHORT');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pump(); // check in flight
    // Edit away and back: the field holds the same code again.
    await tester.enterText(field, 'SHORTX');
    await tester.pump();
    await tester.enterText(field, 'SHORT');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pump();

    expect(find.text('Checking…'), findsOneWidget);
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Continue'),
          )
          .onPressed,
      isNull,
    );

    pending.complete(const InviteValidation(valid: false));
    await tester.pumpAndSettle();

    verify(
      () => mockInvitationRepository.validateInviteCode('SHORT'),
    ).called(1);
    expect(find.text('This invitation code is invalid.'), findsOneWidget);
  });

  testWidgets('retyping a code whose check is in flight does not resend it', (
    tester,
  ) async {
    final pending = Completer<InviteValidation>();
    when(
      () => mockInvitationRepository.validateInviteCode('aB3dE5gH7jK9'),
    ).thenAnswer((_) => pending.future);
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    final field = find.widgetWithText(
      TextFormField,
      'Enter your invitation code',
    );

    await tester.enterText(field, 'aB3dE5gH7jK9');
    await tester.pump(const Duration(milliseconds: 450)); // in flight
    await tester.enterText(field, 'aB3dE5gH7jK9 ');
    await tester.pump(const Duration(milliseconds: 450)); // debounce elapsed

    expect(find.text('Checking…'), findsOneWidget);
    pending.complete(const InviteValidation(valid: true, hasCapacity: true));
    await tester.pumpAndSettle();

    verify(
      () => mockInvitationRepository.validateInviteCode('aB3dE5gH7jK9'),
    ).called(1);
    expect(find.text('Invitation code applied'), findsOneWidget);
  });

  testWidgets('a finished check frees its code to be checked again', (
    tester,
  ) async {
    when(
      () => mockInvitationRepository.validateInviteCode('aB3dE5gH7jK9'),
    ).thenAnswer(
      (_) async => const InviteValidation(valid: true, hasCapacity: true),
    );
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    final field = find.widgetWithText(
      TextFormField,
      'Enter your invitation code',
    );

    await tester.enterText(field, 'aB3dE5gH7jK9');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    await tester.enterText(field, 'aB3dE5gH7jK');
    await tester.pump();
    await tester.enterText(field, 'aB3dE5gH7jK9');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();

    verify(
      () => mockInvitationRepository.validateInviteCode('aB3dE5gH7jK9'),
    ).called(2);
    expect(find.text('Invitation code applied'), findsOneWidget);
  });

  for (final (label, land)
      in <(String, void Function(Completer<InviteValidation>))>[
        (
          'result',
          (response) => response.complete(
            const InviteValidation(valid: true, hasCapacity: true),
          ),
        ),
        ('failure', (response) => response.completeError(Exception('429'))),
      ]) {
    testWidgets('a discarded $label frees its code to be checked again', (
      tester,
    ) async {
      final sent = <String>[];
      final responses = holdValidations(sent);
      await pumpPage(tester);
      await acceptLegalTerms(tester);
      final field = find.widgetWithText(
        TextFormField,
        'Enter your invitation code',
      );

      await tester.enterText(field, 'aB3dE5gH7jK9');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.enterText(field, 'Zz3dE5gH7jK9');
      await tester.pump(const Duration(milliseconds: 450));
      expect(sent, ['aB3dE5gH7jK9', 'Zz3dE5gH7jK9']);

      // Lands for a code the field no longer holds, so it is discarded.
      land(responses[0]);
      await tester.pump();
      await tester.enterText(field, 'aB3dE5gH7jK9');
      await tester.pump(const Duration(milliseconds: 450));

      expect(sent, ['aB3dE5gH7jK9', 'Zz3dE5gH7jK9', 'aB3dE5gH7jK9']);
      responses[2].complete(
        const InviteValidation(valid: true, hasCapacity: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('Invitation code applied'), findsOneWidget);
    });
  }

  testWidgets(
    'a response for another code does not free a code still in flight',
    (tester) async {
      final sent = <String>[];
      final responses = holdValidations(sent);
      await pumpPage(tester);
      await acceptLegalTerms(tester);
      final field = find.widgetWithText(
        TextFormField,
        'Enter your invitation code',
      );

      await tester.enterText(field, 'aB3dE5gH7jK9');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.enterText(field, 'Zz3dE5gH7jK9');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.enterText(field, 'aB3dE5gH7jK9');
      await tester.pump(const Duration(milliseconds: 450));

      responses[1].complete(const InviteValidation(valid: false));
      await tester.pump();
      await tester.enterText(field, 'aB3dE5gH7jK9 ');
      await tester.pump(const Duration(milliseconds: 450));

      expect(sent, ['aB3dE5gH7jK9', 'Zz3dE5gH7jK9']);
      responses[0].complete(
        const InviteValidation(valid: true, hasCapacity: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('Invitation code applied'), findsOneWidget);
    },
  );

  testWidgets('codes that differ only by letter case are checked separately', (
    tester,
  ) async {
    final sent = <String>[];
    holdValidations(sent);
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    final field = find.widgetWithText(
      TextFormField,
      'Enter your invitation code',
    );

    await tester.enterText(field, 'aB3dE5gH7jK9');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.enterText(field, 'ab3de5gh7jk9');
    await tester.pump(const Duration(milliseconds: 450));

    expect(sent, ['aB3dE5gH7jK9', 'ab3de5gh7jk9']);
  });

  testWidgets('Continue does not check the code before a birthdate is set', (
    tester,
  ) async {
    when(
      () => mockInvitationRepository.validateInviteCode(any()),
    ).thenAnswer((_) async => const InviteValidation(valid: false));
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      'SHORT',
    );
    await tester.pump(const Duration(milliseconds: 450));

    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pumpAndSettle();

    verifyNever(() => mockInvitationRepository.validateInviteCode(any()));
    expect(find.text('Verify your email'), findsNothing);
  });

  testWidgets('Continue tapped before the page rebuilds sends one check', (
    tester,
  ) async {
    when(
      () => mockInvitationRepository.validateInviteCode('aB3dE5gH7jK9'),
    ).thenAnswer(
      (_) async => const InviteValidation(valid: true, hasCapacity: true),
    );
    await pumpPage(tester);
    await acceptLegalTerms(tester);
    await tester.tap(find.byType(TextFormField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // No frame between the edit and the tap: the button is still enabled.
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      'aB3dE5gH7jK9',
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();

    verify(
      () => mockInvitationRepository.validateInviteCode('aB3dE5gH7jK9'),
    ).called(1);
  });

  testWidgets(
    'Continue replaces a pending re-check of the same code instead of adding one',
    (tester) async {
      final first = Completer<InviteValidation>();
      var calls = 0;
      when(
        () => mockInvitationRepository.validateInviteCode('aB3dE5gH7jK9'),
      ).thenAnswer((_) {
        calls++;
        if (calls == 1) return first.future;
        return Future.value(
          const InviteValidation(valid: true, hasCapacity: true),
        );
      });
      await pumpPage(tester);
      await acceptLegalTerms(tester);
      await tester.tap(find.byType(TextFormField).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final field = find.widgetWithText(
        TextFormField,
        'Enter your invitation code',
      );

      await tester.enterText(field, 'aB3dE5gH7jK9');
      await tester.pump(const Duration(milliseconds: 450)); // first in flight
      // Same code with a trailing space: the debounce is armed again.
      await tester.enterText(field, 'aB3dE5gH7jK9 ');
      await tester.pump(const Duration(milliseconds: 50));
      first.completeError(Exception('rate limited'));
      await tester.pump();
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pump();
      expect(calls, 2); // sent by the tap itself
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();

      expect(calls, 2); // and the debounce it replaced never fires
      expect(find.text('Invitation code applied'), findsOneWidget);
    },
  );

  testWidgets(
    'a birthdate changed to under 18 during a re-check still blocks Continue',
    (tester) async {
      final recheck = Completer<InviteValidation>();
      var calls = 0;
      when(
        () => mockInvitationRepository.validateInviteCode('RETRYCODE123'),
      ).thenAnswer((_) async {
        calls++;
        if (calls == 1) throw Exception('rate limited');
        return recheck.future;
      });
      await pumpPage(tester);
      await acceptLegalTerms(tester);
      await tester.tap(find.byType(TextFormField).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Enter your invitation code'),
        'RETRYCODE123',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pump(); // re-check now in flight

      // Re-open the picker and type a date five years ago.
      await tester.tap(find.byType(TextFormField).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.byType(TextField),
        ),
        '01/01/${DateTime.now().year - 5}',
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      recheck.complete(const InviteValidation(valid: true, hasCapacity: true));
      await tester.pumpAndSettle();
      expect(find.text('Invitation code applied'), findsOneWidget);
      expect(find.text('Verify your email'), findsNothing);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();

      expect(find.text('Verify your email'), findsNothing);
      expect(find.text("You're not eligible yet"), findsOneWidget);
    },
  );

  testWidgets(
    'a re-check landing while the date picker is open does not advance',
    (tester) async {
      final recheck = Completer<InviteValidation>();
      var calls = 0;
      when(
        () => mockInvitationRepository.validateInviteCode('RETRYCODE123'),
      ).thenAnswer((_) async {
        calls++;
        if (calls == 1) throw Exception('rate limited');
        return recheck.future;
      });
      await pumpPage(tester);
      await acceptLegalTerms(tester);
      await tester.tap(find.byType(TextFormField).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Enter your invitation code'),
        'RETRYCODE123',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pump(); // re-check now in flight
      await tester.tap(find.byType(TextFormField).first);
      await tester.pumpAndSettle(); // date picker open

      recheck.complete(const InviteValidation(valid: true, hasCapacity: true));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(find.text('Invitation code applied'), findsOneWidget);
      expect(find.byType(DatePickerDialog), findsOneWidget);
      expect(find.text('Verify your email'), findsNothing);
    },
  );

  testWidgets('Terms and Privacy consent appears on final details step', (
    tester,
  ) async {
    final emailStates = StreamController<EmailVerificationState>();
    addTearDown(emailStates.close);
    whenListen(
      mockEmailVerificationBloc,
      emailStates.stream,
      initialState: EmailVerificationInitialState(),
    );

    await pumpPage(tester);
    await acceptLegalTerms(tester);

    expect(find.text("What's your date of birth?"), findsOneWidget);
    expect(find.text('I have read and agree to:'), findsNothing);

    await tester.tap(find.byType(TextFormField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    // Invite gate: enter and validate a code before Continue can advance.
    when(
      () => mockInvitationRepository.validateInviteCode('MERGECODE123'),
    ).thenAnswer(
      (_) async => const InviteValidation(valid: true, hasCapacity: true),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      'MERGECODE123',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'new.user@example.com');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Submit email'));
    emailStates.add(
      EmailOtpSentState(
        emailAddress: 'new.user@example.com',
        expiresAt: DateTime.now().add(const Duration(minutes: 5)),
        attemptCount: 0,
        resendCount: 0,
        message: 'OTP sent',
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Enter verification code'), findsOneWidget);

    emailStates.add(
      EmailOtpClaimSuccessState(
        emailAddress: 'new.user@example.com',
        claimToken: 'claim-token',
        expiresAt: DateTime.now().add(const Duration(minutes: 5)),
        message: 'Email verified',
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    final consentFinder = find.text('I have read and agree to:');
    final explanationFinder = find.textContaining(
      'Veryfyd grants you a limited license',
    );
    expect(consentFinder, findsOneWidget);
    expect(explanationFinder, findsOneWidget);
    final checkbox = find.byType(Checkbox);
    expect(tester.widget<Checkbox>(checkbox).onChanged, isNotNull);
    expect(tester.widget<Checkbox>(checkbox).value, isFalse);

    // Closing Terms must not open Privacy or grant consent.
    await tester.ensureVisible(checkbox);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    expect(find.text('TERMS'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(find.text('PRIVACY'), findsNothing);
    expect(tester.widget<Checkbox>(checkbox).value, isFalse);

    // Accepting Terms automatically opens Privacy; dismissing it leaves consent off.
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    await tester.tap(find.text('TERMS'));
    await tester.pumpAndSettle();
    expect(find.text('PRIVACY'), findsOneWidget);
    expect(
      tester.widget<Checkbox>(find.byType(Checkbox, skipOffstage: false)).value,
      isFalse,
    );
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(checkbox).value, isFalse);

    // Retrying accepts both documents in order before checking the checkbox.
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    expect(find.text('TERMS'), findsOneWidget);
    await tester.tap(find.text('TERMS'));
    await tester.pumpAndSettle();
    expect(find.text('PRIVACY'), findsOneWidget);
    await tester.tap(find.text('PRIVACY'));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(checkbox).value, isFalse);
    expect(find.text('TERMS'), findsNothing);
    expect(
      find.widgetWithText(ElevatedButton, 'Create an account'),
      findsOneWidget,
    );
  });

  testWidgets('registration sends the same trimmed code that was validated', (
    tester,
  ) async {
    final emailStates = StreamController<EmailVerificationState>();
    addTearDown(emailStates.close);
    whenListen(
      mockEmailVerificationBloc,
      emailStates.stream,
      initialState: EmailVerificationInitialState(),
    );
    when(
      () => mockInvitationRepository.validateInviteCode('aB3dE5gH7jK9'),
    ).thenAnswer(
      (_) async => const InviteValidation(valid: true, hasCapacity: true),
    );

    await pumpPage(tester);
    await acceptLegalTerms(tester);
    await tester.tap(find.byType(TextFormField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      ' aB3dE5gH7jK9  ',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'new.user@example.com');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Submit email'));
    emailStates.add(
      EmailOtpSentState(
        emailAddress: 'new.user@example.com',
        expiresAt: DateTime.now().add(const Duration(minutes: 5)),
        attemptCount: 0,
        resendCount: 0,
        message: 'OTP sent',
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    emailStates.add(
      EmailOtpClaimSuccessState(
        emailAddress: 'new.user@example.com',
        claimToken: 'claim-token',
        expiresAt: DateTime.now().add(const Duration(minutes: 5)),
        message: 'Email verified',
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'First Name'),
      'Alex',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Last Name'),
      'Reyes',
    );
    await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Male').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'Passw0rd!1',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm Password'),
      'Passw0rd!1',
    );
    for (final document in <(String, String)>[
      ('Terms of Service', 'TERMS'),
      ('Privacy Policy', 'PRIVACY'),
    ]) {
      await tester.ensureVisible(find.text(document.$1));
      await tester.tap(find.text(document.$1));
      await tester.pumpAndSettle();
      await tester.tap(find.text(document.$2));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(
      find.widgetWithText(ElevatedButton, 'Create an account'),
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Create an account'));
    await tester.pump();

    final submitted =
        verify(() => mockRegistrationBloc.add(captureAny())).captured.single
            as RegistrationSubmitEvent;
    expect(submitted.inviteToken, 'aB3dE5gH7jK9');
    expect(submitted.claimToken, 'claim-token');
  });

  testWidgets('email submit error shows a user-friendly OTP message', (
    tester,
  ) async {
    final emailStates = StreamController<EmailVerificationState>();
    addTearDown(emailStates.close);
    whenListen(
      mockEmailVerificationBloc,
      emailStates.stream,
      initialState: EmailVerificationInitialState(),
    );
    when(
      () => mockInvitationRepository.validateInviteCode('MERGECODE123'),
    ).thenAnswer(
      (_) async => const InviteValidation(valid: true, hasCapacity: true),
    );

    await pumpPage(tester);
    await acceptLegalTerms(tester);
    await tester.tap(find.byType(TextFormField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      'MERGECODE123',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Verify your email'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'new.user@example.com');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Submit email'));
    emailStates.add(
      const EmailVerificationErrorState(message: 'SocketException'),
    );
    await tester.pump();

    expect(
      find.text('Unable to send OTP. Please check your connection.'),
      findsOneWidget,
    );
    expect(find.text('SocketException'), findsNothing);
  });

  testWidgets('OTP page errors are not replaced by the email submit message', (
    tester,
  ) async {
    final emailStates = StreamController<EmailVerificationState>();
    addTearDown(emailStates.close);
    whenListen(
      mockEmailVerificationBloc,
      emailStates.stream,
      initialState: EmailVerificationInitialState(),
    );
    when(
      () => mockInvitationRepository.validateInviteCode('MERGECODE123'),
    ).thenAnswer(
      (_) async => const InviteValidation(valid: true, hasCapacity: true),
    );

    await pumpPage(tester);
    await acceptLegalTerms(tester);
    await tester.tap(find.byType(TextFormField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your invitation code'),
      'MERGECODE123',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'new.user@example.com');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Submit email'));
    emailStates.add(
      EmailOtpSentState(
        emailAddress: 'new.user@example.com',
        expiresAt: DateTime.now().add(const Duration(minutes: 5)),
        attemptCount: 0,
        resendCount: 0,
        message: 'OTP sent',
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Enter verification code'), findsOneWidget);
    emailStates.add(
      const EmailVerificationErrorState(message: 'Resend failed'),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Resend failed'), findsOneWidget);
    expect(
      find.text('Unable to send OTP. Please check your connection.'),
      findsNothing,
    );
    ScaffoldMessenger.of(
      tester.element(find.byType(EmailOtpVerificationPage)),
    ).hideCurrentSnackBar();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Resend failed'), findsNothing);
  });

  group('email claim token', () {
    const fixedRejectedText =
        'Your email verification has expired or was already used. Please verify your email again.';
    const email = 'new.user@example.com';

    late StreamController<EmailVerificationState> emailStates;
    late StreamController<RegistrationState> registrationStates;

    /// Opens the page on the email step: EULA, birthdate, valid invite code.
    Future<void> startOnEmailStep(WidgetTester tester) async {
      emailStates = StreamController<EmailVerificationState>();
      registrationStates = StreamController<RegistrationState>();
      addTearDown(emailStates.close);
      addTearDown(registrationStates.close);
      whenListen(
        mockEmailVerificationBloc,
        emailStates.stream,
        initialState: EmailVerificationInitialState(),
      );
      whenListen(
        mockRegistrationBloc,
        registrationStates.stream,
        initialState: RegistrationInitialState(),
      );
      when(
        () => mockInvitationRepository.validateInviteCode('CLAIMCODE123'),
      ).thenAnswer(
        (_) async => const InviteValidation(valid: true, hasCapacity: true),
      );

      await pumpPage(tester);
      await acceptLegalTerms(tester);
      await tester.tap(find.byType(TextFormField).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Enter your invitation code'),
        'CLAIMCODE123',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Verify your email'), findsOneWidget);
    }

    Future<void> sendOtp(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit email'));
      emailStates.add(
        EmailOtpSentState(
          emailAddress: email,
          expiresAt: DateTime.now().add(const Duration(minutes: 5)),
          attemptCount: 0,
          resendCount: 0,
          message: 'OTP sent',
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('Enter verification code'), findsOneWidget);
    }

    Future<void> claim(WidgetTester tester, String token) async {
      emailStates.add(
        EmailOtpClaimSuccessState(
          emailAddress: email,
          claimToken: token,
          expiresAt: DateTime.now().add(const Duration(minutes: 5)),
          message: 'Email verified',
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();
    }

    /// Email step to details step with [token].
    Future<void> verifyEmail(WidgetTester tester, String token) async {
      await sendOtp(tester);
      await claim(tester, token);
      expect(find.widgetWithText(TextFormField, 'First Name'), findsOneWidget);
    }

    Future<void> fillDetails(WidgetTester tester) async {
      await tester.enterText(
        find.widgetWithText(TextFormField, 'First Name'),
        'Alex',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Last Name'),
        'Reyes',
      );
      await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Male').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'Passw0rd!1',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm Password'),
        'Passw0rd!1',
      );
      for (final document in <(String, String)>[
        ('Terms of Service', 'TERMS'),
        ('Privacy Policy', 'PRIVACY'),
      ]) {
        await tester.ensureVisible(find.text(document.$1));
        await tester.tap(find.text(document.$1));
        await tester.pumpAndSettle();
        await tester.tap(find.text(document.$2));
        await tester.pumpAndSettle();
      }
    }

    Future<RegistrationSubmitEvent> createAccount(WidgetTester tester) async {
      clearInteractions(mockRegistrationBloc);
      await tester.ensureVisible(
        find.widgetWithText(ElevatedButton, 'Create an account'),
      );
      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Create an account'),
      );
      await tester.pump();
      return verify(() => mockRegistrationBloc.add(captureAny())).captured.single
          as RegistrationSubmitEvent;
    }

    Future<void> rejectClaim(WidgetTester tester) async {
      registrationStates.add(
        const RegistrationErrorState(
          message: fixedRejectedText,
          claimRejected: true,
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();
    }

    testWidgets('Create an account sends the token that was just verified', (
      tester,
    ) async {
      await startOnEmailStep(tester);
      await tester.enterText(find.byType(TextFormField), email);
      await verifyEmail(tester, 'token-first');
      await fillDetails(tester);

      final submitted = await createAccount(tester);

      expect(submitted.claimToken, 'token-first');
      expect(submitted.email, email);
    });

    testWidgets('going back and verifying again sends the new token only', (
      tester,
    ) async {
      await startOnEmailStep(tester);
      await tester.enterText(find.byType(TextFormField), email);
      await verifyEmail(tester, 'token-old');
      await fillDetails(tester);

      await tester.ensureVisible(find.byIcon(Icons.arrow_back_ios_new_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Verify your email'), findsOneWidget);

      await verifyEmail(tester, 'token-new');
      final submitted = await createAccount(tester);

      expect(submitted.claimToken, 'token-new');
      expect(submitted.claimToken, isNot('token-old'));
    });

    testWidgets('a rejected claim returns to the email step and keeps the form', (
      tester,
    ) async {
      await startOnEmailStep(tester);
      await tester.enterText(find.byType(TextFormField), email);
      await verifyEmail(tester, 'token-spent');
      await fillDetails(tester);
      await createAccount(tester);
      registrationStates.add(RegistrationLoadingState());
      await tester.pump();

      await rejectClaim(tester);

      expect(find.text(fixedRejectedText), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Verify your email'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, email), findsOneWidget);

      // The details the user typed survive the round trip.
      await verifyEmail(tester, 'token-fresh');
      expect(find.widgetWithText(TextFormField, 'Alex'), findsOneWidget);
      final submitted = await createAccount(tester);
      expect(submitted.claimToken, 'token-fresh');
    });

    testWidgets('Back is ignored while the registration is loading', (
      tester,
    ) async {
      await startOnEmailStep(tester);
      await tester.enterText(find.byType(TextFormField), email);
      await verifyEmail(tester, 'token-inflight');
      await fillDetails(tester);
      await createAccount(tester);
      registrationStates.add(RegistrationLoadingState());
      await tester.pump();

      // The spinner never settles while loading: pump fixed durations.
      const frame = Duration(milliseconds: 300);
      await tester.ensureVisible(
        find.byIcon(Icons.arrow_back_ios_new_rounded),
      );
      await tester.pump(frame);
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
      await tester.pump(frame);
      await tester.binding.handlePopRoute();
      await tester.pump(frame);

      expect(find.text('Verify your email'), findsNothing);
      expect(find.widgetWithText(TextFormField, 'First Name'), findsOneWidget);

      // The in-flight request is still ours: its rejection recovers as usual.
      await rejectClaim(tester);
      expect(find.text(fixedRejectedText), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Verify your email'), findsOneWidget);
    });

    testWidgets('a rejection with no request of this page in flight is ignored', (
      tester,
    ) async {
      await startOnEmailStep(tester);
      await tester.enterText(find.byType(TextFormField), email);
      await verifyEmail(tester, 'token-valid');
      await fillDetails(tester);

      // Create was never tapped here: the response belongs to some other request.
      await rejectClaim(tester);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.text('Verify your email'), findsNothing);
      expect(find.widgetWithText(TextFormField, 'Alex'), findsOneWidget);
      final submitted = await createAccount(tester);
      expect(submitted.claimToken, 'token-valid');
    });

    testWidgets('a rejection after an earlier failed request is ignored', (
      tester,
    ) async {
      await startOnEmailStep(tester);
      await tester.enterText(find.byType(TextFormField), email);
      await verifyEmail(tester, 'token-kept');
      await fillDetails(tester);
      await createAccount(tester);
      registrationStates.add(RegistrationLoadingState());
      registrationStates.add(
        const RegistrationErrorState(message: 'Network down'),
      );
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('Network down'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await rejectClaim(tester);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.text('Verify your email'), findsNothing);
      expect(find.widgetWithText(TextFormField, 'Alex'), findsOneWidget);
    });

    testWidgets('a rejected claim outside the details step only shows the dialog', (
      tester,
    ) async {
      emailStates = StreamController<EmailVerificationState>();
      registrationStates = StreamController<RegistrationState>();
      addTearDown(emailStates.close);
      addTearDown(registrationStates.close);
      whenListen(
        mockEmailVerificationBloc,
        emailStates.stream,
        initialState: EmailVerificationInitialState(),
      );
      whenListen(
        mockRegistrationBloc,
        registrationStates.stream,
        initialState: RegistrationInitialState(),
      );
      await pumpPage(tester);
      await acceptLegalTerms(tester);
      expect(find.text("What's your date of birth?"), findsOneWidget);

      await rejectClaim(tester);

      expect(find.text(fixedRejectedText), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text("What's your date of birth?"), findsOneWidget);
      expect(find.text('Verify your email'), findsNothing);
    });

    testWidgets('a claim rejection after success does not move the page', (
      tester,
    ) async {
      await startOnEmailStep(tester);
      await tester.enterText(find.byType(TextFormField), email);
      await verifyEmail(tester, 'token-ok');
      await fillDetails(tester);

      await createAccount(tester);
      registrationStates.add(RegistrationLoadingState());
      registrationStates.add(const RegistrationSuccessState());
      await tester.pump();
      await tester.pumpAndSettle();
      await rejectClaim(tester);

      expect(find.text('Verify your email'), findsNothing);
      expect(find.widgetWithText(TextFormField, 'First Name'), findsOneWidget);
    });

    testWidgets('an empty token from the OTP page shows a message and stays on the email step', (
      tester,
    ) async {
      await startOnEmailStep(tester);
      await tester.enterText(find.byType(TextFormField), email);
      await sendOtp(tester);
      await claim(tester, '');

      expect(
        find.text('Could not verify your email. Please request a new code.'),
        findsOneWidget,
      );
      expect(find.text('Verify your email'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'First Name'), findsNothing);
    });

    testWidgets('a 429 on the code request says to wait', (tester) async {
      await startOnEmailStep(tester);
      await tester.enterText(find.byType(TextFormField), email);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit email'));
      emailStates.add(
        const EmailVerificationErrorState(
          message: 'Too many requests',
          statusCode: 429,
        ),
      );
      await tester.pump();

      expect(
        find.text(
          'Too many code requests. Please try again later.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Unable to send OTP. Please check your connection.'),
        findsNothing,
      );
    });
  });
}
