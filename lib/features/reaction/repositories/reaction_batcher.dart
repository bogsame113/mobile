import 'dart:async';

import '../../../core/api/api_client.dart';

/// One piece of content (a post, a comment) a reaction lookup is about.
class ReactionContentRef {
  const ReactionContentRef(this.contentType, this.contentId);

  final String contentType;
  final String contentId;

  String get key => '$contentType|$contentId';
}

class _Pending<T> {
  _Pending(this.api, this.ref);

  final ApiClient api;
  final ReactionContentRef ref;
  final Completer<T> completer = Completer<T>();
}

/// Collects the lookups made in the same moment (a feed building its cards)
/// and asks the server for all of them in one request.
///
/// The bulk request returns a result for each item it was given. If it fails,
/// or leaves an item out, that item is asked for on its own. After a failed
/// bulk request the bulk route is not tried again in this session, so a server
/// without it costs one extra request, not one per card.
class ReactionLookupBatcher<T> {
  ReactionLookupBatcher({
    required this.bulk,
    required this.single,
    this.window = const Duration(milliseconds: 40),
    this.maxBatch = 50,
  });

  /// Answers every item it was given, keyed by [ReactionContentRef.key]; an
  /// item that is missing from the answer is looked up with [single].
  final Future<Map<String, T>> Function(
    ApiClient api,
    List<ReactionContentRef> refs,
  )
  bulk;

  final Future<T> Function(ApiClient api, ReactionContentRef ref) single;
  final Duration window;
  final int maxBatch;

  final Map<String, _Pending<T>> _pending = <String, _Pending<T>>{};
  Timer? _timer;
  bool _bulkUnavailable = false;

  Future<T> load(ApiClient api, ReactionContentRef ref) {
    if (_bulkUnavailable) return single(api, ref);

    final pending = _pending.putIfAbsent(ref.key, () => _Pending<T>(api, ref));
    if (_pending.length >= maxBatch) {
      unawaited(_flush());
    } else {
      _timer ??= Timer(window, () => unawaited(_flush()));
    }
    return pending.completer.future;
  }

  Future<void> _flush() async {
    _timer?.cancel();
    _timer = null;
    if (_pending.isEmpty) return;

    final batch = _pending.values.toList();
    _pending.clear();

    Map<String, T> answers = <String, T>{};
    try {
      answers = await bulk(batch.first.api, [for (final p in batch) p.ref]);
    } catch (_) {
      _bulkUnavailable = true;
    }

    for (final pending in batch) {
      final key = pending.ref.key;
      if (answers.containsKey(key)) {
        pending.completer.complete(answers[key] as T);
        continue;
      }
      try {
        pending.completer.complete(await single(pending.api, pending.ref));
      } catch (error, stackTrace) {
        pending.completer.completeError(error, stackTrace);
      }
    }
  }
}
