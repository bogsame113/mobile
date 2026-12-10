import 'package:flutter/foundation.dart';

/// Decides which feed video is in focus, so only that one plays.
///
/// Each feed video reports how much of it is visible. The most visible one
/// that is visible enough to autoplay is the focused video; every other
/// video pauses (and does not start), the way Facebook and TikTok play one
/// video at a time. A video that is already playing keeps focus a little
/// longer than it takes to start, so a card sliding out does not stutter.
class FeedVideoFocus {
  FeedVideoFocus();

  /// The app-wide instance used by the feed.
  static final FeedVideoFocus instance = FeedVideoFocus();

  /// The owner (a feed video) currently in focus, or null.
  final ValueNotifier<Object?> focused = ValueNotifier<Object?>(null);

  final Map<Object, _Visibility> _visible = <Object, _Visibility>{};
  int _tick = 0;

  /// Records that [owner] is [fraction] visible (0 to 1). It can start
  /// playing once [playFraction] is reached and keeps playing down to
  /// [keepFraction].
  void report(
    Object owner,
    double fraction, {
    required double playFraction,
    required double keepFraction,
  }) {
    if (fraction <= 0) {
      remove(owner);
      return;
    }
    final previous = _visible[owner];
    _visible[owner] = _Visibility(
      fraction: fraction,
      playFraction: playFraction,
      keepFraction: keepFraction,
      // Newest first on ties: the card that just came into view wins.
      order: previous?.order ?? ++_tick,
    );
    _recompute();
  }

  /// Forgets [owner] (scrolled away or disposed).
  void remove(Object owner) {
    if (_visible.remove(owner) != null) _recompute();
  }

  void _recompute() {
    final current = focused.value;
    Object? best;
    _Visibility? bestVisibility;

    _visible.forEach((owner, visibility) {
      final threshold =
          identical(owner, current)
              ? visibility.keepFraction
              : visibility.playFraction;
      if (visibility.fraction < threshold) return;

      final isBetter =
          bestVisibility == null ||
          visibility.fraction > bestVisibility!.fraction ||
          (visibility.fraction == bestVisibility!.fraction &&
              (identical(owner, current) ||
                  (!identical(best, current) &&
                      visibility.order > bestVisibility!.order)));
      if (isBetter) {
        best = owner;
        bestVisibility = visibility;
      }
    });

    if (!identical(best, current)) focused.value = best;
  }

  @visibleForTesting
  void reset() {
    _visible.clear();
    _tick = 0;
    focused.value = null;
  }
}

class _Visibility {
  const _Visibility({
    required this.fraction,
    required this.playFraction,
    required this.keepFraction,
    required this.order,
  });

  final double fraction;
  final double playFraction;
  final double keepFraction;
  final int order;
}
