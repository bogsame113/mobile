import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/auth/bloc/email_verification_bloc.dart';
import 'package:veryfyd/features/auth/bloc/email_verification_event.dart';
import 'package:veryfyd/features/auth/bloc/email_verification_state.dart';
import 'package:veryfyd/features/auth/bloc/registration_bloc.dart';
import 'package:veryfyd/features/auth/bloc/registration_event.dart';
import 'package:veryfyd/features/auth/bloc/registration_state.dart';
import 'package:veryfyd/features/auth/pages/email_otp_verification_page.dart';
import 'package:veryfyd/features/auth/pages/login_page.dart';
import 'package:veryfyd/features/auth/pages/register_page.dart';
import 'package:veryfyd/features/auth/widgets/email_already_registered_dialog.dart';
import 'package:veryfyd/features/auth/widgets/otp_incorrect_dialog.dart';

class MockEmailVerificationBloc
    extends MockBloc<EmailVerificationEvent, EmailVerificationState>
    implements EmailVerificationBloc {}

class MockRegistrationBloc
    extends MockBloc<RegistrationEvent, RegistrationState>
    implements RegistrationBloc {}

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

void clearExpectedAssetException(WidgetTester tester) {
  final exception = tester.takeException();
  if (exception != null) {
    expect(
      exception.toString(),
      contains('Unable to load asset'),
      reason: 'Only the logo asset-load error is expected in these tests',
    );
  }
}

