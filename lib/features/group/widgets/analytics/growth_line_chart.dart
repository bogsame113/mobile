import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/group/models/group_analytics_model.dart';

/// Member-growth chart: new-join bars (left axis) + cumulative-members line.
class GrowthLineChart extends StatelessWidget {
  final List<GrowthPoint> series;
  final double height;

  const GrowthLineChart({super.key, required this.series, this.height = 180});

  @override
  Widget build(BuildContext context) {
    final lineColor = AppColors.getPrimary(context);
    final barColor = AppColors.getPrimary(context).withValues(alpha: 0.22);
    final axisColor = AppColors.getDivider(context);

    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: GrowthLineChartPainter(
          series: series,
          lineColor: lineColor,
          barColor: barColor,
          axisColor: axisColor,
        ),
      ),
    );
  }
}

class GrowthLineChartPainter extends CustomPainter {
  final List<GrowthPoint> series;
  final Color lineColor;
  final Color barColor;
  final Color axisColor;

  GrowthLineChartPainter({
    required this.series,
    required this.lineColor,
    required this.barColor,
    required this.axisColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 8.0;
    const rightPad = 8.0;
    const topPad = 12.0;
    const bottomPad = 12.0;
    final chartW = size.width - leftPad - rightPad;
    final chartH = size.height - topPad - bottomPad;
    final baseline = size.height - bottomPad;

    final axisPaint =
        Paint()
          ..color = axisColor
          ..strokeWidth = 1;
    canvas.drawLine(Offset(leftPad, baseline), Offset(size.width - rightPad, baseline), axisPaint);

    if (series.isEmpty) return;

    final maxNew = series.fold<int>(1, (m, p) => p.newMembers > m ? p.newMembers : m);
    final maxCum = series.fold<int>(1, (m, p) => p.cumulativeMembers > m ? p.cumulativeMembers : m);
    final n = series.length;
    final slot = chartW / n;
    final barW = slot * 0.5;

    // New-join bars.
    final barPaint = Paint()..color = barColor;
    for (var i = 0; i < n; i++) {
      final h = (series[i].newMembers / maxNew) * chartH;
      final cx = leftPad + slot * i + slot / 2;
      final r = Rect.fromLTWH(cx - barW / 2, baseline - h, barW, h);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)), barPaint);
    }

    // Cumulative-members line.
    final linePaint =
        Paint()
          ..color = lineColor
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
    final dotPaint = Paint()..color = lineColor;

    final path = Path();
    for (var i = 0; i < n; i++) {
      final cx = leftPad + slot * i + slot / 2;
      final cy = baseline - (series[i].cumulativeMembers / maxCum) * chartH;
      if (i == 0) {
        path.moveTo(cx, cy);
      } else {
        path.lineTo(cx, cy);
      }
      canvas.drawCircle(Offset(cx, cy), 3, dotPaint);
    }
    canvas.drawPath(path, linePaint);
  }

  @override
  bool shouldRepaint(covariant GrowthLineChartPainter oldDelegate) {
    return oldDelegate.series != series ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.barColor != barColor ||
        oldDelegate.axisColor != axisColor;
  }
}
