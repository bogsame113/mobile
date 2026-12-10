import 'package:flutter/material.dart';

/// A gear that turns, for work that has no steady measure (optimizing a video).
/// It only shows that the app is busy; it says nothing about how far along the
/// work is, so a real percent is shown beside it when there is one.
class SpinningGear extends StatefulWidget {
  final double size;
  final Color color;

  const SpinningGear({super.key, this.size = 28, this.color = Colors.white});

  @override
  State<SpinningGear> createState() => _SpinningGearState();
}

class _SpinningGearState extends State<SpinningGear>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _controller,
      child: Icon(Icons.settings, size: widget.size, color: widget.color),
    );
  }
}
