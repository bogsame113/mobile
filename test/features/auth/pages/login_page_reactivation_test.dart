import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/pages/login_page.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockAuthRepository repository;

  const deactivatedMessage =
      'This account is deactivated. Reactivate it to carry on where you left off.';

  setUp(() {
    repository = MockAuthRepository();
  });

  Future<void> pumpLogin(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<AuthBloc>(
          create: (_) => AuthBloc(authRepository: repository),
          child: const LoginPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> submitLogin(WidgetTester tester) async {
    await tester.enterText(
      find.byType(TextFormField).first,
      'user@veryfyd.com',
    );
    await tester.enterText(find.byType(TextFormField).last, 'correct-password');
    await tester.tap(find.text('I agree to the End User License Agreement'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('+63 920 226 0721'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -1000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agree'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Connect'));
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
  }

  testWidgets('EULA checkbox requires acceptance before enabling Connect', (
    tester,
  ) async {
    await pumpLogin(tester);

    expect(find.text('View End User License Agreement'), findsNothing);
    expect(
      find.text('I agree to the End User License Agreement'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byType(TextFormField).first,
      'user@veryfyd.com',
    );
    await tester.enterText(find.byType(TextFormField).last, 'correct-password');

    final connectButton = find.widgetWithText(ElevatedButton, 'Connect');
    expect(tester.widget<ElevatedButton>(connectButton).onPressed, isNull);

    await tester.ensureVisible(find.text('Connect'));
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.text('Veryfyd End User License Agreement'), findsNothing);
    verifyNever(() => repository.login(any(), any()));

    await tester.tap(find.text('I agree to the End User License Agreement'));
    await tester.pumpAndSettle();

    expect(find.text('Veryfyd End User License Agreement'), findsOneWidget);
    verifyNever(() => repository.login(any(), any()));

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    verifyNever(() => repository.login(any(), any()));
    expect(find.byType(LoginPage), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).last).value, isFalse);

    await tester.tap(find.text('I agree to the End User License Agreement'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('+63 920 226 0721'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -1000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agree'));
    await tester.pumpAndSettle();

    expect(tester.widget<Checkbox>(find.byType(Checkbox).last).value, isTrue);
    expect(tester.widget<ElevatedButton>(connectButton).onPressed, isNotNull);
  });

  testWidgets(
    'a deactivated-account login shows the reactivation prompt, not a credentials error',
    (tester) async {
      when(() => repository.login(any(), any())).thenThrow(
        AccountDeactivatedException(
          deactivatedMessage,
          reactivationToken: 'tok-123',
        ),
      );

      await pumpLogin(tester);
      await submitLogin(tester);

      expect(find.text('Reactivate my account'), findsOneWidget);
      expect(find.textContaining('deactivated'), findsWidgets);
      // Not the generic "wrong password" path.
      expect(find.text('Email or password is incorrect.'), findsNothing);
    },
  );

  testWidgets('accepting the prompt reactivates with the token from the 409', (
    tester,
  ) async {
    when(() => repository.login(any(), any())).thenThrow(
      AccountDeactivatedException(
        deactivatedMessage,
        reactivationToken: 'tok-123',
      ),
    );
    // Fail reactivation so the flow stops on the login screen (no HomePage nav).
    when(() => repository.reactivateAccount('tok-123')).thenThrow(
      AuthException(
        'This reactivation link has expired. Please sign in again to get a fresh one.',
        statusCode: 401,
      ),
    );

    await pumpLogin(tester);
    await submitLogin(tester);

    await tester.tap(find.text('Reactivate my account'));
    await tester.pumpAndSettle();

    verify(() => repository.reactivateAccount('tok-123')).called(1);
    // Expired token surfaces a clear message and keeps the user on login.
    expect(find.textContaining('expired'), findsOneWidget);
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('declining the prompt discards the token and never reactivates', (
    tester,
  ) async {
    when(() => repository.login(any(), any())).thenThrow(
      AccountDeactivatedException(
        deactivatedMessage,
        reactivationToken: 'tok-123',
      ),
    );

    await pumpLogin(tester);
    await submitLogin(tester);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();

    expect(find.text('Reactivate my account'), findsNothing);
    verifyNever(() => repository.reactivateAccount(any()));
    expect(find.byType(LoginPage), findsOneWidget);
  });
}