void main() {
  late MockEmailVerificationBloc mockBloc;
  late MockRegistrationBloc mockRegistrationBloc;
  late MockAuthBloc mockAuthBloc;

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    registerFallbackValue(
      const EmailOtpRequested(emailAddress: 'fallback@example.com'),
    );
    registerFallbackValue(
      const EmailOtpSubmitted(
        emailAddress: 'fallback@example.com',
        otp: '000000',
      ),
    );
    registerFallbackValue(
      const EmailOtpResent(emailAddress: 'fallback@example.com'),
    );
    registerFallbackValue(RegistrationResetEvent());
    registerFallbackValue(
      const AuthLoginEvent(email: 'fallback@example.com', password: 'password'),
    );
    registerFallbackValue(AuthLogoutEvent());
    registerFallbackValue(AuthCheckStatusEvent());
  });

  setUp(() {
    mockBloc = MockEmailVerificationBloc();
    mockRegistrationBloc = MockRegistrationBloc();
    mockAuthBloc = MockAuthBloc();
    whenListen(
      mockBloc,
      const Stream<EmailVerificationState>.empty(),
      initialState: EmailVerificationInitialState(),
    );
    whenListen(
      mockRegistrationBloc,
      const Stream<RegistrationState>.empty(),
      initialState: RegistrationInitialState(),
    );
    whenListen(
      mockAuthBloc,
      const Stream<AuthState>.empty(),
      initialState: AuthInitialState(),
    );
  });

  Future<void> pumpOtpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<EmailVerificationBloc>.value(
          value: mockBloc,
          child: const EmailOtpVerificationPage(
            emailAddress: 'new.user@example.com',
          ),
        ),
      ),
    );
    await tester.pump();
    clearExpectedAssetException(tester);
  }

  testWidgets('otp page shows otp entry before personal details', (
    tester,
  ) async {
    await pumpOtpPage(tester);

    expect(find.text('Enter verification code'), findsOneWidget);
    expect(find.text('Verification Code'), findsOneWidget);
    expect(find.text('First Name'), findsNothing);
    expect(find.text('Claim OTP'), findsOneWidget);
    expect(find.text('Edit email'), findsNothing);
    expect(find.textContaining('Resend OTP'), findsOneWidget);

    final initialButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Claim OTP'),
    );
    expect(initialButton.onPressed, isNull);

    final otpField = find.byType(TextField);
    expect(otpField, findsOneWidget);
    await tester.enterText(otpField, '123456');
    await tester.pump();

    final enabledButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Claim OTP'),
    );
    expect(enabledButton.onPressed, isNotNull);

    await tester.tap(find.widgetWithText(ElevatedButton, 'Claim OTP'));
    await tester.pump();

    verify(
      () => mockBloc.add(
        const EmailOtpSubmitted(
          emailAddress: 'new.user@example.com',
          otp: '123456',
        ),
      ),
    ).called(1);
  });

  testWidgets('otp page shows incorrect code dialog for invalid otp errors', (
    tester,
  ) async {
    whenListen(
      mockBloc,
      Stream<EmailVerificationState>.value(
        const EmailVerificationErrorState(
          message: 'Invalid OTP. 3 attempt(s) remaining.',
        ),
      ),
      initialState: EmailVerificationInitialState(),
    );

    await pumpOtpPage(tester);
    await tester.pump();
    await tester.pump();

    expect(find.text('Incorrect code'), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
    expect(find.textContaining('3 attempts remaining'), findsOneWidget);
  });

  testWidgets('otp incorrect dialog locks out and closes after zero attempts', (
    tester,
  ) async {
    var closed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: OtpIncorrectDialog(
              attemptsRemaining: 0,
              onTryAgain: () {},
              onCountdownFinished: () {
                closed = true;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final tryAgainButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Try Again'),
    );
    expect(tryAgainButton.onPressed, isNull);
    expect(find.textContaining('Closing in'), findsOneWidget);

    await tester.pump(const Duration(seconds: 10));
    await tester.pump();

    expect(closed, isTrue);
  });

  testWidgets('email already registered dialog offers sign in and edit email', (
    tester,
  ) async {
    var goToSignInTaps = 0;
    var editEmailTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => EmailAlreadyRegisteredDialog(
                onGoToSignIn: () => goToSignInTaps++,
                onEditEmail: () => editEmailTaps++,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Email already registered'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);

    await tester.tap(find.text('Go to Sign In'));
    expect(goToSignInTaps, 1);

    await tester.tap(find.text('Edit Email'));
    await tester.pumpAndSettle();
    expect(editEmailTaps, 1);
    expect(find.byType(EmailAlreadyRegisteredDialog), findsNothing);
  });

  testWidgets('registration page opens EULA with the single route', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        routes: {
          '/eula': (context) {
            final args = ModalRoute.of(context)?.settings.arguments as Map?;
            final onAgree = args?['onAgree'] as VoidCallback?;
            return Scaffold(
              body: ElevatedButton(
                onPressed: onAgree,
                child: const Text('EULA'),
              ),
            );
          },
        },
        home: MultiBlocProvider(
          providers: [
            BlocProvider<EmailVerificationBloc>.value(value: mockBloc),
            BlocProvider<RegistrationBloc>.value(value: mockRegistrationBloc),
          ],
          child: const RegisterPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('EULA'), findsOneWidget);
    expect(find.text("What's your date of birth?"), findsNothing);
    expect(find.text('Email Address'), findsNothing);
    expect(find.text('Middle Name'), findsNothing);
  });

  testWidgets(
    'registration success shows completion dialog and routes to login',
    (tester) async {
      whenListen(
        mockRegistrationBloc,
        Stream<RegistrationState>.value(const RegistrationSuccessState()),
        initialState: RegistrationInitialState(),
      );

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: mockAuthBloc),
            BlocProvider<EmailVerificationBloc>.value(value: mockBloc),
            BlocProvider<RegistrationBloc>.value(value: mockRegistrationBloc),
          ],
          child: MaterialApp(
            home: const RegisterPage(),
            routes: {
              '/eula': (context) {
                final args = ModalRoute.of(context)?.settings.arguments as Map?;
                final onAgree = args?['onAgree'] as VoidCallback?;
                return Scaffold(
                  body: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      onAgree?.call();
                    },
                    child: const Text('EULA'),
                  ),
                );
              },
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Congratulations!'), findsOneWidget);
      expect(find.text('Complete Registration'), findsOneWidget);

      await tester.tap(find.text('Complete Registration'));
      await tester.pumpAndSettle();
      clearExpectedAssetException(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.text('Sign in to your account'), findsOneWidget);
    },
  );
}
