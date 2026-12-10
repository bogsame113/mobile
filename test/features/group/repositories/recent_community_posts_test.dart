import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/models/post_model.dart';

class _Api extends Mock implements ApiClient {}

class _Groups extends GroupRepository {
  _Groups({CommunityListCache? cache})
    : super(
        apiClient: _Api(),
        communityListCache: cache ?? CommunityListCache(),
      );
  final calls = <String>[];
  bool failPublicDiscovery = false;
  String? failingGroup;
  int discoveryCalls = 0;
  int postsPerGroup = 1;
  int sourcePages = 2;
  int extraGroups = 0;
  int membershipPages = 2;
  int publicPages = 1;
  final Set<String> emptyGroups = {};
  @override
  Future<PaginatedGroupsResponse> getMyGroups({
    int pageNumber = 1,
    int pageSize = 10,
  }) async {
    discoveryCalls++;
    return PaginatedGroupsResponse(
      items: [
        Group.fromJson({
          'id':
              pageNumber == 1
                  ? 'joined'
                  : pageNumber == 2
                  ? 'later'
                  : 'joined-$pageNumber',
          'name': 'Joined',
          'accessType': 'private',
        }),
      ],
      currentPage: pageNumber,
      pageSize: pageSize,
      totalCount: 2,
      totalPages: 2,
      hasPreviousPage: pageNumber > 1,
      hasNextPage: pageNumber < membershipPages,
    );
  }

  @override
  Future<PaginatedGroupsResponse> getPublicGroups({
    int pageNumber = 1,
    int pageSize = 10,
  }) async {
    discoveryCalls++;
    if (failPublicDiscovery) throw Exception('offline');
    return PaginatedGroupsResponse(
      items: [
        Group.fromJson(const {'id': 'joined'}),
        for (var i = 0; i < extraGroups; i++)
          Group.fromJson({'id': 'extra-$i', 'name': 'Extra $i'}),
        Group.fromJson(const {'id': 'public', 'name': 'Public'}),
        Group.fromJson(const {
          'id': 'private-unjoined',
          'accessType': 'private',
        }),
      ],
      currentPage: 1,
      pageSize: pageSize,
      totalCount: 2,
      totalPages: 1,
      hasPreviousPage: false,
      hasNextPage: pageNumber < publicPages,
    );
  }

  @override
  Future<PaginatedPostsResponse> getGroupPosts({
    required String groupId,
    int pageNumber = 1,
    int pageSize = 10,
    bool includeHidden = false,
  }) async {
    calls.add('$groupId:$pageNumber:$includeHidden');
    if (groupId == failingGroup) throw Exception('offline');
    return PaginatedPostsResponse(
      items: [
        for (var i = 0; i < (emptyGroups.contains(groupId) ? 0 : postsPerGroup); i++)
          Post.fromJson({
            'id':
                postsPerGroup == 1
                    ? (pageNumber == 1 ? groupId : '$groupId-$pageNumber')
                    : '$groupId-$pageNumber-$i',
            'content': groupId == 'public' ? '#news' : '#other',
            'publishedAt':
                groupId == 'public'
                    ? '2026-10-12T10:00:00Z'
                    : '2026-10-11T10:00:00Z',
            'createdAt': '2026-10-11T10:00:00Z',
            'author': const {'id': 'author'},
          }),
      ],
      currentPage: pageNumber,
      pageSize: pageSize,
      totalCount: 3,
      totalPages: 2,
      hasPreviousPage: pageNumber > 1,
      hasNextPage: pageNumber < sourcePages,
    );
  }
}

