import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/repositories/post_author_badge_store.dart';

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  test(
    'Requests are deduplicated and serialized in batches of at most 50',
    () async {
      final first = Completer<Map<String, bool>>();
      final batches = <List<String>>[];
      final store = PostAuthorBadgeStore(
        loader: (ids) {
          batches.add(ids);
          return batches.length == 1
              ? first.future
              : Future.value({for (final id in ids) id: true});
        },
      );
      addTearDown(store.dispose);
      for (var i = 0; i < 80; i++) {
        store.request('author-$i');
      }
      store.request('author-0');
      await _tick();
      expect(batches, hasLength(1));
      expect(batches.first, hasLength(50));
      first.complete({for (final id in batches.first) id: true});
      await _tick();
      expect(batches, hasLength(2));
      expect(batches.last, hasLength(30));
      expect(store.badgeFor('author-79'), isTrue);
      store.request('author-0');
      await _tick();
      expect(batches, hasLength(2));
    },
  );

  test(
    'Lookup failures do not grant badges and can recover after the short cache expires',
    () async {
      var now = DateTime(2026);
      var calls = 0;
      final store = PostAuthorBadgeStore(
        now: () => now,
        loader: (_) async {
          if (++calls == 1) throw StateError('offline');
          return {'author': true};
        },
      );
      addTearDown(store.dispose);
      store.request('author');
      await _tick();
      expect(store.badgeFor('author'), isNull);
      store.request('author');
      await _tick();
      expect(calls, 1);
      now = now.add(const Duration(seconds: 11));
      store.request('author');
      await _tick();
      expect(store.badgeFor('author'), isTrue);
    },
  );

  test(
    'Pending completion after disposal cannot notify disposed widgets',
    () async {
      final pending = Completer<Map<String, bool>>();
      final store = PostAuthorBadgeStore(loader: (_) => pending.future);
      var notifications = 0;
      store.addListener(() => notifications++);
      store.request('author');
      await _tick();
      store.dispose();
      pending.complete({'author': true});
      await _tick();
      expect(notifications, 0);
    },
  );
}
