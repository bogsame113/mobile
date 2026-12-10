import 'package:flutter/material.dart';

/// A glossy gold pill progress bar: a gold rim, a cream track and a yellow
/// fill with a highlight, used for fullscreen video playback.
///
/// [progress] and [buffered] are 0 to 1. Dragging or tapping reports the
/// position (0 to 1) through [onScrubStart], [onScrub] and [onScrubEnd]; leave
/// them null for a bar that only shows progress.
class GoldProgressBar extends StatelessWidget {
  const GoldProgressBar({
    super.key,
    required this.progress,
    this.buffered = 0,
    this.onScrubStart,
    this.onScrub,
    this.onScrubEnd,
  });

  /// Height of the visible bar.
  static const double barHeight = 3;

  /// Gold rim around the bar. Thin, so a 3 px bar still has a fill.
  static const double rimWidth = 0.5;

  /// Below this height the gloss highlight is left out (it would be a
  /// sub-pixel line).
  static const double glossMinHeight = 8;

  /// Height of the touch area around the bar, so it is easy to grab.
  static const double touchHeight = 32;

  static const Color _rim = Color(0xFFC9970B);
  static const Color _rimLight = Color(0xFFF0C94A);
  static const Color _trackTop = Color(0xFFFFFDE8);
  static const Color _trackBottom = Color(0xFFF7EFBE);
  static const Color _fillTop = Color(0xFFFFE94D);
  static const Color _fillMid = Color(0xFFFFD000);
  static const Color _fillBottom = Color(0xFFFFB400);

  final double progress;
  final double buffered;
  final VoidCallback? onScrubStart;
  final ValueChanged<double>? onScrub;
  final ValueChanged<double>? onScrubEnd;

  bool get _scrubbable => onScrub != null || onScrubEnd != null;

  double _fractionAt(double dx, double width) {
    if (width <= 0) return 0;
    return (dx / width).clamp(0.0, 1.0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final played = progress.isFinite ? progress.clamp(0.0, 1.0) : 0.0;
    final loaded =
        buffered.isFinite ? buffered.clamp(played, 1.0).toDouble() : played;

    return SizedBox(
      height: touchHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final bar = Center(
            child: SizedBox(
              height: barHeight,
              child: _GoldBar(played: played.toDouble(), buffered: loaded),
            ),
          );
          if (!_scrubbable) return bar;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) {
              onScrubStart?.call();
              onScrub?.call(_fractionAt(details.localPosition.dx, width));
            },
            onTapUp: (details) {
              onScrubEnd?.call(_fractionAt(details.localPosition.dx, width));
            },
            onTapCancel: () => onScrubEnd?.call(played.toDouble()),
            onHorizontalDragStart: (_) => onScrubStart?.call(),
            onHorizontalDragUpdate: (details) {
              onScrub?.call(_fractionAt(details.localPosition.dx, width));
            },
            onHorizontalDragEnd: (_) => onScrubEnd?.call(played.toDouble()),
            child: bar,
          );
        },
      ),
    );
  }
}

class _GoldBar extends StatelessWidget {
  const _GoldBar({required this.played, required this.buffered});

  final double played;
  final double buffered;

  bool get _thin => GoldProgressBar.barHeight < GoldProgressBar.glossMinHeight;

  @override
  Widget build(BuildContext context) {
    const radius = GoldProgressBar.barHeight / 2;

    if (_thin) {
      // A rim and a gloss do not fit in a few pixels, so the thin bar is a
      // translucent cream track with a saturated gold fill that glows a
      // little, which keeps it reading as gold rather than as a white line.
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          color: const Color(0x73FFF4C2),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (buffered > played)
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: buffered,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(color: Color(0x80FFE27A)),
                  ),
                ),
              if (played > 0)
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: played,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      boxShadow: [
                        BoxShadow(color: Color(0x99FFC400), blurRadius: 5),
                      ],
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          GoldProgressBar._fillMid,
                          GoldProgressBar._fillBottom,
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [
          BoxShadow(
            color: Color(0x55000000),
            blurRadius: 3,
            offset: Offset(0, 0.5),
          ),
        ],
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [GoldProgressBar._rimLight, GoldProgressBar._rim],
        ),
      ),
      child: Padding(
        // The rim.
        padding: const EdgeInsets.all(GoldProgressBar.rimWidth),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      GoldProgressBar._trackTop,
                      GoldProgressBar._trackBottom,
                    ],
                  ),
                ),
              ),
              if (buffered > played)
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: buffered,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(color: Color(0x40FFD000)),
                  ),
                ),
              if (played > 0)
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: played,
                  child: const _GoldFill(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GoldFill extends StatelessWidget {
  const _GoldFill();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        // Keeps the fill's own rounded end, like the bar it sits in.
        borderRadius: BorderRadius.circular(GoldProgressBar.barHeight / 2),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            GoldProgressBar._fillTop,
            GoldProgressBar._fillMid,
            GoldProgressBar._fillBottom,
          ],
          stops: [0.0, 0.5, 1.0],
        ),
      ),
      child:
          GoldProgressBar.barHeight < GoldProgressBar.glossMinHeight
              ? null
              : Align(
                alignment: Alignment.topCenter,
                child: FractionallySizedBox(
                  heightFactor: 0.38,
                  widthFactor: 0.94,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        GoldProgressBar.barHeight / 2,
                      ),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xB3FFFFFF), Color(0x00FFFFFF)],
                      ),
                    ),
                  ),
                ),
              ),
    );
  }
}
