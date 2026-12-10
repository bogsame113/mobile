import 'dart:async';

import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/api/paged_fetch.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';
import 'package:veryfyd/core/network/network_error_analyzer.dart';
import 'package:veryfyd/features/group/models/community_audit_log_model.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/models/group_analytics_model.dart';
import 'package:veryfyd/features/group/models/group_top_member_model.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/utils/hashtag_utils.dart';

class GroupRepositoryException implements Exception {
  final String message;
  final String operation;
  final Object? cause;
  final int? statusCode;

  const GroupRepositoryException(
    this.message,
    this.operation, [
    this.cause,
    this.statusCode,
  ]);

  @override
  String toString() =>
      'GroupRepositoryException[$operation]: $message'
      '${statusCode != null ? ' (Status: $statusCode)' : ''}'
      '${cause != null ? ' - Caused by: $cause' : ''}';
}

class GroupNetworkException extends GroupRepositoryException {
  const GroupNetworkException(
    super.message,
    super.operation, [
    super.cause,
    super.statusCode,
  ]);
}

class _CommunityFeedState {
  final Map<String, Group> groups = {};
  final Map<String, int> nextPages = {};
  final Map<String, int> lastAttempts = {};
  int attemptSequence = 0;
  final Set<String> endedGroups = {};
  final Set<String> seenPostIds = {};
  final List<Post> pendingPosts = [];
  bool groupsLoaded = false;
  Future<void>? lastCall;
}

