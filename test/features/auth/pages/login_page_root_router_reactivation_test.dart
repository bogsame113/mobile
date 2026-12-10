import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/auth/pages/login_page.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

/// Reproduces the app's real cold-start login path: LoginPage is rendered by the
/// root `home:` BlocBuilder (as in main.dart), so AuthLoadingState swaps it out
/// for a splash frame mid-login and a fresh LoginPage is re-mounted when the
/// deactivated state arrives. The re-mounted BlocConsumer never fires its
/// listener for that already-current state, so the prompt must be driven from
/// LoginPage's first-frame handler instead.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const deactivatedMessage =
      'This account is deactivated. Reactivate it to carry on where you left off.';

  late MockAuthRepository repository;

  setUp(() {
    repository = MockAuthRepository();
    // Cold start resolves to unauthenticated → the root router shows LoginPage.
    when(() => repository.validateStoredToken()).thenAnswer((_) async => null);
  });

  Future<void> pumpRootRouter(WidgetTester tester) async {
    await tester.pumpWidget(
      BlocProvider<AuthBloc>(
        create:
            (_) =>
                AuthBloc(authRepository: repository)
                  ..add(AuthCheckStatusEvent()),
        child: MaterialApp(
          home: BlocBuilder<AuthBloc, AuthState>(
            builder: (context, state) {
              if (state is AuthAuthenticatedState) {
                return const Scaffold(body: Text('HOME'));
              } else if (state is AuthUnauthenticatedState ||
                  state is AuthErrorState ||
                  state is AuthAccountDeactivatedState ||
                  state is AuthReactivationFailedState) {
                return const LoginPage();
              }
              return const Scaffold(body: Text('SPLASH'));
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> acceptEula(WidgetTester tester) async {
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
  }

  testWidgets(
    'cold-start deactivated login shows the prompt despite the splash-frame remount',
    (tester) async {
      when(() => repository.login(any(), any())).thenAnswer((_) async {
        // Real latency so an AuthLoadingState frame renders (splash), disposing
        // the original LoginPage before the deactivated state arrives.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        throw AccountDeactivatedException(
          deactivatedMessage,
          reactivationToken: 'tok-123',
        );
      });

      await pumpRootRouter(tester);
      expect(find.byType(LoginPage), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField).first,
        'user@veryfyd.com',
      );
      await tester.enterText(
        find.byType(TextFormField).last,
        'correct-password',
      );
      await acceptEula(tester);
      await tester.ensureVisible(find.text('Connect'));
      await tester.tap(find.text('Connect'));

      // Loading frame: the root router swaps LoginPage out for the splash screen.
      await tester.pump();
      await tester.pump();
      expect(find.text('SPLASH'), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);

      // Login completes with the 409 → LoginPage is re-mounted onto the
      // deactivated state, and its first-frame handler shows the prompt.
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.text('Reactivate my account'), findsOneWidget);
    },
  );

  testWidgets(
    'cold-start wrong password shows the credentials dialog despite the splash remount',
    (tester) async {
      // The same re-mount mechanism must not swallow the ordinary 401 credentials
      // error on the root-router path.
      when(() => repository.login(any(), any())).thenAnswer((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        throw AuthException('Invalid credentials', statusCode: 401);
      });

      await pumpRootRouter(tester);
      expect(find.byType(LoginPage), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField).first,
        'user@veryfyd.com',
      );
      await tester.enterText(find.byType(TextFormField).last, 'wrong-password');
      await acceptEula(tester);
      await tester.ensureVisible(find.text('Connect'));
      await tester.tap(find.text('Connect'));

      await tester.pump();
      await tester.pump();
      expect(find.text('SPLASH'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 80));
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.text('Email or password is incorrect.'), findsOneWidget);
      expect(find.text('Reactivate my account'), findsNothing);
    },
  );
}
