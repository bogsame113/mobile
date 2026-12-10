import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/auth/widgets/session_expired_dialog.dart';

void main() {
  testWidgets('shows default copy', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SessionExpiredDialog())));
    expect(find.text('Session Expired'), findsOneWidget);
    expect(find.text('Your session has expired. Please log in again.'), findsOneWidget);
  });

  testWidgets('shows inactivity copy when provided', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SessionExpiredDialog(
            title: 'Signed out',
            message: 'You were signed out due to inactivity. Please sign in again.',
          ),
        ),
      ),
    );
    expect(find.text('Signed out'), findsOneWidget);
    expect(
      find.text('You were signed out due to inactivity. Please sign in again.'),
      findsOneWidget,
    );
  });
}
