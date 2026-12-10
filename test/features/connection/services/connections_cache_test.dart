import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/api/paged_fetch.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';
import 'package:veryfyd/features/connection/models/connection_list_model.dart';
import 'package:veryfyd/features/connection/services/connections_cache.dart';

Connection connection(String userId, {bool hidden = false}) => Connection(
  connectionId: 'c-$userId',
  userId: userId,
  firstName: 'User',
  lastName: userId,
  email: '$userId@example.com',
  profilePic: '',
  userName: userId,
  aboutMe: '',
  mutualConnections: 0,
  timeAgo: 'now',
  isBlocked: hidden,
);

ConnectionsResponse response(List<Connection> items, {bool hasNext = false}) =>
    ConnectionsResponse(
      items: items,
      currentPage: 1,
      pageSize: 100,
      totalCount: items.length,
      totalPages: 1,
      hasPreviousPage: false,
      hasNextPage: hasNext,
    );

void main() {
  late DateTime clock;
  late int pageCalls;

  setUp(() {
    clock = DateTime(2026, 10, 12, 12);
    pageCalls = 0;
  });

  ConnectionsCache build({
    Future<ConnectionsResponse> Function(int page, int size)? loadPage,
    int maxPages = 50,
    int maxConnections = 5000,
  }) {
    return ConnectionsCache(
      now: () => clock,
      maxPages: maxPages,
      maxConnections: maxConnections,
      loadPage:
          loadPage ??
          (page, size) async {
            pageCalls++;
            return response([connection('a'), connection('b')]);
          },
    );
  }

  group('ConnectionsCache', () {
    test('loads once and serves the same list while fresh', () async {
      final cache = build();

      final first = await cache.ensureLoaded();
      final second = await cache.ensureLoaded();

      expect(first.map((c) => c.userId), ['a', 'b']);
      expect(second.length, 2);
      expect(pageCalls, 1);
      expect(cache.isFresh, isTrue);
    });

    test('callers that ask together share one load', () async {
      final gate = Completer<void>();
      final cache = build(
        loadPage: (page, size) async {
          pageCalls++;
          await gate.future;
          return response([connection('a')]);
        },
      );

      final results = [
        cache.ensureLoaded(),
        cache.ensureLoaded(),
        cache.ensureLoaded(),
      ];
      gate.complete();
      await Future.wait(results);

      expect(pageCalls, 1);
    });

    test('pages through every page, within the limits', () async {
      final cache = build(
        maxPages: 3,
        loadPage: (page, size) async {
          pageCalls++;
          return response([connection('u$page')], hasNext: true);
        },
      );

      await cache.ensureLoaded();

      expect(pageCalls, 3);
      expect(cache.connections.length, 3);
      expect(cache.isTruncated, isTrue);
    });

    test('a stale list is returned at once and refreshed behind', () async {
      var version = 0;
      final cache = build(
        loadPage: (page, size) async {
          pageCalls++;
          version++;
          return response([connection('v$version')]);
        },
      );
      await cache.ensureLoaded();

      clock = clock.add(const Duration(minutes: 6));
      expect(cache.isFresh, isFalse);
      final stale = await cache.ensureLoaded();
      expect(stale.single.userId, 'v1');

      await Future<void>.delayed(Duration.zero);
      expect(pageCalls, 2);
      expect(cache.connections.single.userId, 'v2');
    });

    test('force loads again even when fresh', () async {
      final cache = build();
      await cache.ensureLoaded();
      await cache.ensureLoaded(force: true);
      expect(pageCalls, 2);
    });

    test(
      'a failed first load reaches the caller and is retried later',
      () async {
        var fail = true;
        final cache = build(
          loadPage: (page, size) async {
            pageCalls++;
            if (fail) throw StateError('offline');
            return response([connection('a')]);
          },
        );

        await expectLater(cache.ensureLoaded(), throwsStateError);
        expect(cache.hasData, isFalse);

        fail = false;
        expect((await cache.ensureLoaded()).single.userId, 'a');
      },
    );

    test(
      'connecting and removing keep the list right without a load',
      () async {
        final cache = build();
        await cache.ensureLoaded();

        cache.markConnectedId('z');
        expect(cache.isConnectedWith('z'), isTrue);

        cache.markRemoved('a');
        expect(cache.isConnectedWith('a'), isFalse);
        expect(cache.connections.map((c) => c.userId), ['b']);
        expect(pageCalls, 1);
      },
    );

    test('invalidate makes the next ask refresh', () async {
      final cache = build();
      await cache.ensureLoaded();

      cache.invalidate();
      expect(cache.isFresh, isFalse);
      await cache.ensureLoaded();
      await Future<void>.delayed(Duration.zero);

      expect(pageCalls, 2);
    });

    test('clear forgets the list and drops a load that was running', () async {
      final gate = Completer<void>();
      final cache = build(
        loadPage: (page, size) async {
          pageCalls++;
          await gate.future;
          return response([connection('other-account')]);
        },
      );

      final pending = cache.ensureLoaded();
      cache.clear();
      gate.complete();
      await pending;

      expect(cache.hasData, isFalse);
      expect(cache.connections, isEmpty);
    });

    test(
      'hidden (blocked) connections are still counted as connected',
      () async {
        final cache = build(
          loadPage:
              (page, size) async =>
                  response([connection('a'), connection('b', hidden: true)]),
        );

        await cache.ensureLoaded();

        expect(cache.connectedUserIds, {'a', 'b'});
        expect(cache.connections.where((c) => !c.shouldBeHidden).length, 1);
      },
    );
  });

  group('PendingRequestsCache', () {
    Map<String, dynamic> request({
      required String id,
      required String sender,
      required String receiver,
      String status = 'PENDING',
    }) => {
      'id': id,
      'senderId': sender,
      'receiverId': receiver,
      'status': status,
    };

    PendingRequestsCache build() {
      return PendingRequestsCache(
        now: () => clock,
        loadPage: (page, size) async {
          pageCalls++;
          return PageData<Map<String, dynamic>>(
            items: [
              request(id: 'r1', sender: 'me', receiver: 'x'),
              request(id: 'r2', sender: 'someone', receiver: 'me'),
              request(
                id: 'r3',
                sender: 'me',
                receiver: 'y',
                status: 'ACCEPTED',
              ),
            ],
            hasNext: false,
          );
        },
      );
    }

    test('keeps only pending requests this user sent', () async {
      final cache = build();

      final result = await cache.ensureLoaded(currentUserId: 'me');

      expect(result, {'x': 'r1'});
      expect(pageCalls, 1);
    });

    test('is served from memory while fresh', () async {
      final cache = build();
      await cache.ensureLoaded(currentUserId: 'me');
      await cache.ensureLoaded(currentUserId: 'me');
      expect(pageCalls, 1);
    });

    test(
      'a different user does not see the previous one\'s requests',
      () async {
        final cache = build();
        await cache.ensureLoaded(currentUserId: 'me');
        await cache.ensureLoaded(currentUserId: 'other');
        expect(pageCalls, 2);
      },
    );

    test('sending and cancelling update it without a load', () async {
      final cache = build();
      await cache.ensureLoaded(currentUserId: 'me');

      cache.markPending('q', requestId: 'r9');
      expect(cache.requestIdByReceiver['q'], 'r9');

      cache.markResolved('x');
      expect(cache.pendingReceiverIds, {'q'});
      expect(pageCalls, 1);
    });

    test('reads the request id from a create reply', () {
      expect(PendingRequestsCache.requestIdOf({'id': 'abc'}), 'abc');
      expect(
        PendingRequestsCache.requestIdOf({
          'data': {'connectionId': 'n1'},
        }),
        'n1',
      );
      expect(PendingRequestsCache.requestIdOf({'id': 'null'}), isNull);
      expect(PendingRequestsCache.requestIdOf('nope'), isNull);
    });

    test('clear forgets everything', () async {
      final cache = build();
      await cache.ensureLoaded(currentUserId: 'me');
      cache.clear();
      expect(cache.hasData, isFalse);
    });
  });
  group('session end', () {
    test('the shared caches are dropped when the session ends', () {
      ConnectionsCache.instance.markConnectedId('someone');
      PendingRequestsCache.instance.markPending('other', requestId: 'r1');
      expect(ConnectionsCache.instance.isConnectedWith('someone'), isTrue);

      SessionCleanup.run();

      expect(ConnectionsCache.instance.hasData, isFalse);
      expect(ConnectionsCache.instance.isConnectedWith('someone'), isFalse);
      expect(PendingRequestsCache.instance.hasData, isFalse);
    });
  });
}
