// test/features/group/trust_score_gauge_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/group/widgets/analytics/trust_score_gauge.dart';

void main() {
  group('TrustScoreGaugePainter.shouldRepaint', () {
    const arc = Color(0xFF00A651);
    const track = Color(0xFFEEEEEE);

    test('repaints when the percentage changes', () {
      final a = TrustScoreGaugePainter(percent: 40, arcColor: arc, trackColor: track);
      final b = TrustScoreGaugePainter(percent: 67, arcColor: arc, trackColor: track);
      expect(b.shouldRepaint(a), isTrue);
    });

    test('repaints when a color changes (dark-mode flip)', () {
      final a = TrustScoreGaugePainter(percent: 40, arcColor: arc, trackColor: track);
      final b = TrustScoreGaugePainter(
        percent: 40,
        arcColor: const Color(0xFF00C853),
        trackColor: track,
      );
      expect(b.shouldRepaint(a), isTrue);
    });

    test('does not repaint when nothing changes', () {
      final a = TrustScoreGaugePainter(percent: 40, arcColor: arc, trackColor: track);
      final b = TrustScoreGaugePainter(percent: 40, arcColor: arc, trackColor: track);
      expect(b.shouldRepaint(a), isFalse);
    });
  });

  testWidgets('TrustScoreGauge renders without throwing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Center(child: TrustScoreGauge(percent: 67.2)))),
    );
    expect(find.byType(TrustScoreGauge), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