void main() {
  test('community list discovery is bounded however many pages exist', () async {
    final groups =
        _Groups()
          ..membershipPages = 1000
          ..publicPages = 1000;
    final page = await groups.getRecentCommunityPosts(pageNumber: 1, pageSize: 5);
    expect(groups.discoveryCalls, 8);
    expect(page.posts, isNotEmpty);
    expect(page.hasNextPage, isTrue);
  });
  test('empty first four sources retain pagination for later community posts', () async {
    final groups = _Groups()..extraGroups = 5..sourcePages = 1;
    groups.emptyGroups.addAll({'joined', 'later', 'extra-0', 'extra-1'});
    final first = await groups.getRecentCommunityPosts(pageNumber: 1, pageSize: 5);
    expect(first.posts, isEmpty);
    expect(first.hasNextPage, isTrue);
    final second = await groups.getRecentCommunityPosts(pageNumber: 2, pageSize: 5);
    expect(second.posts.map((post) => post.id), contains('extra-2'));
    expect(groups.calls.length, 8);
  });
  test('limits source requests per load and visits all communities despite failures', () async {
    final groups = _Groups()..extraGroups = 9..sourcePages = 1..failingGroup = 'joined';
    for (var page = 1; page <= 12; page++) {
      final before = groups.calls.length;
      await groups.getRecentCommunityPosts(pageNumber: page, pageSize: 5);
      expect(groups.calls.length - before, lessThanOrEqualTo(4));
    }
    for (var i = 0; i < 9; i++) {
      expect(groups.calls, contains('extra-$i:1:false'));
    }
    expect(groups.calls, contains('public:1:false'));
    expect(groups.discoveryCalls, 3);
  });
  test(
    'a failed source retries its first page after buffered posts are drained',
    () async {
      final groups =
          _Groups()
            ..postsPerGroup = 2
            ..sourcePages = 1
            ..failingGroup = 'joined';
      final first = await groups.getRecentCommunityPosts(
        pageNumber: 1,
        pageSize: 2,
      );
      expect(first.incomplete, isTrue);
      final buffered = await groups.getRecentCommunityPosts(
        pageNumber: 1,
        pageSize: 2,
      );
      expect(buffered.posts.length, 2);
      groups.failingGroup = null;
      final recovered = await groups.getRecentCommunityPosts(
        pageNumber: 2,
        pageSize: 2,
      );
      expect(recovered.posts.map((post) => post.id).toSet(), {
        'joined-1-0',
        'joined-1-1',
      });
      expect(groups.calls.last, 'joined:1:false');
      expect(recovered.hasNextPage, isFalse);
    },
  );
  test(
    'bounds UI pages and drains buffers without rediscovery or exhausted requests',
    () async {
      final groups =
          _Groups()
            ..postsPerGroup = 2
            ..sourcePages = 1;
      final allIds = <String>{};
      for (var pageNumber = 1; pageNumber <= 3; pageNumber++) {
        final page = await groups.getRecentCommunityPosts(
          pageNumber: pageNumber,
          pageSize: 2,
        );
        expect(page.posts.length, 2);
        allIds.addAll(page.posts.map((post) => post.id));
        expect(page.hasNextPage, pageNumber < 3);
      }
      expect(allIds.length, 6);
      expect(groups.discoveryCalls, 3);
      expect(groups.calls.length, 3);
    },
  );
  test('refresh discards feed buffers and reuses the fresh community list', () async {
    final groups =
        _Groups()
          ..postsPerGroup = 2
          ..sourcePages = 1;
    final first = await groups.getRecentCommunityPosts(
      pageNumber: 1,
      pageSize: 2,
    );
    final refreshed = await groups.getRecentCommunityPosts(
      pageNumber: 1,
      pageSize: 2,
      reset: true,
    );
    expect(
      refreshed.posts.map((post) => post.id),
      first.posts.map((post) => post.id),
    );
    expect(groups.discoveryCalls, 3);
    expect(groups.calls.length, 6);
  });
  test(
    'a failed community keeps successful posts and requests a retry',
    () async {
      final groups = _Groups()..failingGroup = 'joined';
      final page = await groups.getRecentCommunityPosts(
        pageNumber: 1,
        pageSize: 10,
      );
      expect(page.posts.map((post) => post.id).toSet(), {'later', 'public'});
      expect(page.incomplete, isTrue);
      expect(page.hasNextPage, isTrue);
    },
  );
  test('discovery failure keeps joined community posts', () async {
    final groups = _Groups()..failPublicDiscovery = true;
    final page = await groups.getRecentCommunityPosts(
      pageNumber: 1,
      pageSize: 10,
    );
    expect(page.posts.map((post) => post.id).toSet(), {'joined', 'later'});
    expect(page.incomplete, isTrue);
  });
  test(
    'loads every membership page and public communities, once per group',
    () async {
      final groups = _Groups();
      final page = await groups.getRecentCommunityPosts(
        pageNumber: 1,
        pageSize: 10,
      );
      expect(groups.calls, [
        'joined:1:false',
        'later:1:false',
        'public:1:false',
      ]);
      expect(page.posts.map((post) => post.id), ['public', 'joined', 'later']);
      expect(page.posts.last.group?.accessType, CommunityAccessType.private);
      expect(page.hasNextPage, isTrue);
    },
  );
  test(
    'hashtag filtering does not end pagination on a page without matches',
    () async {
      final groups = _Groups();
      final page = await groups.getRecentCommunityPosts(
        pageNumber: 1,
        pageSize: 10,
        hashtag: '#missing',
      );
      expect(page.posts, isEmpty);
      expect(page.hasNextPage, isTrue);
    },
  );
  test(
    'filters hashtags and stops only when all community sources end',
    () async {
      final groups = _Groups();
      await groups.getRecentCommunityPosts(
        pageNumber: 1,
        pageSize: 10,
        hashtag: '#NEWS',
      );
      final page = await groups.getRecentCommunityPosts(
        pageNumber: 2,
        pageSize: 10,
        hashtag: '#NEWS',
      );
      expect(page.posts.map((post) => post.id), ['public-2']);
      expect(page.posts.single.group?.name, 'Public');
      expect(page.hasNextPage, isFalse);
      expect(
        groups.calls.skip(3).every((call) => call.contains(':2:')),
        isTrue,
      );
    },
  );
}