/// The communities the Recent feed asks for posts (joined plus public), kept
/// between feed resets. Switching Recent -> Popular -> Recent resets the
/// posts, but the community list barely changes, so reading it again
/// (`/connection/organizations/my` + `/public`) on every switch is a repeat.
///
/// * a copy younger than [ttl] is reused by the next feed;
/// * [invalidate] drops it after a join, leave, create, delete or similar
///   action, and a load that started before that never stores its result;
/// * [clear] drops it on logout, so one account never sees another's list.
class CommunityListCache {
  CommunityListCache({this.ttl = defaultTtl, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// How long a copy counts as fresh.
  static const Duration defaultTtl = Duration(minutes: 3);

  /// Stop storing past this many communities (4 pages of 50 per source).
  static const int maxGroups = 400;

  static final CommunityListCache instance = _create();

  static CommunityListCache _create() {
    final cache = CommunityListCache();
    SessionCleanup.register(cache.clear);
    return cache;
  }

  final Duration ttl;
  final DateTime Function() _now;
  List<Group>? _groups;
  DateTime? _loadedAt;
  int _generation = 0;

  /// Changes whenever the cache is invalidated; read it before loading and
  /// pass it to [store].
  int get generation => _generation;

  /// The cached communities, or null when there is no fresh copy.
  List<Group>? get fresh {
    final groups = _groups;
    final loadedAt = _loadedAt;
    if (groups == null || loadedAt == null) return null;
    if (_now().difference(loadedAt) >= ttl) return null;
    return groups;
  }

  /// Keeps a complete list. Ignored when the cache was invalidated since
  /// [generation] was read, or when the list is larger than [maxGroups].
  void store(List<Group> groups, {required int generation}) {
    if (generation != _generation || groups.length > maxGroups) return;
    _groups = List<Group>.unmodifiable(groups);
    _loadedAt = _now();
  }

  void invalidate() {
    _generation++;
    _groups = null;
    _loadedAt = null;
  }

  /// Forgets everything (logout, account change).
  void clear() => invalidate();
}

class GroupRepository {
  final ApiClient _apiClient;
  final CommunityListCache _communityListCache;
  _CommunityFeedState _recentFeed = _CommunityFeedState();
  _CommunityFeedState _myCommunityFeed = _CommunityFeedState();
  String? _recentQuery;

  GroupRepository({
    ApiClient? apiClient,
    CommunityListCache? communityListCache,
  }) : _apiClient = apiClient ?? GetIt.instance<ApiClient>(),
       _communityListCache = communityListCache ?? CommunityListCache.instance;

  /// Community portion of Recent, including public and joined communities.
  /// Page each source independently so an exhausted personal feed does not
  /// prevent the remaining community posts from loading.
  Future<({List<Post> posts, bool hasNextPage, bool incomplete})>
  getRecentCommunityPosts({
    required int pageNumber,
    required int pageSize,
    String? hashtag,
    bool reset = false,
  }) async {
    final tag = hashtag?.trim().replaceFirst(RegExp(r'^#'), '').toLowerCase();
    final query = '$pageSize:${tag ?? ''}';
    if (reset || _recentQuery != query) {
      _recentFeed = _CommunityFeedState();
      _recentQuery = query;
    }
    // Capture the feed instance so a refresh cannot mix an older in-flight
    // request's buffers into the new feed.
    final feed = _recentFeed;
    final groups = feed.groups;
    var incomplete = false;
    if (!feed.groupsLoaded) {
      // A reset starts a new feed (posts), not a new community list: reuse a
      // fresh copy instead of reading both lists again.
      final cached = _communityListCache.fresh;
      if (cached != null) {
        for (final group in cached) {
          groups.putIfAbsent(group.id, () => group);
        }
        feed.groupsLoaded = true;
      }
    }
    if (!feed.groupsLoaded) {
      final cacheGeneration = _communityListCache.generation;
      for (final publicOnly in [false, true]) {
        // ponytail: at most 4 pages (200 communities) per source per reset;
        // beyond that needs a server-side batch (see #2322). Groups are kept
        // as each page arrives, so a failed page keeps the earlier ones.
        try {
          await fetchAllPages<Group>(
            maxPages: 4,
            loadPage: (groupPage) async {
              final response =
                  publicOnly
                      ? await getPublicGroups(
                        pageNumber: groupPage,
                        pageSize: 50,
                      )
                      : await getMyGroups(pageNumber: groupPage, pageSize: 50);
              for (final group in response.items) {
                if (group.id.trim().isNotEmpty &&
                    (!publicOnly ||
                        group.isPublic ||
                        group.isJoined ||
                        group.isCreator)) {
                  groups.putIfAbsent(group.id, () => group);
                }
              }
              return PageData<Group>(
                items: response.items,
                hasNext: response.hasNextPage && response.items.isNotEmpty,
              );
            },
          );
        } catch (_) {
          incomplete = true;
        }
      }
      feed.groupsLoaded = !incomplete;
      if (!incomplete) {
        _communityListCache.store(
          groups.values.toList(),
          generation: cacheGeneration,
        );
      }
    }

    final posts = feed.pendingPosts;
    // Drain buffered posts before requesting another page from each source.
    // This keeps each UI update bounded, regardless of community count.
    if (posts.length < pageSize) {
      final batch = _nextCommunityBatch(feed);
      if (await _fetchCommunityRound(feed, batch, pageSize, tag)) {
        incomplete = true;
      }
    }
    posts.sort(PostRepository.compareRecentPosts);
    final page = posts.take(pageSize).toList();
    posts.removeRange(0, page.length);
    return (
      posts: page,
      hasNextPage:
          posts.isNotEmpty ||
          incomplete ||
          groups.keys.any((id) => !feed.endedGroups.contains(id)),
      incomplete: incomplete,
    );
  }

  /// Member-only community posts (Community tabs). Loads the member's
  /// communities once per [reset], then asks at most 4 communities per round
  /// and each community at most once per call. Throws when the community list
  /// cannot be read; per-community failures are reported as `incomplete`.
  Future<({List<Post> posts, bool hasNextPage, bool incomplete})>
  getMyCommunityPosts({required int pageSize, bool reset = false}) async {
    if (reset) _myCommunityFeed = _CommunityFeedState();
    // Capture the feed instance so a refresh cannot mix an older in-flight
    // request's buffers into the new feed.
    final feed = _myCommunityFeed;
    // Calls on one feed run one at a time: two overlapping calls would ask the
    // same page of the same community and advance its page counter twice,
    // skipping a page. A reset starts a new feed, so it never waits on the old.
    final previous = feed.lastCall;
    final done = Completer<void>();
    feed.lastCall = done.future;
    try {
      if (previous != null) await previous;
      return await _loadMyCommunityPosts(feed, pageSize);
    } finally {
      done.complete();
    }
  }

  Future<({List<Post> posts, bool hasNextPage, bool incomplete})>
  _loadMyCommunityPosts(_CommunityFeedState feed, int pageSize) async {
    if (!feed.groupsLoaded) {
      final response = await getMyGroups(pageNumber: 1, pageSize: 50);
      for (final group in response.items) {
        if (group.id.trim().isNotEmpty) {
          feed.groups.putIfAbsent(group.id, () => group);
        }
      }
      feed.groupsLoaded = true;
    }

    final posts = feed.pendingPosts;
    final asked = <String>{};
    var incomplete = false;
    // The first round tops up the buffer; further rounds only run while it is
    // still empty, so a page of empty communities does not look like the end.
    while (posts.length < pageSize) {
      final batch = _nextCommunityBatch(feed, exclude: asked);
      if (batch.isEmpty) break;
      asked.addAll(batch.map((group) => group.id));
      if (await _fetchCommunityRound(feed, batch, pageSize, null)) {
        incomplete = true;
      }
      if (posts.isNotEmpty) break;
    }
    posts.sort(PostRepository.compareRecentPosts);
    final page = posts.take(pageSize).toList();
    posts.removeRange(0, page.length);
    return (
      posts: page,
      hasNextPage:
          posts.isNotEmpty ||
          feed.groups.keys.any((id) => !feed.endedGroups.contains(id)),
      incomplete: incomplete,
    );
  }

  /// Up to 4 communities not ended and not in [exclude], attempted least
  /// recently first so a large list cannot starve communities not fetched yet.
  /// Ties break by position in the community list ([List.sort] is not stable).
  List<Group> _nextCommunityBatch(
    _CommunityFeedState feed, {
    Set<String> exclude = const {},
  }) {
    final ranked =
        feed.groups.values.indexed
            .where(
              (entry) =>
                  !feed.endedGroups.contains(entry.$2.id) &&
                  !exclude.contains(entry.$2.id),
            )
            .toList()
          ..sort((a, b) {
            final byAttempt = (feed.lastAttempts[a.$2.id] ?? 0).compareTo(
              feed.lastAttempts[b.$2.id] ?? 0,
            );
            return byAttempt != 0 ? byAttempt : a.$1.compareTo(b.$1);
          });
    return ranked.take(4).map((entry) => entry.$2).toList();
  }

  /// Asks [batch] for their next page at once, advances each community's
  /// page, marks finished ones as ended and buffers unseen posts. Returns true
  /// when any request failed with something other than 403/404.
  Future<bool> _fetchCommunityRound(
    _CommunityFeedState feed,
    List<Group> batch,
    int pageSize,
    String? tag,
  ) async {
    var failed = false;
    final responses = await Future.wait(
      batch.map((group) async {
        feed.lastAttempts[group.id] = ++feed.attemptSequence;
        try {
          return await getGroupPosts(
            groupId: group.id,
            pageNumber: feed.nextPages[group.id] ?? 1,
            pageSize: pageSize,
          );
        } on GroupRepositoryException catch (error) {
          // Removed or inaccessible communities cannot be retried.
          if (error.statusCode != 403 && error.statusCode != 404) {
            failed = true;
          } else {
            feed.endedGroups.add(group.id);
          }
          return null;
        } catch (_) {
          failed = true;
          return null;
        }
      }),
    );
    for (var i = 0; i < responses.length; i++) {
      final response = responses[i];
      if (response == null) continue;
      final group = batch[i];
      feed.nextPages[group.id] = (feed.nextPages[group.id] ?? 1) + 1;
      if (response.items.isEmpty || !response.hasNextPage) {
        feed.endedGroups.add(group.id);
      }
      for (final post in response.items) {
        if (tag != null &&
            tag.isNotEmpty &&
            !HashtagUtils.matchesCommunityFilter(
              tags: post.tags,
              content: post.content,
              tag: tag,
            )) {
          continue;
        }
        if (!feed.seenPostIds.add(post.id)) continue;
        final coverPhotoUrl = group.coverPhotoUrl.trim();
        feed.pendingPosts.add(
          post.copyWith(
            groupId: group.id,
            group:
                post.group != null && post.group!.name.trim().isNotEmpty
                    ? post.group
                    : PostGroupSummary(
                      id: group.id,
                      name: group.name,
                      isPublic: group.isPublic,
                      accessType: group.accessType,
                      coverPhotoUrl:
                          coverPhotoUrl.isNotEmpty ? coverPhotoUrl : null,
                    ),
          ),
        );
      }
    }
    return failed;
  }

  String? _extractResponseMessage(dynamic data) {
    if (data is Map<String, dynamic>) {
      final message =
          data['message']?.toString() ??
          data['detail']?.toString() ??
          data['error']?.toString() ??
          data['title']?.toString();
      return message?.trim().isEmpty ?? true ? null : message;
    }

    if (data is String && data.trim().isNotEmpty) {
      return data.trim();
    }

    return null;
  }

  Future<Group> createGroup({
    required String name,
    String? description,
    String? coverPhotoUrl,
    CommunityAccessType accessType = CommunityAccessType.public,
    List<String> inviteeUserIds = const [],
    List<String> tags = const [],
  }) async {
    final trimmedName = name.trim();
    final trimmedDescription = description?.trim();
    final trimmedCoverPhotoUrl = coverPhotoUrl?.trim();
    if (trimmedName.isEmpty) {
      throw const GroupRepositoryException(
        'Group name cannot be empty.',
        'createGroup',
      );
    }

    try {
      final data = <String, dynamic>{
        'name': trimmedName,
        if (trimmedDescription != null) 'description': trimmedDescription,
        if (trimmedCoverPhotoUrl != null && trimmedCoverPhotoUrl.isNotEmpty)
          'coverPhotoUrl': trimmedCoverPhotoUrl,
        'isPublic': accessType.isPublic,
        'accessType': accessType.toApiString(),
        'tags': tags,
        'inviteeUserIds': inviteeUserIds,
      };

      final response = await _apiClient.post(
        '/connection/organizations',
        data: data,
      );

      if ((response.statusCode == 201 || response.statusCode == 200) &&
          response.data is Map<String, dynamic>) {
        _communityListCache.invalidate();
        return Group.fromJson(response.data as Map<String, dynamic>);
      }

      throw GroupRepositoryException(
        'Failed to create group.',
        'createGroup',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      final responseMessage = _extractResponseMessage(e.response?.data);
      throw GroupNetworkException(
        responseMessage ?? errorInfo.technicalMessage,
        'createGroup',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<Group> updateGroup({
    required String groupId,
    required String name,
    String? description,
    String? coverPhotoUrl,
    required CommunityAccessType accessType,
    List<String> tags = const [],
  }) async {
    final trimmedGroupId = groupId.trim();
    final trimmedName = name.trim();
    final trimmedDescription = description?.trim();
    final trimmedCoverPhotoUrl = coverPhotoUrl?.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'updateGroup',
      );
    }
    if (trimmedName.isEmpty) {
      throw const GroupRepositoryException(
        'Group name cannot be empty.',
        'updateGroup',
      );
    }

    try {
      final data = <String, dynamic>{
        'name': trimmedName,
        if (trimmedDescription != null) 'description': trimmedDescription,
        if (trimmedCoverPhotoUrl != null && trimmedCoverPhotoUrl.isNotEmpty)
          'coverPhotoUrl': trimmedCoverPhotoUrl,
        'isPublic': accessType.isPublic,
        'accessType': accessType.toApiString(),
        'tags': tags,
      };

      final response = await _apiClient.put(
        '/connection/organizations/$trimmedGroupId',
        data: data,
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        _communityListCache.invalidate();
        return Group.fromJson(response.data as Map<String, dynamic>);
      }

      throw GroupRepositoryException(
        'Failed to update group.',
        'updateGroup',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      final responseMessage = _extractResponseMessage(e.response?.data);
      throw GroupNetworkException(
        responseMessage ?? errorInfo.technicalMessage,
        'updateGroup',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<Response> createGroupConversation({
    required List<String> participants,
    required String type,
    String? title,
    String groupId = '',
  }) async {
    try {
      final response = await _apiClient.post(
        '/messenger/conversation/create',
        data: {
          'participants': participants,
          'type': type,
          'title': title,
          'groupId': groupId,
        },
        options: Options(
          receiveTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 30),
          validateStatus: (status) => status != null && status < 500,
        ),
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return response;
      }

      // If response is not successful, throw an exception so the method
      // doesn't complete with a null value.
      throw GroupRepositoryException(
        'Failed to create group conversation.',
        'createGroupConversation',
        null,
        response.statusCode,
      );
    } catch (e) {
      throw GroupRepositoryException(
        'Failed to create group conversation.',
        'createGroupConversation',
        e,
      );
    }
  }

  Future<Response> acceptChatJoinRequest({required String groupId}) async {
    try {
      final response = await _apiClient.post(
        '/messenger/conversation/join/$groupId',
        data: {},
        options: Options(
          receiveTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 30),
          validateStatus: (status) => status != null && status < 500,
        ),
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return response;
      }

      // If response is not successful, throw an exception so the method
      // doesn't complete with a null value.
      throw GroupRepositoryException(
        'Failed to accept chat join request.',
        'acceptChatJoinRequest',
        null,
        response.statusCode,
      );
    } catch (e) {
      throw GroupRepositoryException(
        'Failed to accept chat join request.',
        'acceptChatJoinRequest',
        e,
      );
    }
  }

  Future<PaginatedGroupsResponse> getMyGroups({
    int pageNumber = 1,
    int pageSize = 10,
  }) async {
    try {
      final response = await _apiClient.get(
        '/connection/organizations/my',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
        },
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PaginatedGroupsResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw GroupRepositoryException(
        'Failed to load groups.',
        'getMyGroups',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'getMyGroups',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<PaginatedGroupsResponse> getPublicGroups({
    int pageNumber = 1,
    int pageSize = 10,
  }) async {
    try {
      final response = await _apiClient.get(
        '/connection/organizations/public',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
        },
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PaginatedGroupsResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw GroupRepositoryException(
        'Failed to load communities.',
        'getPublicGroups',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'getPublicGroups',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<PaginatedGroupsResponse> searchPublicGroups({
    required String searchTerm,
    int pageNumber = 1,
    int pageSize = 10,
  }) async {
    final trimmedSearchTerm = searchTerm.trim();
    if (trimmedSearchTerm.isEmpty) {
      return const PaginatedGroupsResponse(
        items: <Group>[],
        currentPage: 1,
        pageSize: 10,
        totalCount: 0,
        totalPages: 1,
        hasPreviousPage: false,
        hasNextPage: false,
      );
    }

    try {
      final response = await _apiClient.get(
        '/connection/organizations/public',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
          'searchTerm': trimmedSearchTerm,
        },
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PaginatedGroupsResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw GroupRepositoryException(
        'Failed to search public groups.',
        'searchPublicGroups',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'searchPublicGroups',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<PaginatedGroupInvitationsResponse> getPendingInvitations({
    int pageNumber = 1,
    int pageSize = 10,
  }) async {
    try {
      final response = await _apiClient.get(
        '/connection/organizations/invitations',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
        },
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PaginatedGroupInvitationsResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw GroupRepositoryException(
        'Failed to load group invitations.',
        'getPendingInvitations',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'getPendingInvitations',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<Group> getGroupById(String groupId) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'getGroupById',
      );
    }

    try {
      final response = await _apiClient.get(
        '/connection/organizations/$trimmedGroupId',
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return Group.fromJson(response.data as Map<String, dynamic>);
      }

      throw GroupRepositoryException(
        'Failed to load group details.',
        'getGroupById',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'getGroupById',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<PaginatedPostsResponse> getGroupPosts({
    required String groupId,
    int pageNumber = 1,
    int pageSize = 10,
    bool includeHidden = false,
  }) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'getGroupPosts',
      );
    }

    try {
      final response = await _apiClient.get(
        '/post/posts/groups/$trimmedGroupId',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
          if (includeHidden) 'includeHidden': 'true',
        },
        options: Options(
          headers: {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
            'Expires': '0',
          },
        ),
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PaginatedPostsResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw GroupRepositoryException(
        'Failed to load group posts.',
        'getGroupPosts',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'getGroupPosts',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<PaginatedGroupMembersResponse> getGroupMembers({
    required String groupId,
    int pageNumber = 1,
    int pageSize = 50,
  }) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'getGroupMembers',
      );
    }

    try {
      final response = await _apiClient.get(
        '/connection/organizations/$trimmedGroupId/members',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
        },
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PaginatedGroupMembersResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw GroupRepositoryException(
        'Failed to load group members.',
        'getGroupMembers',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'getGroupMembers',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> respondToInvitation({
    required String groupId,
    required bool accept,
  }) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'respondToInvitation',
      );
    }

    try {
      final response = await _apiClient.put(
        '/connection/organizations/$trimmedGroupId/invitation/respond',
        data: {'action': accept ? 'ACCEPT' : 'DECLINE'},
      );

      if (response.statusCode == 200) {
        _communityListCache.invalidate();
        return;
      }

      throw GroupRepositoryException(
        'Failed to respond to group invitation.',
        'respondToInvitation',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'respondToInvitation',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> joinGroup(String groupId) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'joinGroup',
      );
    }

    try {
      final response = await _apiClient.post(
        '/connection/organizations/$trimmedGroupId/join',
      );

      if (response.statusCode == 200) {
        _communityListCache.invalidate();
        return;
      }

      throw GroupRepositoryException(
        'Failed to join group.',
        'joinGroup',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'joinGroup',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> cancelJoinRequest(String groupId) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'cancelJoinRequest',
      );
    }

    try {
      final response = await _apiClient.delete(
        '/connection/organizations/$trimmedGroupId/join',
      );

      if (response.statusCode == 200 || response.statusCode == 204) {
        _communityListCache.invalidate();
        return;
      }

      throw GroupRepositoryException(
        'Failed to cancel join request.',
        'cancelJoinRequest',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'cancelJoinRequest',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<PaginatedGroupMembersResponse> getPendingJoinRequests({
    required String groupId,
    int pageNumber = 1,
    int pageSize = 50,
  }) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'getPendingJoinRequests',
      );
    }

    try {
      final response = await _apiClient.get(
        '/connection/organizations/$trimmedGroupId/join-requests',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
        },
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PaginatedGroupMembersResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw GroupRepositoryException(
        'Failed to load pending join requests.',
        'getPendingJoinRequests',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'getPendingJoinRequests',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> respondToJoinRequest({
    required String groupId,
    required String userId,
    required bool accept,
  }) async {
    final trimmedGroupId = groupId.trim();
    final trimmedUserId = userId.trim();
    if (trimmedGroupId.isEmpty || trimmedUserId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id and user id cannot be empty.',
        'respondToJoinRequest',
      );
    }

    try {
      final response = await _apiClient.put(
        '/connection/organizations/$trimmedGroupId/join-requests/$trimmedUserId/respond',
        data: {'action': accept ? 'ACCEPT' : 'DECLINE'},
      );

      if (response.statusCode == 200) {
        return;
      }

      throw GroupRepositoryException(
        'Failed to respond to join request.',
        'respondToJoinRequest',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'respondToJoinRequest',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<int> inviteMembers({
    required String groupId,
    required List<String> userIds,
  }) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'inviteMembers',
      );
    }

    final normalizedUserIds =
        userIds
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toSet()
            .toList();
    if (normalizedUserIds.isEmpty) {
      return 0;
    }

    try {
      final response = await _apiClient.post(
        '/connection/organizations/$trimmedGroupId/invite',
        data: {'userIds': normalizedUserIds},
      );

      if (response.statusCode == 200 && response.data is List) {
        return (response.data as List).length;
      }

      throw GroupRepositoryException(
        'Failed to invite members.',
        'inviteMembers',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'inviteMembers',
        e,
        e.response?.statusCode,
      );
    }
  }

  /// Fetches the server's reputation ranking for a group.
  ///
  /// Returns `null` when the ranking is temporarily unavailable (HTTP 503 —
  /// group membership not ready) so callers can simply hide the reputation UI
  /// without treating it as a hard error. The server caps results at 10.
  Future<GroupTopMembersResponse?> getGroupTopMembers({
    required String groupId,
    int limit = 10,
  }) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'getGroupTopMembers',
      );
    }

    try {
      final response = await _apiClient.get(
        '/post/posts/groups/$trimmedGroupId/top-members',
        queryParameters: {'limit': limit.toString()},
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return GroupTopMembersResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw GroupRepositoryException(
        'Failed to load top members.',
        'getGroupTopMembers',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 503) {
        return null;
      }
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'getGroupTopMembers',
        e,
        e.response?.statusCode,
      );
    }
  }

  /// Fetches member-growth analytics for a community (creator-only on the
  /// server). Returns `null` on HTTP 503 so the section can hide gracefully.
  Future<MemberGrowthAnalytics?> getMemberGrowth({
    required String groupId,
    int windowDays = 90,
    String granularity = 'weekly',
  }) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'getMemberGrowth',
      );
    }

    try {
      final response = await _apiClient.get(
        '/connection/organizations/$trimmedGroupId/analytics/member-growth',
        queryParameters: {
          'windowDays': windowDays.toString(),
          'granularity': granularity,
        },
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return MemberGrowthAnalytics.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw GroupRepositoryException(
        'Failed to load member growth.',
        'getMemberGrowth',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 503) {
        return null;
      }
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'getMemberGrowth',
        e,
        e.response?.statusCode,
      );
    }
  }

  /// Fetches post-engagement analytics for a group (creator-only on the
  /// server). Returns `null` on HTTP 503 so the section can hide gracefully.
  Future<GroupEngagementAnalytics?> getGroupEngagement({
    required String groupId,
    int windowDays = 90,
  }) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'getGroupEngagement',
      );
    }

    try {
      final response = await _apiClient.get(
        '/post/posts/groups/$trimmedGroupId/analytics/engagement',
        queryParameters: {'windowDays': windowDays.toString()},
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return GroupEngagementAnalytics.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw GroupRepositoryException(
        'Failed to load group engagement.',
        'getGroupEngagement',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 503) {
        return null;
      }
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'getGroupEngagement',
        e,
        e.response?.statusCode,
      );
    }
  }

  /// Fetches the aggregate trust score for a community (creator-only on the
  /// server). Returns `null` on HTTP 503 so the section can hide gracefully.
  Future<GroupTrustAnalytics?> getGroupTrust({required String groupId}) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'getGroupTrust',
      );
    }

    try {
      final response = await _apiClient.get(
        '/connection/organizations/$trimmedGroupId/analytics/trust',
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return GroupTrustAnalytics.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw GroupRepositoryException(
        'Failed to load trust score.',
        'getGroupTrust',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 503) {
        return null;
      }
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'getGroupTrust',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> reportGroup(String groupId, {String? reason}) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'reportGroup',
      );
    }

    try {
      final payload = <String, dynamic>{};
      final trimmedReason = reason?.trim();
      if (trimmedReason != null && trimmedReason.isNotEmpty) {
        payload['reason'] = trimmedReason;
      }

      final response = await _apiClient.post(
        '/post/organizations/$trimmedGroupId/report',
        data: payload.isEmpty ? null : payload,
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        return;
      }

      throw GroupRepositoryException(
        'Failed to submit report.',
        'reportGroup',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'reportGroup',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> assignMemberRole(
    String groupId,
    String userId,
    String role,
  ) async {
    final trimmedGroupId = groupId.trim();
    final trimmedUserId = userId.trim();
    if (trimmedGroupId.isEmpty || trimmedUserId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id and user id cannot be empty.',
        'assignMemberRole',
      );
    }

    try {
      final response = await _apiClient.put(
        '/connection/organizations/$trimmedGroupId/members/$trimmedUserId/role',
        data: {'role': role},
      );
      if (response.statusCode == 200) return;
      throw GroupRepositoryException(
        'Failed to assign role.',
        'assignMemberRole',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'assignMemberRole',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<PaginatedCommunityAuditLogsResponse> getCommunityAuditLogs({
    required String groupId,
    int pageNumber = 1,
    int pageSize = 50,
  }) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'getCommunityAuditLogs',
      );
    }

    try {
      final response = await _apiClient.get(
        '/connection/organizations/$trimmedGroupId/audit-logs',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
        },
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PaginatedCommunityAuditLogsResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw GroupRepositoryException(
        'Failed to load audit logs.',
        'getCommunityAuditLogs',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'getCommunityAuditLogs',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> recordCommunityModerationAction({
    required String groupId,
    required String actionType,
    String targetType = 'post',
    String? targetId,
    String? targetUserId,
    String? previousValue,
    String? newValue,
    Map<String, String>? metadata,
  }) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'recordCommunityModerationAction',
      );
    }

    final data = <String, dynamic>{
      'actionType': actionType,
      'targetType': targetType,
      if (targetId?.trim().isNotEmpty == true) 'targetId': targetId!.trim(),
      if (targetUserId?.trim().isNotEmpty == true)
        'targetUserId': targetUserId!.trim(),
      if (previousValue?.trim().isNotEmpty == true)
        'previousValue': previousValue!.trim(),
      if (newValue?.trim().isNotEmpty == true) 'newValue': newValue!.trim(),
      if (metadata != null && metadata.isNotEmpty) 'metadata': metadata,
    };

    try {
      final response = await _apiClient.post(
        '/connection/organizations/$trimmedGroupId/audit-logs/moderation-actions',
        data: data,
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        return;
      }

      throw GroupRepositoryException(
        'Failed to record moderation action.',
        'recordCommunityModerationAction',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'recordCommunityModerationAction',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> removeMember(String groupId, String userId) async {
    final trimmedGroupId = groupId.trim();
    final trimmedUserId = userId.trim();
    if (trimmedGroupId.isEmpty || trimmedUserId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id and user id cannot be empty.',
        'removeMember',
      );
    }

    try {
      final response = await _apiClient.delete(
        '/connection/organizations/$trimmedGroupId/members/$trimmedUserId',
      );
      if (response.statusCode == 204 || response.statusCode == 200) {
        _communityListCache.invalidate();
        return;
      }
      throw GroupRepositoryException(
        'Failed to remove member.',
        'removeMember',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'removeMember',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> deleteGroup(String groupId) async {
    final trimmedId = groupId.trim();
    if (trimmedId.isEmpty) {
      throw const GroupRepositoryException(
        'Group ID cannot be empty',
        'deleteGroup',
      );
    }
    try {
      final response = await _apiClient.delete(
        '/connection/organizations/$trimmedId',
      );
      if (response.statusCode == 200 || response.statusCode == 204) {
        _communityListCache.invalidate();
        return;
      }
      throw GroupRepositoryException(
        'Failed to delete community: ${response.statusMessage}',
        'deleteGroup',
      );
    } on DioException catch (e) {
      throw GroupNetworkException(
        NetworkErrorAnalyzer.analyzeError(e).technicalMessage,
        'deleteGroup',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> leaveGroup(String groupId) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupRepositoryException(
        'Group id cannot be empty.',
        'leaveGroup',
      );
    }

    try {
      final response = await _apiClient.delete(
        '/connection/organizations/$trimmedGroupId/leave',
      );

      if (response.statusCode == 200) {
        _communityListCache.invalidate();
        return;
      }

      throw GroupRepositoryException(
        'Failed to leave group.',
        'leaveGroup',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw GroupNetworkException(
        errorInfo.technicalMessage,
        'leaveGroup',
        e,
        e.response?.statusCode,
      );
    }
  }
}
