import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/connection/services/connections_cache.dart';

void main() {
  late DateTime now;
  late List<String> asked;
  late bool failing;

  ConnectionCountCache build({int maxEntries = 100}) => ConnectionCountCache(
    load: (userId) async {
      asked.add(userId);
      if (failing) throw Exception('down');
      return {'connections': asked.length};
    },
    now: () => now,
    maxEntries: maxEntries,
  );

  setUp(() {
    now = DateTime(2026, 10, 26, 10);
    asked = [];
    failing = false;
  });

  test('the same user asked again within a minute is read from the copy', () async {
    final cache = build();

    final first = await cache.get('u1');
    now = now.add(const Duration(seconds: 59));
    final second = await cache.get(' u1 ');

    expect(asked, ['u1']);
    expect(second, first);
  });

  test('a copy older than the ttl is loaded again', () async {
    final cache = build();

    await cache.get('u1');
    now = now.add(const Duration(minutes: 1));
    await cache.get('u1');

    expect(asked, ['u1', 'u1']);
  });

  test('each user has their own copy', () async {
    final cache = build();

    await cache.get('u1');
    await cache.get('u2');

    expect(asked, ['u1', 'u2']);
  });

  test('a failure is thrown and not kept', () async {
    final cache = build();
    failing = true;

    await expectLater(cache.get('u1'), throwsException);
    failing = false;
    await cache.get('u1');

    expect(asked, ['u1', 'u1']);
  });

  test('invalidate and clear drop the copy', () async {
    final cache = build();

    await cache.get('u1');
    cache.invalidate('u1');
    await cache.get('u1');
    cache.clear();
    await cache.get('u1');

    expect(asked, ['u1', 'u1', 'u1']);
  });

  test('the table stays bounded', () async {
    final cache = build(maxEntries: 2);

    await cache.get('u1');
    await cache.get('u2');
    await cache.get('u3'); // table full: emptied, then u3 kept
    await cache.get('u3');

    expect(asked, ['u1', 'u2', 'u3']);
  });
}
