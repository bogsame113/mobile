import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/models/creator_studio_trend.dart';
import 'package:veryfyd/features/post/widgets/creator_studio_trend_chart.dart';

CreatorStudioTrendPoint _point(int day, int views, int reactions) {
  return CreatorStudioTrendPoint(
    date: DateTime(2026, 10, day),
    views: views,
    reactions: reactions,
    comments: 1,
    shares: 0,
  );
}

void main() {
  Widget host(List<CreatorStudioTrendPoint> points) => MaterialApp(
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: CreatorStudioTrendChart(
          points: points,
          gridColor: Colors.white24,
          labelColor: Colors.white70,
        ),
      ),
    ),
  );

  group('niceAxisMax', () {
    test('rounds up to a readable maximum', () {
      expect(CreatorStudioTrendChart.niceAxisMax(0), 4);
      expect(CreatorStudioTrendChart.niceAxisMax(3), 4);
      expect(CreatorStudioTrendChart.niceAxisMax(24), 40);
      expect(CreatorStudioTrendChart.niceAxisMax(100), 100);
      expect(CreatorStudioTrendChart.niceAxisMax(101), 200);
      expect(CreatorStudioTrendChart.niceAxisMax(730), 1000);
    });

    test('never returns less than the value', () {
      for (final value in [5, 9, 11, 19, 33, 49, 51, 99, 450, 5001]) {
        expect(
          CreatorStudioTrendChart.niceAxisMax(value),
          greaterThanOrEqualTo(value),
        );
      }
    });
  });

  testWidgets('draws a chart with a legend for four lines', (tester) async {
    await tester.pumpWidget(
      host([_point(1, 5, 1), _point(5, 40, 8), _point(9, 12, 3)]),
    );

    expect(find.byType(CustomPaint), findsWidgets);
    for (final label in ['Views', 'Reactions', 'Comments', 'Shares']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('asks for more posts when there is nothing to draw', (
    tester,
  ) async {
    await tester.pumpWidget(host([_point(1, 5, 1)]));

    expect(find.textContaining('Publish a few more posts'), findsOneWidget);
    expect(find.text('Views'), findsNothing);
  });

  testWidgets('copes with posts published at the same moment', (tester) async {
    await tester.pumpWidget(host([_point(3, 5, 1), _point(3, 9, 2)]));

    expect(tester.takeException(), isNull);
  });
}
