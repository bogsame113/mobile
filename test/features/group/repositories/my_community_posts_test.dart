import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/models/post_model.dart';

class _Api extends Mock implements ApiClient {}

class _Groups extends GroupRepository {
  _Groups({int communities = 3}) : super(apiClient: _Api()) {
    ids = [for (var i = 1; i <= communities; i++) 'g$i'];
  }

  late List<String> ids;
  int postsPerPage = 10;
  int pages = 1;
  final Set<String> emptyGroups = {};
  final Set<String> failingGroups = {};
  final Set<String> forbiddenGroups = {};
  final Set<String> repeatGroups = {};
  Map<String, dynamic>? serverGroup;
  Completer<void>? gate;
  bool throwOnMyGroups = false;
  String gatePrefix = 'g';

  int myGroupsCalls = 0;
  int publicGroupsCalls = 0;
  final calls = <String>[];

  int get groupPostCalls => calls.length;
  int callsTo(String groupId) => calls.where((id) => id == groupId).length;

  @override
  Future<PaginatedGroupsResponse> getMyGroups({
    int pageNumber = 1,
    int pageSize = 10,
  }) async {
    myGroupsCalls++;
    if (throwOnMyGroups) throw Exception('offline');
    return PaginatedGroupsResponse(
      items: [
        for (final id in ids) Group.fromJson({'id': id, 'name': 'Name $id'}),
      ],
      currentPage: pageNumber,
      pageSize: pageSize,
      totalCount: ids.length,
      totalPages: 1,
      hasPreviousPage: false,
      hasNextPage: false,
    );
  }

  @override
  Future<PaginatedGroupsResponse> getPublicGroups({
    int pageNumber = 1,
    int pageSize = 10,
  }) async {
    publicGroupsCalls++;
    return PaginatedGroupsResponse(
      items: const [],
      currentPage: pageNumber,
      pageSize: pageSize,
      totalCount: 0,
      totalPages: 1,
      hasPreviousPage: false,
      hasNextPage: false,
    );
  }

  @override
  Future<PaginatedPostsResponse> getGroupPosts({
    required String groupId,
    int pageNumber = 1,
    int pageSize = 10,
    bool includeHidden = false,
  }) async {
    calls.add(groupId);
    final pending = gate;
    if (pending != null && groupId.startsWith(gatePrefix)) {
      await pending.future;
    }
    if (failingGroups.contains(groupId)) throw Exception('offline');
    if (forbiddenGroups.contains(groupId)) {
      throw const GroupRepositoryException(
        'forbidden',
        'getGroupPosts',
        null,
        403,
      );
    }
    final repeat = repeatGroups.contains(groupId);
    final count = emptyGroups.contains(groupId) ? 0 : postsPerPage;
    return PaginatedPostsResponse(
      items: [
        for (var i = 0; i < count; i++)
          Post.fromJson({
            'id': repeat ? '$groupId-r-$i' : '$groupId-$pageNumber-$i',
            'content': 'post',
            'publishedAt': '2026-10-11T10:00:00Z',
            'createdAt': '2026-10-11T10:00:00Z',
            'author': const {'id': 'author'},
            if (serverGroup != null) 'group': serverGroup,
          }),
      ],
      currentPage: pageNumber,
      pageSize: pageSize,
      totalCount: count * pages,
      totalPages: pages,
      hasPreviousPage: pageNumber > 1,
      hasNextPage: repeat || pageNumber < pages,
    );
  }
}

