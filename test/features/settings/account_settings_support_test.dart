import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/features/settings/pages/account_settings_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpSettings(WidgetTester tester, {Future<bool> Function(Uri uri)? launcher}) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeService>.value(
        value: ThemeService.instance,
        child: MaterialApp(home: AccountSettingsPage(launchUrlOverride: launcher)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('exposes the monitored support contact from Account Settings', (tester) async {
    await pumpSettings(tester);

    expect(find.text('Help & Support'), findsOneWidget);
    await tester.tap(find.text('Help & Support'));
    await tester.pumpAndSettle();

    expect(find.textContaining('support@veryfyd.com'), findsOneWidget);
    expect(find.text('Email support'), findsOneWidget);
    expect(find.text('Copy support email'), findsOneWidget);

    await tester.tap(find.text('Copy support email'));
    await tester.pumpAndSettle();
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    expect(clipboard?.text, 'support@veryfyd.com');
    expect(find.text('Support email copied.'), findsOneWidget);
  });

  testWidgets('offers copy fallback when no email application can open', (tester) async {
    Uri? launchedUri;
    await pumpSettings(
      tester,
      launcher: (uri) async {
        launchedUri = uri;
        return false;
      },
    );

    await tester.tap(find.text('Help & Support'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Email support'));
    await tester.pumpAndSettle();

    expect(launchedUri?.scheme, 'mailto');
    expect(launchedUri?.path, 'support@veryfyd.com');
    expect(find.text('No email app available'), findsOneWidget);
    expect(find.text('Copy support email'), findsNWidgets(2));

    await tester.tap(find.text('Copy support email').last);
    await tester.pumpAndSettle();
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    expect(clipboard?.text, 'support@veryfyd.com');
    expect(find.text('Support email copied.'), findsOneWidget);
  });

  testWidgets('offers the same fallback when launching email throws', (tester) async {
    await pumpSettings(tester, launcher: (_) async => throw PlatformException(code: 'unavailable'));

    await tester.tap(find.text('Help & Support'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Email support'));
    await tester.pumpAndSettle();

    expect(find.text('No email app available'), findsOneWidget);
    expect(find.textContaining('support@veryfyd.com'), findsNWidgets(2));
  });
}
