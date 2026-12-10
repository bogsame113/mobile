import 'package:flutter/foundation.dart';

/// Debug-only timing log for the feed's video and poster loading.
///
/// TEMPORARY: added to find out why feed video cards stay black with a loader
/// (see the feeds bug report). Prints `[feed-diag]` lines with a clock, the
/// first 8 characters of a media id and numbers. It never logs URLs, headers or
/// tokens, only host names. Nothing is printed outside debug builds. Remove
/// this file and its calls once the cause is known.
class FeedMediaDiagnostics {
  FeedMediaDiagnostics._();

  static final Stopwatch _clock = Stopwatch()..start();

  static String shortId(String? id) {
    final value = (id ?? '').trim();
    return value.length <= 8 ? value : value.substring(0, 8);
  }

  static void log(String event, [String details = '']) {
    if (!kDebugMode) return;
    debugPrint(
      '[feed-diag] t=${_clock.elapsedMilliseconds} $event'
      '${details.isEmpty ? '' : ' $details'}',
    );
  }
}
