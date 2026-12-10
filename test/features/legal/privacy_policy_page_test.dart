import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/features/legal/pages/privacy_policy_page.dart';

void main() {
  late ThemeMode previousThemeMode;

  setUp(() {
    previousThemeMode = ThemeService.instance.themeMode;
  });

  tearDown(() async {
    await ThemeService.instance.setThemeMode(previousThemeMode);
  });

  testWidgets('privacy policy uses readable theme-aware text in dark mode', (
    tester,
  ) async {
    await ThemeService.instance.setThemeMode(ThemeMode.dark);
    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData.dark(),
        home: PrivacyPolicyPage(onAgree: () {}),
      ),
    );

    final context = tester.element(find.byType(PrivacyPolicyPage));
    final expectedColor = AppColors.getTextPrimary(context);
    final appBarTitle = tester.widget<Text>(find.text('Privacy Policy'));
    final contentTitle = tester.widget<Text>(find.text('Data Privacy Policy'));
    final policyBody = tester.widget<Text>(
      find.textContaining('The Republic Act 10173'),
    );

    expect(appBarTitle.style?.color, expectedColor);
    expect(contentTitle.style?.color, expectedColor);
    expect(policyBody.style?.color, expectedColor);
    expect(policyBody.style?.fontSize, 16);
    expect(policyBody.style?.height, 1.6);
    expect(policyBody.textAlign, isNot(TextAlign.justify));
    expect(expectedColor.computeLuminance(), greaterThan(0.5));

    final agreeButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Agree'),
    );
    expect(agreeButton.onPressed, isNull);
    final background = agreeButton.style!.backgroundColor!.resolve({})!;
    final foreground = agreeButton.style!.foregroundColor!.resolve({})!;
    expect(_contrastRatio(foreground, background), greaterThanOrEqualTo(4.5));

    await tester.scrollUntilVisible(
      find.textContaining('By agreeing to this Privacy Policy'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -1000));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Agree'))
          .onPressed,
      isNotNull,
    );
  });
}

double _contrastRatio(Color foreground, Color background) {
  final lighter =
      foreground.computeLuminance() > background.computeLuminance()
          ? foreground
          : background;
  final darker = lighter == foreground ? background : foreground;
  return (lighter.computeLuminance() + 0.05) /
      (darker.computeLuminance() + 0.05);
}
