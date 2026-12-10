import 'package:flutter/scheduler.dart';

/// True while the framework is building, laying out or tearing down the widget
/// tree. Widget state must not be marked dirty then ("setState() or
/// markNeedsBuild() called when widget tree was locked").
///
/// Player listeners can fire in that window: a card that is disposed hands
/// the feed focus on, or pauses a controller another card also listens to.
bool get isWidgetTreeBusy {
  try {
    return SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks;
  } catch (_) {
    return false;
  }
}

/// Runs [action] right after the current frame. Never throws.
void runAfterFrame(void Function() action) {
  try {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      try {
        action();
      } catch (_) {}
    });
  } catch (_) {}
}
