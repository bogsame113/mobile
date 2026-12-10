import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/widgets/gold_progress_bar.dart';

void main() {
  Widget host(Widget bar) => MaterialApp(
    home: Scaffold(
      body: Center(child: SizedBox(width: 300, child: bar)),
    ),
  );

  FractionallySizedBox playedFill(WidgetTester tester) {
    // The played fill is the last fractional box in the bar.
    return tester
        .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
        .where((box) => box.heightFactor == null)
        .last;
  }

  testWidgets('fills the bar to the played fraction', (tester) async {
    await tester.pumpWidget(host(const GoldProgressBar(progress: 0.7)));

    expect(playedFill(tester).widthFactor, closeTo(0.7, 0.0001));
  });

  testWidgets('shows no fill at the start', (tester) async {
    await tester.pumpWidget(host(const GoldProgressBar(progress: 0)));

    final fills = tester
        .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
        .where((box) => box.heightFactor == null);
    expect(fills, isEmpty);
  });

  testWidgets('clamps out of range and non finite progress', (tester) async {
    await tester.pumpWidget(host(const GoldProgressBar(progress: 3)));
    expect(playedFill(tester).widthFactor, 1.0);

    await tester.pumpWidget(host(GoldProgressBar(progress: double.nan)));
    expect(
      tester
          .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
          .where((box) => box.heightFactor == null),
      isEmpty,
    );
  });

  testWidgets('tapping reports the position as a fraction of the width', (
    tester,
  ) async {
    final scrubbed = <double>[];
    final ended = <double>[];
    var started = 0;

    await tester.pumpWidget(
      host(
        GoldProgressBar(
          progress: 0.1,
          onScrubStart: () => started++,
          onScrub: scrubbed.add,
          onScrubEnd: ended.add,
        ),
      ),
    );

    final left = tester.getTopLeft(find.byType(GoldProgressBar)).dx;
    await tester.tapAt(Offset(left + 150, 300));
    await tester.pump(const Duration(milliseconds: 400));

    expect(started, 1);
    expect(scrubbed.single, closeTo(0.5, 0.02));
    expect(ended.single, closeTo(0.5, 0.02));
  });

  testWidgets('dragging reports every position until it ends', (tester) async {
    final scrubbed = <double>[];
    final ended = <double>[];

    await tester.pumpWidget(
      host(
        GoldProgressBar(
          progress: 0,
          onScrubStart: () {},
          onScrub: scrubbed.add,
          onScrubEnd: ended.add,
        ),
      ),
    );

    final center = tester.getCenter(find.byType(GoldProgressBar));
    final gesture = await tester.startGesture(
      Offset(center.dx - 100, center.dy),
    );
    for (var i = 0; i < 5; i++) {
      await gesture.moveBy(const Offset(30, 0));
    }
    await gesture.up();
    await tester.pump();

    expect(scrubbed.length, greaterThanOrEqualTo(2));
    expect(scrubbed.last, greaterThan(scrubbed.first));
    expect(ended, hasLength(1));
  });

  testWidgets('without scrub callbacks it only shows progress', (tester) async {
    await tester.pumpWidget(host(const GoldProgressBar(progress: 0.5)));

    expect(
      find.descendant(
        of: find.byType(GoldProgressBar),
        matching: find.byType(GestureDetector),
      ),
      findsNothing,
    );
  });
}
