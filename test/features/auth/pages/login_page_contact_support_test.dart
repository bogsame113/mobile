import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/pages/login_page.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpLogin(
    WidgetTester tester, {
    Future<bool> Function(Uri uri)? launcher,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        routes: {
          '/reset-password':
              (_) => const Scaffold(body: Text('Reset password page')),
        },
        home: BlocProvider<AuthBloc>(
          create: (_) => AuthBloc(authRepository: MockAuthRepository()),
          child: LoginPage(launchUrlOverride: launcher),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Contact Support'));
    await tester.pumpAndSettle();
  }

  testWidgets('contact support is available before authentication and uses the shared address', (tester) async {
    await pumpLogin(tester);

    expect(find.text('Contact Support'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);

    await tester.tap(find.text('Contact Support'));
    await tester.pumpAndSettle();

    expect(find.textContaining('support@veryfyd.com'), findsOneWidget);
    await tester.tap(find.text('Copy support email'));
    await tester.pumpAndSettle();

    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    expect(clipboard?.text, 'support@veryfyd.com');
  });

  testWidgets('reset password action is directly below Connect', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    await pumpLogin(tester);
    await tester.ensureVisible(find.text('Connect'));
    await tester.pumpAndSettle();

    final connectBottom = tester.getBottomLeft(find.text('Connect')).dy;
    final troubleTop =
        tester.getTopLeft(find.text('Having trouble signing in?')).dy;
    final resetTop = tester.getTopLeft(find.text('Reset Password')).dy;

    expect(troubleTop, greaterThan(connectBottom));
    expect(resetTop, greaterThan(connectBottom));
    expect(find.text('Reset Password'), findsOneWidget);

    await tester.tap(find.text('Reset Password'));
    await tester.pumpAndSettle();
    expect(find.text('Reset password page'), findsOneWidget);
  });

  testWidgets('contact support offers copy fallback when no email app is available', (tester) async {
    Uri? launchedUri;
    await pumpLogin(
      tester,
      launcher: (uri) async {
        launchedUri = uri;
        return false;
      },
    );

    await tester.tap(find.text('Contact Support'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Email support'));
    await tester.pumpAndSettle();

    expect(launchedUri?.scheme, 'mailto');
    expect(launchedUri?.path, 'support@veryfyd.com');
    expect(find.text('No email app available'), findsOneWidget);
    expect(find.text('Copy support email'), findsNWidgets(2));
  });
}
