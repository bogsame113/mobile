import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';

/// Radial gauge showing an aggregate trust-score percentage.
/// First CustomPainter in the repo: colors are resolved in [build] and passed
/// into the painter (paint() has no BuildContext); the painter is reconstructed
/// on every rebuild so a dark-mode toggle re-themes it.
class TrustScoreGauge extends StatelessWidget {
  final double percent;
  final double size;

  const TrustScoreGauge({super.key, required this.percent, this.size = 160});

  @override
  Widget build(BuildContext context) {
    final arcColor = AppColors.getPrimary(context);
    final trackColor = AppColors.getDivider(context);
    final textColor = AppColors.getTextPrimary(context);
    final clamped = percent.clamp(0, 100).toDouble();

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: TrustScoreGaugePainter(
          percent: clamped,
          arcColor: arcColor,
          trackColor: trackColor,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${clamped.toStringAsFixed(0)}%',
                style: TextStyle(color: textColor, fontSize: 30, fontWeight: FontWeight.w800),
              ),
              Text(
                'trust score',
                style: TextStyle(
                  color: AppColors.getTextSecondary(context),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TrustScoreGaugePainter extends CustomPainter {
  final double percent;
  final Color arcColor;
  final Color trackColor;

  // 270-degree gauge starting bottom-left (135 deg) sweeping clockwise.
  static const double _startAngle = math.pi * 0.75;
  static const double _totalSweep = math.pi * 1.5;

  TrustScoreGaugePainter({required this.percent, required this.arcColor, required this.trackColor});

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * 0.12;
    final radius = (size.shortestSide - stroke) / 2;
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = trackColor;

    final arcPaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = arcColor;

    // Background track (full 270-degree arc).
    canvas.drawArc(rect, _startAngle, _totalSweep, false, trackPaint);

    // Foreground arc proportional to percent.
    final fraction = (percent / 100).clamp(0.0, 1.0);
    canvas.drawArc(rect, _startAngle, _totalSweep * fraction, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant TrustScoreGaugePainter oldDelegate) {
    return oldDelegate.percent != percent ||
        oldDelegate.arcColor != arcColor ||
        oldDelegate.trackColor != trackColor;
  }
}
