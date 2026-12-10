import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/group/models/group_analytics_model.dart';

/// Weekly engagement chart: per-period stacked bars (reactions + comments).
class EngagementBarChart extends StatelessWidget {
  final List<EngagementPoint> trend;
  final double height;

  const EngagementBarChart({super.key, required this.trend, this.height = 180});

  @override
  Widget build(BuildContext context) {
    final reactionsColor = AppColors.getPrimary(context);
    final commentsColor = AppColors.getPrimary(context).withValues(alpha: 0.35);
    final axisColor = AppColors.getDivider(context);

    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: EngagementBarChartPainter(
          trend: trend,
          reactionsColor: reactionsColor,
          commentsColor: commentsColor,
          axisColor: axisColor,
        ),
      ),
    );
  }
}

class EngagementBarChartPainter extends CustomPainter {
  final List<EngagementPoint> trend;
  final Color reactionsColor;
  final Color commentsColor;
  final Color axisColor;

  EngagementBarChartPainter({
    required this.trend,
    required this.reactionsColor,
    required this.commentsColor,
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

    if (trend.isEmpty) return;

    final maxTotal = trend.fold<int>(
      1,
      (m, p) => (p.reactions + p.comments) > m ? (p.reactions + p.comments) : m,
    );
    final n = trend.length;
    final slot = chartW / n;
    final barW = slot * 0.55;

    final reactionsPaint = Paint()..color = reactionsColor;
    final commentsPaint = Paint()..color = commentsColor;

    for (var i = 0; i < n; i++) {
      final p = trend[i];
      final cx = leftPad + slot * i + slot / 2;
      final left = cx - barW / 2;

      final reactionsH = (p.reactions / maxTotal) * chartH;
      final commentsH = (p.comments / maxTotal) * chartH;

      // Reactions segment (bottom).
      final rRect = Rect.fromLTWH(left, baseline - reactionsH, barW, reactionsH);
      canvas.drawRRect(RRect.fromRectAndRadius(rRect, const Radius.circular(3)), reactionsPaint);

      // Comments segment stacked on top.
      final cRect = Rect.fromLTWH(left, baseline - reactionsH - commentsH, barW, commentsH);
      canvas.drawRRect(RRect.fromRectAndRadius(cRect, const Radius.circular(3)), commentsPaint);
    }
  }

  @override
  bool shouldRepaint(covariant EngagementBarChartPainter oldDelegate) {
    return oldDelegate.trend != trend ||
        oldDelegate.reactionsColor != reactionsColor ||
        oldDelegate.commentsColor != commentsColor ||
        oldDelegate.axisColor != axisColor;
  }
}
