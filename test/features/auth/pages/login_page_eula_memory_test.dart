import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/pages/login_page.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/legal/pages/eula_page.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpLogin(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<AuthBloc>(
          create: (_) => AuthBloc(authRepository: MockAuthRepository()),
          child: const LoginPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool eulaTicked(WidgetTester tester) =>
      tester.widget<Checkbox>(find.byType(Checkbox).last).value ?? false;

  bool connectEnabled(WidgetTester tester) =>
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Connect'),
          )
          .onPressed !=
      null;

  Future<void> agreeToEula(WidgetTester tester) async {
    await tester.tap(find.text('I agree to the End User License Agreement'));
    await tester.pumpAndSettle();
    // Agree is only enabled once the whole agreement has been scrolled.
    for (var i = 0; i < 6; i++) {
      await tester.drag(
        find.byType(SingleChildScrollView).last,
        const Offset(0, -3000),
      );
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Agree'));
    await tester.pumpAndSettle();
  }

  testWidgets('the EULA box is not ticked the first time', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpLogin(tester);

    expect(eulaTicked(tester), isFalse);
    expect(connectEnabled(tester), isFalse);
  });

  testWidgets('the checkbox accepts directly and can revoke acceptance', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpLogin(tester);
    final checkbox = find.byType(Checkbox).last;
    await tester.ensureVisible(checkbox);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    expect(find.byType(EulaPage), findsNothing);
    expect(eulaTicked(tester), isTrue);
    expect(connectEnabled(tester), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('eula_accepted'), isTrue);

    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    expect(eulaTicked(tester), isFalse);
    expect(connectEnabled(tester), isFalse);
    expect(prefs.getBool('eula_accepted'), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpLogin(tester);
    expect(eulaTicked(tester), isFalse);
  });

  testWidgets('the agreement text is a yellow link without an underline', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpLogin(tester);
    final link = find.text('I agree to the End User License Agreement');
    final text = tester.widget<Text>(link);
    expect(text.style?.color, AppColors.getPrimary(tester.element(link)));
    expect(text.style?.decoration, isNull);
  });

  testWidgets('an agreement saved on this device is already ticked', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'eula_accepted': true});
    await pumpLogin(tester);

    expect(eulaTicked(tester), isTrue);
    expect(connectEnabled(tester), isTrue);
  });

  testWidgets('agreeing once is remembered for the next login page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await pumpLogin(tester);
    await agreeToEula(tester);

    expect(eulaTicked(tester), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('eula_accepted'), isTrue);

    // The login page is shown again (after logging out, or a new launch).
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpLogin(tester);

    expect(eulaTicked(tester), isTrue);
    expect(connectEnabled(tester), isTrue);
  });

  testWidgets('closing the agreement without agreeing saves nothing', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await pumpLogin(tester);

    await tester.tap(find.text('I agree to the End User License Agreement'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(eulaTicked(tester), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('eula_accepted'), isNull);
  });
}
