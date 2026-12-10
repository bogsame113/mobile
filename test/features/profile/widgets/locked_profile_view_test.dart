import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/profile/widgets/locked_profile_view.dart';

void _ignoreExpectedAssetError(WidgetTester tester) {
  final exception = tester.takeException();
  if (exception != null) {
    expect(
      exception.toString(),
      contains('Unable to load asset'),
      reason: 'The locked profile illustration should fall back cleanly in tests',
    );
  }
}

void main() {
  testWidgets('renders a locked private profile state', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LockedProfileView(
            title: 'Profile is private',
            subtitle: 'This account is not available right now.',
            infoNote: 'Minor profiles stay private by default to help keep younger users safe.',
          ),
        ),
      ),
    );
    await tester.pump();
    _ignoreExpectedAssetError(tester);

    expect(find.text('Profile is private'), findsOneWidget);
    expect(find.text('This account is not available right now.'), findsOneWidget);
    expect(find.text('Minor profiles stay private by default to help keep younger users safe.'), findsOneWidget);
    expect(find.textContaining('private unless the owner changes'), findsOneWidget);
    expect(find.text('Go Back'), findsOneWidget);
  });
}
