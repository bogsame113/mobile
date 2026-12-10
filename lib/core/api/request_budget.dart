import 'package:flutter/foundation.dart';

/// Counts requests per endpoint in the last minute, in debug builds only, and
/// reports an endpoint that is called more often than its budget.
///
/// A loop that quietly calls the server dozens of times per screen is easy to
/// write and hard to see; this makes it show up while developing. In a
/// release build nothing is stored and nothing is printed.
class RequestBudget {
  RequestBudget._();

  /// Calls per path per minute before a warning.
  static const int defaultLimit = 40;
  static const Duration window = Duration(minutes: 1);

  /// Endpoints that are called once per item on screen by design, so a feed
  /// that is scrolled through legitimately calls them more than [defaultLimit]
  /// times a minute and the warning would be noise.
  ///
  /// `get-image-url` gives the address of one picture: a feed page shows a
  /// few dozen distinct pictures and avatars, and the server has no call that
  /// answers for several at once. Those calls are already spread out (at most
  /// a few at a time, the ones off screen dropped, answers kept per picture),
  /// so what is worth a warning here is a count far above what scrolling can
  /// reach, not 41.
  static const Map<String, int> endpointLimits = <String, int>{
    '/multimedia/get-image-url': 150,
  };

  /// Longer paths are cut so the table stays small.
  static const int maxTrackedPaths = 200;

  static final Map<String, List<DateTime>> _calls = <String, List<DateTime>>{};
  static final Set<String> _reported = <String>{};

  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  @visibleForTesting
  static bool enabled = kDebugMode;

  @visibleForTesting
  static void Function(String message) report = _printReport;

  static void _printReport(String message) => debugPrint(message);

  static final RegExp _uuid = RegExp(
    r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
  );

  /// A path with its ids replaced, so `/users/<uuid>` is one endpoint.
  static String normalize(String path) {
    final withoutQuery = path.split('?').first;
    return withoutQuery
        .replaceAll(_uuid, ':id')
        .replaceAll(RegExp(r'/\d+(?=/|$)'), '/:n');
  }

  /// Records one call. Never throws.
  static void record(String path, {int limit = defaultLimit}) {
    if (!enabled) return;
    try {
      final key = normalize(path);
      final current = now();
      final cutoff = current.subtract(window);

      if (!_calls.containsKey(key) && _calls.length >= maxTrackedPaths) {
        return;
      }

      // A limit asked for by the caller wins; otherwise the endpoint's own.
      final allowed =
          limit != defaultLimit ? limit : (endpointLimits[key] ?? limit);

      final calls = _calls.putIfAbsent(key, () => <DateTime>[]);
      calls.removeWhere((time) => time.isBefore(cutoff));
      calls.add(current);

      if (calls.length > allowed) {
        if (_reported.add(key)) {
          report(
            '[request-budget] $key was called ${calls.length} times in the '
            'last minute (budget $allowed). Check for a loop, a poll or a '
            'repeated full load.',
          );
        }
      } else {
        _reported.remove(key);
      }
    } catch (_) {}
  }

  /// Calls per endpoint in the last minute (empty in release builds).
  static Map<String, int> snapshot() {
    final cutoff = now().subtract(window);
    return {
      for (final entry in _calls.entries)
        entry.key: entry.value.where((time) => !time.isBefore(cutoff)).length,
    };
  }

  @visibleForTesting
  static void reset() {
    _calls.clear();
    _reported.clear();
  }
}