void main() {
  test('reset sends one list read and at most four post reads', () async {
    final groups = _Groups(communities: 50)..pages = 3;
    final page = await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    expect(groups.myGroupsCalls, 1);
    expect(groups.groupPostCalls, lessThanOrEqualTo(4));
    expect(page.posts.length, 10);
    expect(page.hasNextPage, isTrue);
  });

  test('later pages never re-read the list and ask at most four', () async {
    final groups = _Groups(communities: 50)..pages = 3;
    await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    for (var i = 0; i < 5; i++) {
      final before = groups.groupPostCalls;
      await groups.getMyCommunityPosts(pageSize: 10);
      expect(groups.myGroupsCalls, 1);
      expect(groups.groupPostCalls - before, lessThanOrEqualTo(4));
    }
  });

  test('stops at the end', () async {
    final groups = _Groups()..postsPerPage = 2;
    var page = await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    var guard = 0;
    while (page.hasNextPage && guard++ < 10) {
      page = await groups.getMyCommunityPosts(pageSize: 10);
    }
    expect(page.hasNextPage, isFalse);
    final before = groups.groupPostCalls;
    final after = await groups.getMyCommunityPosts(pageSize: 10);
    expect(groups.groupPostCalls - before, 0);
    expect(after.posts, isEmpty);
    expect(after.hasNextPage, isFalse);
  });

  test('fills past empty communities', () async {
    final groups = _Groups(communities: 10)
      ..emptyGroups.addAll({'g1', 'g2', 'g3', 'g4'});
    final page = await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    expect(page.posts, isNotEmpty);
    expect(groups.groupPostCalls, lessThanOrEqualTo(8));
  });

  test('partial failure keeps filling', () async {
    final groups =
        _Groups(communities: 10)
          ..failingGroups.add('g1')
          ..emptyGroups.addAll({'g2', 'g3', 'g4'});
    final page = await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    expect(page.posts, isNotEmpty);
    expect(page.incomplete, isTrue);
  });

  test('offline asks each community once', () async {
    final groups = _Groups(communities: 6)
      ..failingGroups.addAll({'g1', 'g2', 'g3', 'g4', 'g5', 'g6'});
    final page = await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    expect(page.posts, isEmpty);
    expect(page.incomplete, isTrue);
    expect(groups.groupPostCalls, 6);
  });

  test('repeated posts finish', () async {
    final groups =
        _Groups(communities: 2)
          ..postsPerPage = 2
          ..repeatGroups.add('g1');
    await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    final before = groups.callsTo('g1');
    final second = await groups.getMyCommunityPosts(pageSize: 10);
    expect(second.posts, isEmpty);
    expect(groups.callsTo('g1') - before, lessThanOrEqualTo(1));
  });

  test('403 ends the community without incomplete', () async {
    final groups =
        _Groups(communities: 2)
          ..pages = 2
          ..forbiddenGroups.add('g1');
    final first = await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    expect(first.incomplete, isFalse);
    await groups.getMyCommunityPosts(pageSize: 10);
    expect(groups.callsTo('g1'), 1);
  });

  test('reset re-reads the community list', () async {
    final groups = _Groups();
    await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    groups.ids = ['h1', 'h2', 'h3'];
    final page = await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    expect(groups.myGroupsCalls, 2);
    expect(page.posts, isNotEmpty);
    expect(page.posts.every((post) => post.groupId!.startsWith('h')), isTrue);
  });

  test('refresh mid-flight discards the older load', () async {
    final groups = _Groups()..gate = Completer<void>();
    final older = groups.getMyCommunityPosts(pageSize: 10, reset: true);
    await Future<void>.delayed(Duration.zero);
    groups.ids = ['h1', 'h2', 'h3'];
    final newer = await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    groups.gate!.complete();
    await older;
    final ids = [...newer.posts.map((post) => post.id)];
    var more = newer;
    var guard = 0;
    while (more.hasNextPage && guard++ < 10) {
      more = await groups.getMyCommunityPosts(pageSize: 10);
      ids.addAll(more.posts.map((post) => post.id));
    }
    expect(ids, isNotEmpty);
    expect(ids.every((id) => id.startsWith('h')), isTrue);
  });

  test('overlapping calls on one feed never skip or repeat a page', () async {
    final groups = _Groups()..pages = 3;
    groups.gate = Completer<void>();
    final first = groups.getMyCommunityPosts(pageSize: 10, reset: true);
    await Future<void>.delayed(Duration.zero);
    final second = groups.getMyCommunityPosts(pageSize: 10);
    await Future<void>.delayed(Duration.zero);
    groups.gate!.complete();
    final ids = [
      ...(await first).posts.map((post) => post.id),
      ...(await second).posts.map((post) => post.id),
    ];
    var more = await groups.getMyCommunityPosts(pageSize: 10);
    ids.addAll(more.posts.map((post) => post.id));
    var guard = 0;
    while (more.hasNextPage && guard++ < 20) {
      more = await groups.getMyCommunityPosts(pageSize: 10);
      ids.addAll(more.posts.map((post) => post.id));
    }
    // 3 communities x 3 pages x 10 posts, each exactly once, each page of
    // each community requested exactly once.
    expect(ids.length, 90);
    expect(ids.toSet().length, 90);
    expect(groups.groupPostCalls, 9);
  });

  test('a call that throws does not block the next call', () async {
    final groups = _Groups()..throwOnMyGroups = true;
    final failed = groups.getMyCommunityPosts(pageSize: 10, reset: true);
    final queued = groups.getMyCommunityPosts(pageSize: 10);
    groups.throwOnMyGroups = false;
    await expectLater(failed, throwsException);
    final page = await queued.timeout(const Duration(seconds: 5));
    expect(page.posts, isNotEmpty);
  });

  test('first round asks list order', () async {
    // More than 32 entries, so List.sort is not stable and only the explicit
    // tie-break keeps list order.
    final groups = _Groups(communities: 50);
    await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    expect(groups.calls, ['g1', 'g2', 'g3', 'g4']);
  });

  test(
    'an empty community is not asked again even if it claims more',
    () async {
      final groups =
          _Groups(communities: 2)
            ..pages = 3
            ..emptyGroups.add('g1');
      await groups.getMyCommunityPosts(pageSize: 10, reset: true);
      expect(groups.callsTo('g1'), 1);
      await groups.getMyCommunityPosts(pageSize: 10);
      expect(groups.callsTo('g1'), 1);
    },
  );

  test('separate state from Recent', () async {
    final groups =
        _Groups(communities: 2)
          ..postsPerPage = 2
          ..pages = 3;
    final recent1 = await groups.getRecentCommunityPosts(
      pageNumber: 1,
      pageSize: 2,
      reset: true,
    );
    final mine1 = await groups.getMyCommunityPosts(pageSize: 2, reset: true);
    final recent2 = await groups.getRecentCommunityPosts(
      pageNumber: 2,
      pageSize: 2,
    );
    // Each feed buffered 4 posts on its own first round (2 community reads
    // each), so neither second page needs a request. A shared feed would make
    // one of them refetch.
    expect(groups.groupPostCalls, 4);
    final mine2 = await groups.getMyCommunityPosts(pageSize: 2);
    expect(groups.groupPostCalls, 4);
    expect(groups.myGroupsCalls, 2);
    final recentFirst = recent1.posts.map((post) => post.id).toSet();
    final mineFirst = mine1.posts.map((post) => post.id).toSet();
    expect(recent2.posts, isNotEmpty);
    expect(mine2.posts, isNotEmpty);
    expect(
      recent2.posts.map((post) => post.id).toSet().intersection(recentFirst),
      isEmpty,
    );
    expect(
      mine2.posts.map((post) => post.id).toSet().intersection(mineFirst),
      isEmpty,
    );
    // Recent discovers public communities once; the member feed never does.
    expect(groups.publicGroupsCalls, 1);
  });

  test('posts carry groupId and a named group', () async {
    final groups = _Groups(communities: 1);
    final page = await groups.getMyCommunityPosts(pageSize: 10, reset: true);
    expect(page.posts, isNotEmpty);
    for (final post in page.posts) {
      expect(post.groupId, 'g1');
      expect(post.group!.name, 'Name g1');
    }
  });

  test('a blank server group name is replaced, a real one is kept', () async {
    final blank = _Groups(communities: 1)
      ..serverGroup = {'id': 'g1', 'name': '  ', 'coverPhotoUrl': ' '};
    final blankPage = await blank.getMyCommunityPosts(pageSize: 1, reset: true);
    expect(blankPage.posts.single.group!.name, 'Name g1');
    expect(blankPage.posts.single.group!.coverPhotoUrl, isNull);

    final named = _Groups(communities: 1)
      ..serverGroup = {'id': 'g1', 'name': 'Server name'};
    final namedPage = await named.getMyCommunityPosts(pageSize: 1, reset: true);
    expect(namedPage.posts.single.group!.name, 'Server name');
    expect(namedPage.posts.single.groupId, 'g1');
  });
}
