import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/widgets/spinning_gear.dart';

void main() {
  testWidgets('the gear turns while it is shown', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Center(child: SpinningGear()))),
    );

    // The app has other rotation widgets; ask only the gear's own.
    double turns() =>
        tester
            .widget<RotationTransition>(
              find.descendant(
                of: find.byType(SpinningGear),
                matching: find.byType(RotationTransition),
              ),
            )
            .turns
            .value;

    final before = turns();
    await tester.pump(const Duration(milliseconds: 750));
    final after = turns();

    expect(find.byIcon(Icons.settings), findsOneWidget);
    expect(after, isNot(before));
  });

  testWidgets('it stops cleanly when removed', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Center(child: SpinningGear()))),
    );
    await tester.pump(const Duration(milliseconds: 200));

    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    expect(find.byType(SpinningGear), findsNothing);
  });
}
