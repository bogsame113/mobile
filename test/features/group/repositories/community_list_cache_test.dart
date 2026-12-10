import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';

class _Api extends Mock implements ApiClient {}

/// Counts every request by endpoint (ids in the path become `:id`), so a test
/// can say exactly what one screen open sends.
class _Server {
  final api = _Api();
  final counts = <String, int>{};
  int groupCount = 4;

  _Server() {
    when(
      () => api.get(
        any(),
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((invocation) async {
      final path = invocation.positionalArguments.first as String;
      return _respond(path, 'GET');
    });
    for (final write in [
      () => api.post(any(), data: any(named: 'data')),
      () => api.put(any(), data: any(named: 'data')),
      () => api.delete(any(), data: any(named: 'data')),
    ]) {
      when(write).thenAnswer((_) async => Response(
            requestOptions: RequestOptions(path: ''),
            statusCode: 200,
            data: <String, dynamic>{'id': 'created', 'name': 'Created'},
          ));
    }
  }

  Response _respond(String path, String method) {
    final endpoint = path.replaceFirst(RegExp(r'/groups/.+$'), '/groups/:id');
    counts[endpoint] = (counts[endpoint] ?? 0) + 1;
    Map<String, dynamic> page(List<Map<String, dynamic>> items) => {
      'items': items,
      'currentPage': 1,
      'pageSize': 50,
      'totalCount': items.length,
      'totalPages': 1,
      'hasPreviousPage': false,
      'hasNextPage': false,
    };
    final Map<String, dynamic> body;
    if (path == '/connection/organizations/my') {
      body = page([
        for (var i = 1; i <= groupCount; i++)
          {'id': 'g$i', 'name': 'Group $i', 'accessType': 'private'},
      ]);
    } else if (path == '/connection/organizations/public') {
      body = page([
        {'id': 'pub', 'name': 'Public', 'isPublic': true},
      ]);
    } else {
      body = page(const []);
    }
    return Response(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: body,
    );
  }

  int get listReads =>
      (counts['/connection/organizations/my'] ?? 0) +
      (counts['/connection/organizations/public'] ?? 0);
  int get groupPostReads => counts['/post/posts/groups/:id'] ?? 0;
}

void main() {
  setUpAll(() => registerFallbackValue(Options()));

  late DateTime clock;
  late CommunityListCache cache;
  late _Server server;
  late GroupRepository repo;

  setUp(() {
    clock = DateTime(2026, 11, 5, 12);
    cache = CommunityListCache(now: () => clock);
    server = _Server();
    repo = GroupRepository(apiClient: server.api, communityListCache: cache);
  });

  Future<void> openRecent({bool reset = true}) =>
      repo.getRecentCommunityPosts(pageNumber: 1, pageSize: 10, reset: reset);

  test('first open reads each list once and asks 4 communities for posts',
      () async {
    await openRecent();
    expect(server.counts['/connection/organizations/my'], 1);
    expect(server.counts['/connection/organizations/public'], 1);
    // 5 communities known (4 joined + 1 public); the first round asks only 4.
    expect(server.groupPostReads, 4);
  });

  test('Recent -> Popular -> Recent (reset) does not read the lists again',
      () async {
    await openRecent();
    final listReadsAfterFirst = server.listReads;
    expect(listReadsAfterFirst, 2);

    // Popular does not touch the repository; coming back loads Recent with
    // reset: true twice, as home_page does after the tab switch.
    await openRecent();
    await openRecent();

    expect(server.listReads, listReadsAfterFirst);
    // Each reset is a new feed, so its first round (4 groups/:id) still runs.
    expect(server.groupPostReads, 12);
  });

  test('a reset after the TTL reads the lists once more', () async {
    await openRecent();
    clock = clock.add(CommunityListCache.defaultTtl);
    await openRecent();
    expect(server.listReads, 4);
    // The new copy is fresh again.
    await openRecent();
    expect(server.listReads, 4);
  });

  test('just under the TTL still reuses the list', () async {
    await openRecent();
    clock = clock.add(
      CommunityListCache.defaultTtl - const Duration(seconds: 1),
    );
    await openRecent();
    expect(server.listReads, 2);
  });

  test('paging inside one feed never reads the lists again', () async {
    await openRecent();
    await openRecent(reset: false);
    expect(server.listReads, 2);
  });

  test('a different hashtag starts a new feed but reuses the list', () async {
    await openRecent();
    await repo.getRecentCommunityPosts(
      pageNumber: 1,
      pageSize: 10,
      hashtag: '#news',
    );
    expect(server.listReads, 2);
  });

  group('invalidation', () {
    final actions = <String, Future<void> Function(GroupRepository)>{
      'joinGroup': (r) => r.joinGroup('g1'),
      'leaveGroup': (r) => r.leaveGroup('g1'),
      'deleteGroup': (r) => r.deleteGroup('g1'),
      'createGroup': (r) => r.createGroup(name: 'New'),
      'updateGroup': (r) => r.updateGroup(
            groupId: 'g1',
            name: 'Renamed',
            accessType: CommunityAccessType.public,
          ),
      'cancelJoinRequest': (r) => r.cancelJoinRequest('g1'),
      'respondToInvitation': (r) =>
          r.respondToInvitation(groupId: 'g1', accept: true),
      'removeMember': (r) => r.removeMember('g1', 'u1'),
    };

    for (final entry in actions.entries) {
      test('${entry.key} makes the next reset read the lists', () async {
        await openRecent();
        expect(server.listReads, 2);
        await entry.value(repo);
        server.groupCount = 3;
        await openRecent();
        expect(server.listReads, 4);
      });
    }

    test('an action through another repository instance also invalidates',
        () async {
      await openRecent();
      final other = GroupRepository(
        apiClient: server.api,
        communityListCache: cache,
      );
      await other.joinGroup('g9');
      await openRecent();
      expect(server.listReads, 4);
    });

    test('a failed action keeps the cached list', () async {
      await openRecent();
      when(
        () => server.api.post(any(), data: any(named: 'data')),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: ''),
          statusCode: 500,
        ),
      );
      await expectLater(repo.joinGroup('g1'), throwsA(isA<Exception>()));
      await openRecent();
      expect(server.listReads, 2);
    });

    test('a list loaded before an action is not stored after it', () async {
      final generation = cache.generation;
      cache.invalidate();
      cache.store([], generation: generation);
      expect(cache.fresh, isNull);
    });

    test('clear (logout) drops the list', () async {
      await openRecent();
      cache.clear();
      await openRecent();
      expect(server.listReads, 4);
    });
  });

  test('an incomplete list is never cached', () async {
    when(
      () => server.api.get(
        '/connection/organizations/public',
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).thenThrow(DioException(requestOptions: RequestOptions(path: '')));
    await openRecent();
    expect(cache.fresh, isNull);
  });
}
