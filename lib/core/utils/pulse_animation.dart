import 'package:flutter/widgets.dart';

extension PulseWhile on AnimationController {
  /// Runs this controller back and forth only while [active], and stops it
  /// otherwise.
  ///
  /// A controller that repeats keeps the engine drawing a new frame sixty times
  /// a second for as long as it lives, even when what it moves is not on
  /// screen. The bell and the scroll-to-top arrow only move when there is
  /// something to show (an unread count, a long scroll), so they only run then.
  void pulseWhile(bool active) {
    if (active) {
      if (!isAnimating) repeat(reverse: true);
    } else if (isAnimating) {
      stop();
    }
  }

  /// [pulseWhile] once the current frame is built, for use from a build method.
  void pulseWhileAfterFrame(bool active, {required bool Function() isMounted}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isMounted()) pulseWhile(active);
    });
  }
}
