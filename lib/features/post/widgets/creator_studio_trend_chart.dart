import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:veryfyd/features/post/models/creator_studio_trend.dart';

/// One line of the trend chart.
class TrendSeries {
  const TrendSeries({
    required this.label,
    required this.color,
    required this.valueOf,
  });

  final String label;
  final Color color;
  final num Function(CreatorStudioTrendPoint point) valueOf;
}

/// Views, reactions, comments and shares of the creator's posts over their
/// publish dates, as smooth lines on a gridded dark chart.
class CreatorStudioTrendChart extends StatelessWidget {
  const CreatorStudioTrendChart({
    super.key,
    required this.points,
    required this.gridColor,
    required this.labelColor,
    this.height = 200,
  });

  static final List<TrendSeries> series = [
    TrendSeries(
      label: 'Views',
      color: const Color(0xFF73BF69),
      valueOf: (p) => p.views,
    ),
    TrendSeries(
      label: 'Reactions',
      color: const Color(0xFFF2CC0C),
      valueOf: (p) => p.reactions,
    ),
    TrendSeries(
      label: 'Comments',
      color: const Color(0xFF8AB8FF),
      valueOf: (p) => p.comments,
    ),
    TrendSeries(
      label: 'Shares',
      color: const Color(0xFFB877D9),
      valueOf: (p) => p.shares,
    ),
  ];

  final List<CreatorStudioTrendPoint> points;
  final Color gridColor;
  final Color labelColor;
  final double height;

  /// Rounds [value] up to a tidy axis maximum (1, 2, 5 or 10 times a power of
  /// ten), so the grid lines land on readable numbers.
  @visibleForTesting
  static int niceAxisMax(num value) {
    if (value <= 4) return 4;
    final magnitude = math.pow(10, (math.log(value) / math.ln10).floor());
    for (final factor in const [1, 2, 4, 5, 10]) {
      final candidate = (factor * magnitude).toInt();
      if (candidate >= value) return candidate;
    }
    return (10 * magnitude).toInt();
  }

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            'Publish a few more posts to see your trend.',
            style: TextStyle(color: labelColor, fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _TrendPainter(
              points: points,
              series: series,
              gridColor: gridColor,
              labelColor: labelColor,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            for (final line in series)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 3,
                    decoration: BoxDecoration(
                      color: line.color,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    line.label,
                    style: TextStyle(color: labelColor, fontSize: 12),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.points,
    required this.series,
    required this.gridColor,
    required this.labelColor,
  });

  final List<CreatorStudioTrendPoint> points;
  final List<TrendSeries> series;
  final Color gridColor;
  final Color labelColor;

  static const double _leftGutter = 34;
  static const double _bottomGutter = 22;
  static const double _topPadding = 8;
  static const double _rightPadding = 10;
  static const int _horizontalLines = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(
      _leftGutter,
      _topPadding,
      size.width - _rightPadding,
      size.height - _bottomGutter,
    );
    if (plot.width <= 0 || plot.height <= 0) return;

    var highest = 0.0;
    for (final line in series) {
      for (final point in points) {
        highest = math.max(highest, line.valueOf(point).toDouble());
      }
    }
    final axisMax = CreatorStudioTrendChart.niceAxisMax(highest).toDouble();

    _paintGrid(canvas, plot, axisMax);
    _paintDateLabels(canvas, plot);

    final firstMs = points.first.date.millisecondsSinceEpoch.toDouble();
    final spanMs = math.max(
      1.0,
      points.last.date.millisecondsSinceEpoch.toDouble() - firstMs,
    );
    final sameInstant =
        points.last.date.millisecondsSinceEpoch ==
        points.first.date.millisecondsSinceEpoch;

    double xFor(int index) {
      if (sameInstant) {
        return plot.left + plot.width * index / (points.length - 1);
      }
      final t = (points[index].date.millisecondsSinceEpoch - firstMs) / spanMs;
      return plot.left + plot.width * t;
    }

    double yFor(num value) =>
        plot.bottom - plot.height * (value.toDouble() / axisMax);

    for (final line in series.reversed) {
      final offsets = [
        for (var i = 0; i < points.length; i++)
          Offset(xFor(i), yFor(line.valueOf(points[i]))),
      ];
      _paintLine(canvas, offsets, line.color);
    }
  }

  void _paintGrid(Canvas canvas, Rect plot, double axisMax) {
    final gridPaint =
        Paint()
          ..color = gridColor
          ..strokeWidth = 1;

    for (var i = 0; i <= _horizontalLines; i++) {
      final y = plot.bottom - plot.height * i / _horizontalLines;
      _dashedLine(canvas, Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      final value = axisMax * i / _horizontalLines;
      _text(
        canvas,
        _compact(value),
        Offset(plot.left - 6, y),
        alignRight: true,
        verticalCenter: true,
      );
    }

    // Vertical guides, evenly spaced like the date labels.
    const guides = 4;
    for (var i = 0; i <= guides; i++) {
      final x = plot.left + plot.width * i / guides;
      _dashedLine(canvas, Offset(x, plot.top), Offset(x, plot.bottom), gridPaint);
    }
  }

  void _paintDateLabels(Canvas canvas, Rect plot) {
    const guides = 4;
    final firstMs = points.first.date.millisecondsSinceEpoch;
    final lastMs = points.last.date.millisecondsSinceEpoch;
    final format = DateFormat('MMM d');

    for (var i = 0; i <= guides; i++) {
      final ms = firstMs + ((lastMs - firstMs) * i / guides).round();
      final x = plot.left + plot.width * i / guides;
      _text(
        canvas,
        format.format(DateTime.fromMillisecondsSinceEpoch(ms).toLocal()),
        Offset(x, plot.bottom + 6),
        centerX: true,
      );
    }
  }

  /// Smooth line: each segment is a cubic with horizontal tangents at both
  /// ends, which never overshoots the data the way a spline can.
  void _paintLine(Canvas canvas, List<Offset> offsets, Color color) {
    final path = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (var i = 1; i < offsets.length; i++) {
      final a = offsets[i - 1];
      final b = offsets[i];
      final midX = (a.dx + b.dx) / 2;
      path.cubicTo(midX, a.dy, midX, b.dy, b.dx, b.dy);
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );

    final dot = Paint()..color = color;
    for (final offset in offsets) {
      canvas.drawCircle(offset, 2.6, dot);
    }
  }

  void _dashedLine(Canvas canvas, Offset from, Offset to, Paint paint) {
    const dash = 4.0;
    const gap = 4.0;
    final total = (to - from).distance;
    if (total <= 0) return;
    final direction = (to - from) / total;
    var travelled = 0.0;
    while (travelled < total) {
      final start = from + direction * travelled;
      final end = from + direction * math.min(travelled + dash, total);
      canvas.drawLine(start, end, paint);
      travelled += dash + gap;
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Offset anchor, {
    bool alignRight = false,
    bool centerX = false,
    bool verticalCenter = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: labelColor, fontSize: 11),
      ),
      textDirection: ui.TextDirection.ltr,
      maxLines: 1,
    )..layout();

    var dx = anchor.dx;
    if (alignRight) dx -= painter.width;
    if (centerX) dx -= painter.width / 2;
    final dy = verticalCenter ? anchor.dy - painter.height / 2 : anchor.dy;
    painter.paint(canvas, Offset(dx, dy));
  }

  static String _compact(double value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(value % 1000000 == 0 ? 0 : 1)}M';
    }
    if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(value % 1000 == 0 ? 0 : 1)}k';
    }
    return value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toStringAsFixed(1);
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.labelColor != labelColor;
  }
}
