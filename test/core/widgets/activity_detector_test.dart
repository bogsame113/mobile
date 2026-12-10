import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/widgets/activity_detector.dart';

void main() {
  testWidgets('calls onInteraction when the child is tapped', (tester) async {
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityDetector(
          onInteraction: () => count++,
          child: const Center(child: Text('tap me')),
        ),
      ),
    );

    await tester.tap(find.text('tap me'));
    await tester.pump();

    expect(count, 1);
  });
}
