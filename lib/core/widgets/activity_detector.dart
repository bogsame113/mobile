import 'package:flutter/material.dart';

/// Wraps [child] and calls [onInteraction] on every pointer-down (taps and
/// the start of scrolls/drags). Uses a translucent hit-test so it never
/// swallows gestures from the widgets below it.
class ActivityDetector extends StatelessWidget {
  final VoidCallback onInteraction;
  final Widget child;

  const ActivityDetector({super.key, required this.onInteraction, required this.child});

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => onInteraction(),
      child: child,
    );
  }
}
