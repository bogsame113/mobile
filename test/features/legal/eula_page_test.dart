import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/legal/pages/eula_page.dart';
import 'package:veryfyd/features/legal/pages/privacy_policy_page.dart';

void main() {
  testWidgets('renders the Version 2 EULA content', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: EulaPage()));

    expect(find.text('End User License Agreement'), findsOneWidget);
    expect(find.text('Veryfyd End User License Agreement'), findsOneWidget);
    expect(
      find.text('Version 2  •  Effective Date: October 5, 2026'),
      findsOneWidget,
    );
    expect(find.text('1. About Veryfyd'), findsOneWidget);
    expect(
      find.text(
        '2. Zero Tolerance for Objectionable Content and Abusive Users',
      ),
      findsOneWidget,
    );
    expect(find.text('22. Contact'), findsOneWidget);

    final introduction = tester.widget<Text>(
      find.text('Version 2  •  Effective Date: October 5, 2026'),
    );
    final legalBody = tester.widget<Text>(
      find.textContaining('including Veryfyd Social and VChat'),
    );
    expect(introduction.style?.fontSize, 16);
    expect(legalBody.style?.fontSize, 16);
    expect(legalBody.style?.height, 1.6);
    expect(legalBody.textAlign, isNot(TextAlign.justify));

    final pageText =
        tester
            .widgetList<Text>(find.byType(Text))
            .map(
              (widget) => widget.data ?? widget.textSpan?.toPlainText() ?? '',
            )
            .join('\n')
            .toLowerCase();

    expect(pageText, contains('five user levels'));
    expect(pageText, contains('data privacy act of 2012'));
    expect(pageText, contains('twenty-four (24) hours'));
    expect(pageText, contains('support@veryfyd.com'));
    expect(pageText, isNot(contains('[insert privacy policy url]')));
  });

  testWidgets('opens the existing in-app Privacy Policy from section 13', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const EulaPage(),
        routes: {'/privacy-policy': (_) => const PrivacyPolicyPage()},
      ),
    );

    await tester.scrollUntilVisible(
      find.byKey(const Key('eulaPrivacyPolicyLink')),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const Key('eulaPrivacyPolicyLink')));
    await tester.pumpAndSettle();

    expect(find.byType(PrivacyPolicyPage), findsOneWidget);
    expect(find.text('Data Privacy Policy'), findsOneWidget);
  });

  testWidgets('enables Agree only after scrolling to the bottom', (
    tester,
  ) async {
    var accepted = false;

    await tester.pumpWidget(
      MaterialApp(
        home: EulaPage(
          onAgree: () {
            accepted = true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final agreeButton = find.widgetWithText(ElevatedButton, 'Agree');
    final button = tester.widget<ElevatedButton>(agreeButton);
    expect(button.onPressed, isNull);

    final background = button.style!.backgroundColor!.resolve({})!;
    final foreground = button.style!.foregroundColor!.resolve({})!;
    expect(background, AppColors.getPrimary(tester.element(agreeButton)));
    expect(_contrastRatio(foreground, background), greaterThanOrEqualTo(4.5));

    await tester.tap(find.text('Agree'));
    await tester.pumpAndSettle();
    expect(accepted, isFalse);
    expect(find.byType(EulaPage), findsOneWidget);

    await tester.scrollUntilVisible(
      find.textContaining('+63 920 226 0721'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -1000));
    await tester.pumpAndSettle();

    expect(tester.widget<ElevatedButton>(agreeButton).onPressed, isNotNull);

    await tester.tap(find.text('Agree'));
    await tester.pumpAndSettle();

    expect(accepted, isTrue);
  });

  testWidgets('keeps the Agree button above the bottom system inset', (
    tester,
  ) async {
    const bottomInset = 34.0;
    tester.view.padding = FakeViewPadding(
      bottom: bottomInset * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetPadding);

    await tester.pumpWidget(MaterialApp(home: EulaPage(onAgree: () {})));
    await tester.pumpAndSettle();

    final agreeButton = find.widgetWithText(ElevatedButton, 'Agree');
    final logicalHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;

    expect(
      tester.getBottomRight(agreeButton).dy,
      lessThanOrEqualTo(logicalHeight - bottomInset),
    );
  });

  testWidgets('opens the email app and phone dialer from Contact links', (
    tester,
  ) async {
    final launchedUris = <Uri>[];

    await tester.pumpWidget(
      MaterialApp(
        home: EulaPage(
          launchUrlOverride: (uri) async {
            launchedUris.add(uri);
            return true;
          },
        ),
      ),
    );

    await tester.scrollUntilVisible(
      find.text('Email: support@veryfyd.com'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Email: support@veryfyd.com'));
    await tester.pump();
    await tester.ensureVisible(find.text('Phone: +63 920 226 0721'));
    await tester.tap(find.text('Phone: +63 920 226 0721'));
    await tester.pump();

    expect(launchedUris, [
      Uri(scheme: 'mailto', path: 'support@veryfyd.com'),
      Uri(scheme: 'tel', path: '+639202260721'),
    ]);
  });

  testWidgets('shows feedback when no contact app is available', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: EulaPage(launchUrlOverride: (_) async => false)),
    );

    await tester.scrollUntilVisible(
      find.text('Email: support@veryfyd.com'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Email: support@veryfyd.com'));
    await tester.pump();

    expect(find.text('No email app is available.'), findsOneWidget);
  });

  testWidgets("offers Don't Agree and reports a declined EULA", (tester) async {
    var agreed = false;
    var declined = false;

    await tester.pumpWidget(
      MaterialApp(
        home: EulaPage(
          onAgree: () => agreed = true,
          onDecline: () => declined = true,
        ),
      ),
    );

    expect(find.text("Don't Agree"), findsOneWidget);
    expect(
      tester
          .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Agree'))
          .onPressed,
      isNull,
    );

    await tester.tap(find.text("Don't Agree"));
    await tester.pump();

    expect(declined, isTrue);
    expect(agreed, isFalse);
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
