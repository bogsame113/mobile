import 'dart:convert';

import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/search/models/paginated_response.dart';
import 'package:veryfyd/features/search/models/search_hashtag_result.dart';
import 'package:veryfyd/features/search/models/search_user_result.dart';

/// Response from the unified search endpoint (preview mode).
class UnifiedSearchResponse {
  final String query;
  final List<SearchUserResult> people;
  final int peopleTotalCount;
  final bool hasMorePeople;
  final List<SearchHashtagResult> hashtags;
  final int hashtagsTotalCount;
  final bool hasMoreHashtags;
  final List<Post> mentions;
  final int mentionsTotalCount;
  final bool hasMoreMentions;
  final List<Post> posts;
  final int postsTotalCount;
  final bool hasMorePosts;

  const UnifiedSearchResponse({
    required this.query,
    required this.people,
    required this.peopleTotalCount,
    required this.hasMorePeople,
    required this.hashtags,
    required this.hashtagsTotalCount,
    required this.hasMoreHashtags,
    required this.mentions,
    required this.mentionsTotalCount,
    required this.hasMoreMentions,
    required this.posts,
    required this.postsTotalCount,
    required this.hasMorePosts,
  });
}

class SearchRepository {
  final ApiClient _apiClient;

  SearchRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  /// Unified search (preview mode) — returns people + posts
  /// in a single API call. No type filter.
  Future<UnifiedSearchResponse> search({required String query}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const UnifiedSearchResponse(
        query: '',
        people: [],
        peopleTotalCount: 0,
        hasMorePeople: false,
        hashtags: [],
        hashtagsTotalCount: 0,
        hasMoreHashtags: false,
        mentions: [],
        mentionsTotalCount: 0,
        hasMoreMentions: false,
        posts: [],
        postsTotalCount: 0,
        hasMorePosts: false,
      );
    }

    final response = await _apiClient.get(
      '/v2/post/posts/search',
      queryParameters: {'q': trimmed},
    );
    final data = _parseResponse(response.data);
    final mentionsSection = data['mentions'];
    final postsSection = data['posts'];

    return UnifiedSearchResponse(
      query: data['query']?.toString() ?? trimmed,
      people: _parsePeopleSection(data['people']),
      peopleTotalCount: _sectionTotalCount(data['people']),
      hasMorePeople: _sectionHasMore(data['people']),
      hashtags: _parseHashtagsSection(data['hashtags']),
      hashtagsTotalCount: _sectionTotalCount(data['hashtags']),
      hasMoreHashtags: _sectionHasMore(data['hashtags']),
      mentions: _parsePostsSection(mentionsSection),
      mentionsTotalCount: _sectionTotalCount(mentionsSection),
      hasMoreMentions: _sectionHasMore(mentionsSection),
      posts: _parsePostsSection(postsSection),
      postsTotalCount: _sectionTotalCount(postsSection),
      hasMorePosts: _sectionHasMore(postsSection),
    );
  }

  /// Filtered search for people pagination.
  Future<PaginatedResponse<SearchUserResult>> searchPeople({
    required String searchTerm,
    int pageNumber = 1,
    int pageSize = 20,
  }) async {
    final response = await _apiClient.get(
      '/v2/post/posts/search',
      queryParameters: {
        'q': searchTerm,
        'type': 'people',
        'pageNumber': pageNumber.toString(),
        'pageSize': pageSize.toString(),
      },
    );
    final data = _parseResponse(response.data);
    final section = data['people'] as Map<String, dynamic>? ?? {};
    return PaginatedResponse.fromJson(section, SearchUserResult.fromJson);
  }

  Future<PaginatedResponse<SearchHashtagResult>> searchHashtags({
    required String searchTerm,
    int pageNumber = 1,
    int pageSize = 20,
  }) async {
    final response = await _apiClient.get(
      '/v2/post/posts/search',
      queryParameters: {
        'q': searchTerm,
        'type': 'hashtags',
        'pageNumber': pageNumber.toString(),
        'pageSize': pageSize.toString(),
      },
    );
    final data = _parseResponse(response.data);
    final section = data['hashtags'] as Map<String, dynamic>? ?? {};
    return PaginatedResponse.fromJson(section, SearchHashtagResult.fromJson);
  }

  /// Filtered search for posts pagination.
  Future<PaginatedResponse<Post>> searchPosts({
    required String searchTerm,
    int pageNumber = 1,
    int pageSize = 20,
  }) async {
    final response = await _apiClient.get(
      '/v2/post/posts/search',
      queryParameters: {
        'q': searchTerm,
        'type': 'posts',
        'pageNumber': pageNumber.toString(),
        'pageSize': pageSize.toString(),
      },
    );

    final postsData = _parseResponse(response.data);
    final postsSection = postsData['posts'];
    final totalCount = _sectionTotalCount(postsSection);

    return PaginatedResponse(
      items: _parsePostsSection(postsSection),
      currentPage: pageNumber,
      pageSize: pageSize,
      totalCount: totalCount,
      totalPages: totalCount == 0 ? 0 : (totalCount / pageSize).ceil(),
      hasNextPage: _sectionHasMore(postsSection),
      hasPreviousPage: pageNumber > 1,
    );
  }

  Future<PaginatedResponse<Post>> searchMentions({
    required String searchTerm,
    int pageNumber = 1,
    int pageSize = 20,
  }) async {
    final response = await _apiClient.get(
      '/v2/post/posts/search',
      queryParameters: {
        'q': searchTerm,
        'type': 'mentions',
        'pageNumber': pageNumber.toString(),
        'pageSize': pageSize.toString(),
      },
    );

    final data = _parseResponse(response.data);
    final mentionsSection = data['mentions'];
    final totalCount = _sectionTotalCount(mentionsSection);

    return PaginatedResponse(
      items: _parsePostsSection(mentionsSection),
      currentPage: pageNumber,
      pageSize: pageSize,
      totalCount: totalCount,
      totalPages: totalCount == 0 ? 0 : (totalCount / pageSize).ceil(),
      hasNextPage: _sectionHasMore(mentionsSection),
      hasPreviousPage: pageNumber > 1,
    );
  }

  Map<String, dynamic> _parseResponse(dynamic data) {
    if (data is String) {
      return jsonDecode(data) as Map<String, dynamic>;
    }
    return data as Map<String, dynamic>;
  }

  List<SearchUserResult> _parsePeopleSection(dynamic section) {
    if (section == null) return [];
    if (section is! Map<String, dynamic>) return [];
    final items = section['items'] as List? ?? [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(SearchUserResult.fromJson)
        .toList();
  }

  List<SearchHashtagResult> _parseHashtagsSection(dynamic section) {
    if (section == null) return [];
    if (section is! Map<String, dynamic>) return [];
    final items = section['items'] as List? ?? [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(SearchHashtagResult.fromJson)
        .toList();
  }

  List<Post> _parsePostsSection(dynamic section) {
    if (section == null) return [];
    if (section is! Map<String, dynamic>) return [];
    final items = section['items'] as List? ?? [];
    return items
        .whereType<Map<String, dynamic>>()
        .map((json) => Post.fromJson(json))
        .toList();
  }

  int _sectionTotalCount(dynamic section) {
    if (section == null) return 0;
    if (section is! Map<String, dynamic>) return 0;
    return section['totalCount'] as int? ?? 0;
  }

  bool _sectionHasMore(dynamic section) {
    if (section == null) return false;
    if (section is! Map<String, dynamic>) return false;
    return section['hasMore'] as bool? ??
        section['hasNextPage'] as bool? ??
        false;
  }
}
