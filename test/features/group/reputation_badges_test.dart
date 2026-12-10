// test/features/group/reputation_badges_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/group/widgets/reputation_badges.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('NetScorePill shows the score', (tester) async {
    await tester.pumpWidget(_wrap(const NetScorePill(netScore: 128)));
    expect(find.text('128'), findsOneWidget);
  });

  testWidgets('RankBubble shows number for rank 2 and crown icon for rank 1', (tester) async {
    await tester.pumpWidget(_wrap(const RankBubble(rank: 2)));
    expect(find.text('2'), findsOneWidget);

    await tester.pumpWidget(_wrap(const RankBubble(rank: 1)));
    expect(find.byIcon(Icons.workspace_premium), findsOneWidget);
  });

  testWidgets('VerifiedTick renders the verified icon', (tester) async {
    await tester.pumpWidget(_wrap(const VerifiedTick()));
    expect(find.byIcon(Icons.verified), findsOneWidget);
  });
}
