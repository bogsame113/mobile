// test/features/group/top_contributions_section_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/group/widgets/top_contributions_section.dart';

void main() {
  testWidgets('renders nothing when there are no contributions', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: TopContributionsSection(contributions: [], isVerified: false)),
      ),
    );

    expect(find.text('Top contributions'), findsNothing);
  });
}
