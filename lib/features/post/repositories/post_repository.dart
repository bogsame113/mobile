import 'dart:convert';

import 'package:dio/dio.dart';
import 'dart:async';
import 'dart:io';
import 'dart:collection';
import 'package:get_it/get_it.dart';
import 'package:veryfyd/features/post/models/creator_studio_dashboard_model.dart';
import 'package:veryfyd/features/post/models/post_engagement_model.dart';
import 'package:veryfyd/features/post/models/profile_depth_model.dart';
import 'package:veryfyd/features/post/models/post_stats_model.dart';
import 'package:veryfyd/shared/image-picker/repositories/image_picker_repository.dart';
import '../../profile/repositories/profile_repository.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/session_cleanup.dart';
import '../../../core/network/network_error_analyzer.dart';
import '../models/post_model.dart';
import '../models/paginated_posts_response.dart';

/// Custom exceptions for Post repository operations
class PostRepositoryException implements Exception {
  final String message;
  final String operation;
  final Object? cause;
  final int? statusCode;

  const PostRepositoryException(
    this.message,
    this.operation, [
    this.cause,
    this.statusCode,
  ]);

  @override
  String toString() =>
      'PostRepositoryException[$operation]: $message'
      '${statusCode != null ? ' (Status: $statusCode)' : ''}'
      '${cause != null ? ' - Caused by: $cause' : ''}';
}

class NetworkException extends PostRepositoryException {
  const NetworkException(
    super.message,
    super.operation, [
    super.cause,
    super.statusCode,
  ]);
}

class ValidationException extends PostRepositoryException {
  final String field;

  const ValidationException(this.field, super.message, super.operation);

  @override
  String toString() =>
      'ValidationException[$operation]: Invalid $field - $message';
}

class DataParsingException extends PostRepositoryException {
  const DataParsingException(super.message, super.operation, [super.cause]);
}

class PostRepository {
  final ApiClient _apiClient;

  // Thread-safe in-memory cache with automatic cleanup
  static final _CacheManager _cacheManager = _CacheManager();

  PostRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  static List<Post> sortPopularPosts(Iterable<Post> posts) {
    final sortedPosts = List<Post>.from(posts);
    sortedPosts.sort(_comparePopularPosts);
    return sortedPosts;
  }

  static List<Post> sortRecentPosts(Iterable<Post> posts) {
    final sortedPosts = List<Post>.from(posts);
    sortedPosts.sort(compareRecentPosts);
    return sortedPosts;
  }

  Future<PaginatedPostsResponse> getConnectionPostsPaginated(
    int pageNumber,
    int pageSize, {
    String? hashtag,
  }) async {
    try {
      final response = await _apiClient.get(
        '/v2/post/posts/connections',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
          if (hashtag != null && hashtag.isNotEmpty) 'hashtag': hashtag,
        },
        options: Options(
          extra: {
            'cache': false, // Disable caching for pagination
          },
          headers: {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
            'Expires': '0',
          },
        ),
      );

      if (response.statusCode == 200) {
        if (response.data is Map<String, dynamic>) {
          final responseMap = response.data as Map<String, dynamic>;

          // Parse the paginated response using the new model
          final paginatedResponse = PaginatedPostsResponse.fromJson(
            responseMap,
          );

          // Sort posts by published date (newest first)
          paginatedResponse.items.sort(compareRecentPosts);

          return paginatedResponse;
        } else {
          throw Exception(
            'Unexpected response format: ${response.data.runtimeType}',
          );
        }
      } else {
        throw Exception(
          'Failed to load connection posts: ${response.statusCode}',
        );
      }
    } on DioException catch (e) {
      // Use NetworkErrorAnalyzer for specific error handling
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'getConnectionPostsPaginated',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      throw Exception('Error processing connection posts: $e');
    }
  }

  Future<PaginatedPostsResponse> getPostsPaginated(
    int pageNumber,
    int pageSize, {
    String? hashtag,
    List<String>? hashtags,
  }) async {
    final normalizedHashtags =
        <String>{
            if (hashtag != null && hashtag.trim().isNotEmpty) hashtag.trim(),
            if (hashtags != null)
              ...hashtags
                  .map((tag) => tag.trim())
                  .where((tag) => tag.isNotEmpty),
          }.toList()
          ..sort();
    final hashtagKey =
        normalizedHashtags.isEmpty
            ? '_all'
            : '_hashtags_${normalizedHashtags.join('_')}';
    final cacheKey = 'posts_${pageNumber}_$pageSize$hashtagKey';

    // Check cache first (only for first page to avoid stale data)
    if (pageNumber == 1) {
      final cachedData = await _cacheManager.get(cacheKey);
      if (cachedData != null) {
        final cachedResponse = cachedData as PaginatedPostsResponse;
        cachedResponse.items.sort(compareRecentPosts);
        return cachedResponse;
      }
    }
    final cacheGeneration = _cacheManager.generation;

    try {
      final response = await _apiClient.get(
        '/post/posts',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
          if (normalizedHashtags.isNotEmpty)
            'hashtag': normalizedHashtags.join(','),
        },
        options: Options(
          extra: {
            'cache': false, // Disable caching for pagination
          },
          headers: {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
            'Expires': '0',
          },
        ),
      );

      if (response.statusCode == 200) {
        if (response.data is Map<String, dynamic>) {
          final responseMap = response.data as Map<String, dynamic>;

          // Parse the paginated response using the new model
          final paginatedResponse = PaginatedPostsResponse.fromJson(
            responseMap,
          );

          // Sort posts by published date (newest first)
          paginatedResponse.items.sort(compareRecentPosts);

          // Cache the first page only, unless an edit or delete cleared the
          // cache while this load was in flight (the page may predate it)
          if (pageNumber == 1 && cacheGeneration == _cacheManager.generation) {
            await _cacheManager.put(cacheKey, paginatedResponse);
          }

          return paginatedResponse;
        } else {
          throw Exception(
            'Unexpected response format: ${response.data.runtimeType}',
          );
        }
      } else {
        throw Exception('Failed to load posts: ${response.statusCode}');
      }
    } on DioException catch (e) {
      // Use NetworkErrorAnalyzer for specific error handling
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'getPostsPaginated',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      throw Exception('Error processing posts: $e');
    }
  }

  Future<PaginatedPostsResponse> getPostsByHashtagPaginated(
    String hashtag, {
    int pageNumber = 1,
    int pageSize = 10,
  }) {
    return getPostsPaginated(pageNumber, pageSize, hashtags: [hashtag]);
  }

  Future<PaginatedPostsResponse> getPopularPostsPaginated(
    int pageNumber,
    int pageSize, {
    String timeRange = '7d',
    String? hashtag,
  }) async {
    final tagKey = (hashtag == null || hashtag.isEmpty) ? 'all' : hashtag;
    final cacheKey =
        'popular_posts_${pageNumber}_${pageSize}_${timeRange}_$tagKey';

    if (pageNumber == 1) {
      final cachedData = await _cacheManager.get(cacheKey);
      if (cachedData != null) {
        final cachedResponse = cachedData as PaginatedPostsResponse;
        cachedResponse.items.sort(_comparePopularPosts);
        return cachedResponse;
      }
    }
    final cacheGeneration = _cacheManager.generation;

    try {
      final response = await _apiClient.get(
        '/post/posts/popular',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
          'timeRange': timeRange,
          if (hashtag != null && hashtag.isNotEmpty) 'hashtag': hashtag,
        },
        options: Options(
          extra: {'cache': false},
          headers: {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
            'Expires': '0',
          },
        ),
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        final paginatedResponse = PaginatedPostsResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
        paginatedResponse.items.sort(_comparePopularPosts);

        if (pageNumber == 1 && cacheGeneration == _cacheManager.generation) {
          await _cacheManager.put(cacheKey, paginatedResponse);
        }

        return paginatedResponse;
      }

      throw NetworkException(
        'Failed to load popular posts: ${response.statusCode}',
        'getPopularPostsPaginated',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'getPopularPostsPaginated',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error loading popular posts',
        'getPopularPostsPaginated',
        e,
      );
    }
  }

  Future<PaginatedPostsResponse> getSavedPostsPaginated(
    int pageNumber,
    int pageSize,
  ) async {
    try {
      final response = await _apiClient.get(
        '/post/posts/saved',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
        },
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PaginatedPostsResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw NetworkException(
        'Failed to load saved posts: ${response.statusCode}',
        'getSavedPostsPaginated',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'getSavedPostsPaginated',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error loading saved posts',
        'getSavedPostsPaginated',
        e,
      );
    }
  }

  // Keep the old method for backward compatibility
  Future<List<Post>> getPosts(int pageNumber, int pageSize) async {
    final paginatedResponse = await getPostsPaginated(pageNumber, pageSize);
    return paginatedResponse.items;
  }

  Future<Post> getPostById(String postId) async {
    // Input validation
    if (postId.isEmpty) {
      throw const ValidationException(
        'postId',
        'Post ID cannot be empty',
        'getPostById',
      );
    }

    try {
      final response = await _apiClient.get('/post/posts/$postId');

      if (response.statusCode == 200) {
        try {
          return Post.fromJson(response.data);
        } catch (e) {
          throw DataParsingException(
            'Failed to parse post data',
            'getPostById',
            e,
          );
        }
      } else {
        throw NetworkException(
          'Server returned status ${response.statusCode}',
          'getPostById',
          null,
          response.statusCode,
        );
      }
    } on DioException catch (e) {
      throw NetworkException(
        'Network request failed: ${_getDioErrorMessage(e)}',
        'getPostById',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) {
        rethrow;
      }

      throw PostRepositoryException(
        'Unexpected error occurred',
        'getPostById',
        e,
      );
    }
  }

  Future<Post> createPost({
    required String title,
    required String content,
    List<String> tags = const [],
    String privacy = 'Public',
    List<String> imageUrls = const [],
    List<String> mentionedUserIds = const [],
  }) async {
    try {
      final data = {
        'title': title,
        'content': content,
        'tags': tags,
        'privacy': privacy,
        'imageUrls': imageUrls,
        'mentionedUserIds': mentionedUserIds,
      };

      // Use the correct endpoint with no-cache headers
      final response = await _apiClient.post(
        '/post/posts',
        data: data,
        options: Options(
          headers: {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
            'Expires': '0',
          },
        ),
      );

      if (response.statusCode == 201 || response.statusCode == 200) {
        return Post.fromJson(response.data);
      } else {
        throw Exception('Failed to create post: ${response.statusCode}');
      }
    } on DioException catch (e) {
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error creating post: $e');
    }
  }

  Future<Post> createGroupPost({
    required String groupId,
    required String title,
    required String content,
    List<String> tags = const [],
    String privacy = 'Public',
    List<String> imageUrls = const [],
    List<String> mentionedUserIds = const [],
  }) async {
    try {
      final data = {
        'title': title,
        'content': content,
        'tags': tags,
        'privacy': privacy,
        'imageUrls': imageUrls,
        'mentionedUserIds': mentionedUserIds,
        'groupId': groupId,
      };

      final response = await _apiClient.post(
        '/post/posts/groups/$groupId',
        data: data,
        options: Options(
          headers: {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
            'Expires': '0',
          },
        ),
      );

      if (response.statusCode == 201 || response.statusCode == 200) {
        return Post.fromJson(response.data);
      }

      throw Exception('Failed to create group post: ${response.statusCode}');
    } on DioException catch (e) {
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error creating group post: $e');
    }
  }

  Future<Post> sharePost({
    required String sharedPostId,
    String? title,
    String? content,
    List<String> mentionedUserIds = const [],
  }) async {
    if (sharedPostId.isEmpty) {
      throw const ValidationException(
        'sharedPostId',
        'Shared post ID cannot be empty',
        'sharePost',
      );
    }

    try {
      final data = <String, dynamic>{
        'sharedPostId': sharedPostId,
        if (title != null) 'title': title,
        if (content != null) 'content': content,
        if (mentionedUserIds.isNotEmpty) 'mentionedUserIds': mentionedUserIds,
      };

      final response = await _apiClient.post(
        '/post/posts',
        data: data,
        options: Options(
          headers: {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
            'Expires': '0',
          },
        ),
      );

      if (response.statusCode == 201 || response.statusCode == 200) {
        return Post.fromJson(response.data);
      } else {
        throw NetworkException(
          'Failed to share post: ${response.statusCode}',
          'sharePost',
          null,
          response.statusCode,
        );
      }
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'sharePost',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error sharing post',
        'sharePost',
        e,
      );
    }
  }

  Future<PostSaveState> savePost(String postId) async {
    try {
      final response = await _apiClient.post('/post/posts/$postId/save');
      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PostSaveState.fromJson(response.data as Map<String, dynamic>);
      }
      throw NetworkException(
        'Failed to save post: ${response.statusCode}',
        'savePost',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'savePost',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error saving post',
        'savePost',
        e,
      );
    }
  }

  Future<PostSaveState> unsavePost(String postId) async {
    try {
      final response = await _apiClient.delete('/post/posts/$postId/save');
      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PostSaveState.fromJson(response.data as Map<String, dynamic>);
      }
      throw NetworkException(
        'Failed to unsave post: ${response.statusCode}',
        'unsavePost',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'unsavePost',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error unsaving post',
        'unsavePost',
        e,
      );
    }
  }

  Future<PostPinState> pinPost(String postId) async {
    try {
      final response = await _apiClient.post('/post/posts/$postId/pin');
      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PostPinState.fromJson(response.data as Map<String, dynamic>);
      }
      throw NetworkException(
        'Failed to pin post: ${response.statusCode}',
        'pinPost',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'pinPost',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error pinning post',
        'pinPost',
        e,
      );
    }
  }

  Future<PostPinState> unpinPost(String postId) async {
    try {
      final response = await _apiClient.delete('/post/posts/$postId/pin');
      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PostPinState.fromJson(response.data as Map<String, dynamic>);
      }
      throw NetworkException(
        'Failed to unpin post: ${response.statusCode}',
        'unpinPost',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'unpinPost',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error unpinning post',
        'unpinPost',
        e,
      );
    }
  }

  Future<ProfileDepthSummary> getProfileDepth(String userId) async {
    try {
      final response = await _apiClient.get(
        '/post/posts/profile/$userId/depth',
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return ProfileDepthSummary.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw NetworkException(
        'Failed to load profile depth: ${response.statusCode}',
        'getProfileDepth',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'getProfileDepth',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error loading profile depth',
        'getProfileDepth',
        e,
      );
    }
  }

  Future<CreatorStudioDashboard> getCreatorStudioDashboard() async {
    try {
      final response = await _apiClient.get('/post/posts/creator-dashboard');

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return CreatorStudioDashboard.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw NetworkException(
        'Failed to load creator dashboard: ${response.statusCode}',
        'getCreatorStudioDashboard',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'getCreatorStudioDashboard',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error loading creator dashboard',
        'getCreatorStudioDashboard',
        e,
      );
    }
  }

  Future<PaginatedPostsResponse> getLikedPostsPaginated(
    String userId, {
    int page = 1,
    int pageSize = 10,
  }) async {
    try {
      final response = await _apiClient.get(
        '/post/posts/profile/$userId/liked',
        queryParameters: {
          'pageNumber': page.toString(),
          'pageSize': pageSize.toString(),
        },
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PaginatedPostsResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw NetworkException(
        'Failed to load liked posts: ${response.statusCode}',
        'getLikedPostsPaginated',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'getLikedPostsPaginated',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error loading liked posts',
        'getLikedPostsPaginated',
        e,
      );
    }
  }

  Future<PaginatedPostsResponse> getRepostedPostsPaginated(
    String userId, {
    int page = 1,
    int pageSize = 10,
  }) async {
    try {
      final response = await _apiClient.get(
        '/post/posts/profile/$userId/reposted',
        queryParameters: {
          'pageNumber': page.toString(),
          'pageSize': pageSize.toString(),
        },
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PaginatedPostsResponse.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw NetworkException(
        'Failed to load reposted posts: ${response.statusCode}',
        'getRepostedPostsPaginated',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'getRepostedPostsPaginated',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error loading reposted posts',
        'getRepostedPostsPaginated',
        e,
      );
    }
  }

  Future<void> trackShareEvent(
    String postId, {
    required String shareType,
    String? source,
  }) async {
    try {
      final response = await _apiClient.post(
        '/post/posts/$postId/share-events',
        data: {'shareType': shareType, if (source != null) 'source': source},
      );

      if (response.statusCode != 202 && response.statusCode != 200) {
        throw NetworkException(
          'Failed to track share event: ${response.statusCode}',
          'trackShareEvent',
          null,
          response.statusCode,
        );
      }
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'trackShareEvent',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error tracking share event',
        'trackShareEvent',
        e,
      );
    }
  }

  Future<PostShareAnalytics> getShareAnalytics(String postId) async {
    try {
      final response = await _apiClient.get(
        '/post/posts/$postId/share-analytics',
      );
      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PostShareAnalytics.fromJson(
          response.data as Map<String, dynamic>,
        );
      }
      throw NetworkException(
        'Failed to load share analytics: ${response.statusCode}',
        'getShareAnalytics',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'getShareAnalytics',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error loading share analytics',
        'getShareAnalytics',
        e,
      );
    }
  }

  Future<PostWatchProgress?> getWatchProgress(String postId) async {
    try {
      final response = await _apiClient.get(
        '/post/posts/$postId/watch-progress',
      );
      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PostWatchProgress.fromJson(
          response.data as Map<String, dynamic>,
        );
      }
      if (response.statusCode == 404) {
        return null;
      }
      throw NetworkException(
        'Failed to load watch progress: ${response.statusCode}',
        'getWatchProgress',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return null;
      }
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'getWatchProgress',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error loading watch progress',
        'getWatchProgress',
        e,
      );
    }
  }

  Future<PostWatchProgress> updateWatchProgress(
    String postId, {
    String? mediaFileId,
    required double positionSeconds,
    required double durationSeconds,
    bool completed = false,
  }) async {
    try {
      final response = await _apiClient.post(
        '/post/posts/$postId/watch-progress',
        data: {
          if (mediaFileId != null) 'mediaFileId': mediaFileId,
          'positionSeconds': positionSeconds,
          'durationSeconds': durationSeconds,
          'completed': completed,
        },
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PostWatchProgress.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      throw NetworkException(
        'Failed to update watch progress: ${response.statusCode}',
        'updateWatchProgress',
        null,
        response.statusCode,
      );
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'updateWatchProgress',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) rethrow;
      throw PostRepositoryException(
        'Unexpected error updating watch progress',
        'updateWatchProgress',
        e,
      );
    }
  }

  static int _comparePopularPosts(Post a, Post b) {
    final byViews = b.viewCount.compareTo(a.viewCount);
    if (byViews != 0) return byViews;

    final byPopularityScore = b.popularityScore.compareTo(a.popularityScore);
    if (byPopularityScore != 0) return byPopularityScore;

    final aEngagement = a.shareCount + a.reactionCount + a.commentsCount;
    final bEngagement = b.shareCount + b.reactionCount + b.commentsCount;
    final byEngagement = bEngagement.compareTo(aEngagement);
    if (byEngagement != 0) return byEngagement;

    final aLastEngagement = a.lastEngagementAt ?? a.publishedAt;
    final bLastEngagement = b.lastEngagementAt ?? b.publishedAt;
    final byLastEngagement = bLastEngagement.compareTo(aLastEngagement);
    if (byLastEngagement != 0) return byLastEngagement;

    return b.publishedAt.compareTo(a.publishedAt);
  }

  static int compareRecentPosts(Post a, Post b) {
    final byPublishedAt = b.publishedAt.compareTo(a.publishedAt);
    if (byPublishedAt != 0) return byPublishedAt;

    final byCreatedAt = b.createdAt.compareTo(a.createdAt);
    if (byCreatedAt != 0) return byCreatedAt;

    final aUpdatedAt = a.updatedAt ?? a.createdAt;
    final bUpdatedAt = b.updatedAt ?? b.createdAt;
    return bUpdatedAt.compareTo(aUpdatedAt);
  }

  Future<void> likePost(String postId) async {
    try {
      await _apiClient.post(
        '/post/reaction',
        data: {'postId': postId, 'reactionType': 'like'},
      );
    } catch (e) {
      throw Exception('Error liking post: $e');
    }
  }

  Future<void> reactToPost(String postId, String reactionType) async {
    try {
      await _apiClient.post(
        '/post/reaction',
        data: {'postId': postId, 'reactionType': reactionType.toLowerCase()},
      );
    } catch (e) {
      throw Exception('Error reacting to post: $e');
    }
  }

  Future<Post> updatePost(
    String postId, {
    required String title, // Make title required
    required String content, // Make content required
    List<String>? tags,
    String? privacy,
    List<String>? imageUrls,
    List<String>? mentionedUserIds,
  }) async {
    // Input validation
    if (postId.isEmpty) {
      throw const ValidationException(
        'postId',
        'Post ID cannot be empty',
        'updatePost',
      );
    }

    try {
      // Build update payload - match exactly what works in Postman
      // Only send title, content, imageUrls (file IDs), and privacy
      final Map<String, dynamic> data = {
        'title': title,
        'content': content,
        'imageUrls': imageUrls ?? [], // Array of file IDs
        if (privacy != null) 'privacy': privacy,
        if (mentionedUserIds != null) 'mentionedUserIds': mentionedUserIds,
      };

      final response = await _apiClient.patch(
        '/post/posts/$postId',
        data: data,
        options: Options(
          headers: {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
            'Expires': '0',
          },
        ),
      );

      if (response.statusCode == 200 || response.statusCode == 204) {
        try {
          final updatedPost = Post.fromJson(response.data);

          // Drop cached first pages so the next load shows the edit
          await _cacheManager.clear();

          return updatedPost;
        } catch (e) {
          throw DataParsingException(
            'Failed to parse updated post data',
            'updatePost',
            e,
          );
        }
      } else {
        throw NetworkException(
          'Server returned status ${response.statusCode}',
          'updatePost',
          null,
          response.statusCode,
        );
      }
    } on DioException catch (e) {
      throw NetworkException(
        'Network request failed: ${_getDioErrorMessage(e)}',
        'updatePost',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) {
        rethrow;
      }

      throw PostRepositoryException(
        'Unexpected error occurred',
        'updatePost',
        e,
      );
    }
  }

  Future<void> deletePost(String postId) async {
    try {
      final response = await _apiClient.delete(
        '/post/posts/$postId',
        options: Options(
          headers: {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
            'Expires': '0',
          },
        ),
      );

      if (response.statusCode != 200 && response.statusCode != 204) {
        throw Exception('Failed to delete post: ${response.statusCode}');
      }

      // Drop cached first pages so the next load no longer shows the post
      await _cacheManager.clear();
    } on DioException catch (e) {
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error deleting post: $e');
    }
  }

  Future<PostStats> getPostStats(String userId) async {
    final response = await _apiClient.get('/post/posts/stats/$userId');

    if (response.statusCode == 200) {
      return PostStats.fromJson(response.data);
    } else {
      throw Exception('Failed to fetch post stats');
    }
  }

  Future<PaginatedPostsResponse> getPostsByAuthorPaginated(
    String userId, {
    int page = 1,
    int pageSize = 10,
  }) async {
    // Input validation
    if (userId.isEmpty) {
      throw const ValidationException(
        'userId',
        'User ID cannot be empty',
        'getPostsByAuthor',
      );
    }

    if (userId.length < 3) {
      throw const ValidationException(
        'userId',
        'User ID must be at least 3 characters',
        'getPostsByAuthor',
      );
    }

    try {
      final response = await _apiClient.get(
        '/post/posts/author/$userId',
        queryParameters: {
          'pageNumber': page.toString(),
          'pageSize': pageSize.toString(),
        },
      );

      if (response.statusCode == 200) {
        // Check if response is paginated
        if (response.data is Map<String, dynamic> &&
            response.data.containsKey('items') &&
            response.data.containsKey('hasNextPage')) {
          return PaginatedPostsResponse.fromJson(response.data);
        } else {
          // Fallback for non-paginated response - wrap in PaginatedPostsResponse
          final posts = _parsePostsResponse(response.data, 'getPostsByAuthor');
          return PaginatedPostsResponse(
            items: posts,
            currentPage: page,
            pageSize: pageSize,
            totalCount: posts.length,
            totalPages: 1,
            hasPreviousPage: false,
            hasNextPage: false,
          );
        }
      } else {
        throw NetworkException(
          'Server returned status ${response.statusCode}',
          'getPostsByAuthor',
          null,
          response.statusCode,
        );
      }
    } on DioException catch (e) {
      throw NetworkException(
        'Network request failed: ${_getDioErrorMessage(e)}',
        'getPostsByAuthor',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) {
        rethrow;
      }

      throw PostRepositoryException(
        'Unexpected error occurred',
        'getPostsByAuthor',
        e,
      );
    }
  }

  @Deprecated('Use getPostsByAuthorPaginated instead')
  Future<List<Post>> getPostsByAuthor(String userId) async {
    final response = await getPostsByAuthorPaginated(
      userId,
      page: 1,
      pageSize: 10,
    );
    return response.items;
  }

  /// Helper method to parse posts response with comprehensive error handling
  List<Post> _parsePostsResponse(dynamic data, String operation) {
    try {
      if (data is List) {
        return data
            .whereType<Map<String, dynamic>>()
            .map((json) {
              try {
                return Post.fromJson(json);
              } catch (error) {
                return null;
              }
            })
            .whereType<Post>()
            .toList();
      } else if (data is Map<String, dynamic>) {
        final responseMap = data;

        // Check if it's a paginated response with items field
        if (responseMap.containsKey('items') && responseMap['items'] is List) {
          final items = responseMap['items'] as List;
          return _parsePostsResponse(items, operation);
        }
        // Check if it's a response with posts field
        else if (responseMap.containsKey('posts') &&
            responseMap['posts'] is List) {
          final posts = responseMap['posts'] as List;
          return _parsePostsResponse(posts, operation);
        }
        // Handle single post wrapped in object
        else {
          try {
            return [Post.fromJson(responseMap)];
          } catch (error) {
            return [];
          }
        }
      } else {
        throw DataParsingException(
          'Expected List or Map for posts data, got ${data.runtimeType}',
          operation,
        );
      }
    } catch (e) {
      if (e is DataParsingException) {
        rethrow;
      }

      throw DataParsingException(
        'Failed to parse posts response',
        operation,
        e,
      );
    }
  }

  /// Helper method to extract meaningful error messages from DioException
  String _getDioErrorMessage(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
        return 'Connection timeout - please check your internet connection';
      case DioExceptionType.receiveTimeout:
        return 'Server response timeout - please try again';
      case DioExceptionType.sendTimeout:
        return 'Request timeout - please try again';
      case DioExceptionType.transformTimeout:
        return 'Response processing timeout - please try again';
      case DioExceptionType.badResponse:
        return 'Server error (${e.response?.statusCode})';
      case DioExceptionType.cancel:
        return 'Request was cancelled';
      case DioExceptionType.connectionError:
        return 'Connection failed - please check your internet connection';
      case DioExceptionType.badCertificate:
        return 'SSL certificate error';
      case DioExceptionType.unknown:
        return e.message ?? 'Unknown network error occurred';
    }
  }

  Future<void> reportPost(String postId, {String? reason}) async {
    if (postId.trim().isEmpty) {
      throw const ValidationException(
        'postId',
        'Post ID cannot be empty',
        'reportPost',
      );
    }

    try {
      final payload = <String, dynamic>{};
      final trimmedReason = reason?.trim();
      if (trimmedReason != null && trimmedReason.isNotEmpty) {
        payload['reason'] = trimmedReason;
      }

      final response = await _apiClient.post(
        '/post/posts/$postId/report',
        data: payload.isEmpty ? null : payload,
      );

      if (response.statusCode != 200 && response.statusCode != 201) {
        throw NetworkException(
          'Server returned status ${response.statusCode}',
          'reportPost',
          null,
          response.statusCode,
        );
      }
    } on DioException catch (e) {
      throw NetworkException(
        'Network request failed: ${_getDioErrorMessage(e)}',
        'reportPost',
        e,
        e.response?.statusCode,
      );
    } catch (e) {
      if (e is PostRepositoryException) {
        rethrow;
      }
      throw PostRepositoryException(
        'Unexpected error occurred',
        'reportPost',
        e,
      );
    }
  }

  Future<Post> createPostWithImages({
    required String title,
    required String content,
    List<String> tags = const [],
    String privacy = 'Public',
    List<File> imageFiles = const [],
    File? videoFile,
    List<String> mentionedUserIds = const [],
  }) async {
    try {
      final List<Map<String, String>> uploadedMedia = [];
      final imagePickerRepository = ImagePickerRepository();

      // Upload video first
      if (videoFile != null) {
        try {
          final videoId = await imagePickerRepository.uploadImage(
            'user',
            videoFile,
          );
          uploadedMedia.add({'id': videoId, 'type': 'video'});
        } catch (e) {
          throw Exception('Failed to upload video: ${e.toString()}');
        }
      }

      // Upload images
      if (imageFiles.isNotEmpty) {
        try {
          final uploadFutures =
              imageFiles.map((imageFile) async {
                final imageId = await imagePickerRepository.uploadImage(
                  'user',
                  imageFile,
                );
                return {'id': imageId, 'type': 'image'};
              }).toList();

          final uploadedImages = await Future.wait(uploadFutures);
          uploadedMedia.addAll(uploadedImages);
        } catch (e) {
          throw Exception('Failed to upload images: ${e.toString()}');
        }
      }

      // Convert to JSON string
      final fileUrls = uploadedMedia.map((media) => jsonEncode(media)).toList();

      // Now create the post
      return await createPost(
        title: title,
        content: content,
        tags: tags,
        privacy: privacy,
        imageUrls: fileUrls,
        mentionedUserIds: mentionedUserIds,
      );
    } catch (e) {
      rethrow;
    }
  }

  Future<Map<String, String>> getUserProfileData() async {
    try {
      final profileRepository = ProfileRepository();
      final profilePicture = await profileRepository.getUserProfilePicture();
      final fullName = await profileRepository.getUserFullName();

      return {'profilePicture': profilePicture ?? '', 'fullName': fullName};
    } catch (e) {
      throw Exception('Failed to load user profile: ${e.toString()}');
    }
  }

  // Clear cache method for when new posts are created
  static Future<void> clearCache() async {
    await _cacheManager.clear();
  }

  Future<void> approvePost(String postId) async {
    try {
      final response = await _apiClient.post('/v1/post/posts/$postId/approve');
      if (response.statusCode != 200 && response.statusCode != 204) {
        throw Exception('Failed to approve post: ${response.statusCode}');
      }
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'approvePost',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> rejectPost(String postId) async {
    try {
      final response = await _apiClient.post('/v1/post/posts/$postId/reject');
      if (response.statusCode != 200 && response.statusCode != 204) {
        throw Exception('Failed to reject post: ${response.statusCode}');
      }
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'rejectPost',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> hidePost(String postId) async {
    try {
      final response = await _apiClient.post('/v1/post/posts/$postId/hide');
      if (response.statusCode != 200 && response.statusCode != 204) {
        throw Exception('Failed to hide post: ${response.statusCode}');
      }
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'hidePost',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> showPost(String postId) async {
    try {
      final response = await _apiClient.post('/v1/post/posts/$postId/show');
      if (response.statusCode != 200 && response.statusCode != 204) {
        throw Exception('Failed to show post: ${response.statusCode}');
      }
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'showPost',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> setPostCommentsEnabled(String postId, bool enabled) async {
    try {
      final action = enabled ? 'enable' : 'disable';
      final response = await _apiClient.post(
        '/v1/post/posts/$postId/comments/$action',
      );
      if (response.statusCode != 200 && response.statusCode != 204) {
        throw Exception('Failed to update comments: ${response.statusCode}');
      }
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'setPostCommentsEnabled',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<void> setPostLocked(String postId, bool locked) async {
    try {
      final action = locked ? 'lock' : 'unlock';
      final response = await _apiClient.post('/v1/post/posts/$postId/$action');
      if (response.statusCode != 200 && response.statusCode != 204) {
        throw Exception('Failed to update lock state: ${response.statusCode}');
      }
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'setPostLocked',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<PostPinState> setCommunityPostPinned(
    String postId,
    bool pinned,
  ) async {
    try {
      final response =
          pinned
              ? await _apiClient.post('/v1/post/posts/$postId/community-pin')
              : await _apiClient.delete('/v1/post/posts/$postId/community-pin');
      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return PostPinState.fromJson(response.data as Map<String, dynamic>);
      }
      throw Exception('Failed to update community pin: ${response.statusCode}');
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'setCommunityPostPinned',
        e,
        e.response?.statusCode,
      );
    }
  }

  Future<PaginatedPostsResponse> getPendingGroupPosts(
    String groupId, {
    int pageNumber = 1,
    int pageSize = 20,
  }) async {
    try {
      final response = await _apiClient.get(
        '/v1/post/posts/groups/$groupId/pending',
        queryParameters: {
          'pageNumber': pageNumber.toString(),
          'pageSize': pageSize.toString(),
        },
      );
      if (response.statusCode == 200) {
        if (response.data is Map<String, dynamic>) {
          return PaginatedPostsResponse.fromJson(
            response.data as Map<String, dynamic>,
          );
        }
        throw Exception('Unexpected response format');
      }
      throw Exception('Failed to load pending posts: ${response.statusCode}');
    } on DioException catch (e) {
      final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
      throw NetworkException(
        errorInfo.technicalMessage,
        'getPendingGroupPosts',
        e,
        e.response?.statusCode,
      );
    }
  }

  // Get cache statistics for monitoring
  static Map<String, dynamic> getCacheStats() {
    return _cacheManager.getStats();
  }
}

class CacheEntry {
  final dynamic data;
  final DateTime timestamp;
  final int accessCount;
  final DateTime lastAccessed;

  CacheEntry(this.data, this.timestamp, [this.accessCount = 1])
    : lastAccessed = DateTime.now();

  CacheEntry copyWithAccess() {
    return CacheEntry(data, timestamp, accessCount + 1);
  }

  bool isExpired(Duration maxAge) {
    return DateTime.now().difference(timestamp) > maxAge;
  }
}

/// Thread-safe cache manager with automatic cleanup and size limits
class _CacheManager {
  final Map<String, CacheEntry> _cache = <String, CacheEntry>{};
  final Queue<String> _accessOrder = Queue<String>();
  Timer? _cleanupTimer;
  static const Duration _cleanupInterval = Duration(minutes: 1);

  /// Bumped by [clear], so a load that started before it can skip caching.
  int generation = 0;

  _CacheManager() {
    _startPeriodicCleanup();
    // The key holds no user id: one account's first pages are never kept
    // for the next one, on logout or on an expired session.
    SessionCleanup.register(clear);
  }

  Future<dynamic> get(String key) async {
    final entry = _cache[key];
    if (entry == null) return null;

    if (entry.isExpired(const Duration(minutes: 5))) {
      _cache.remove(key);
      _accessOrder.remove(key);
      return null;
    }

    // Update access information for LRU
    _cache[key] = entry.copyWithAccess();
    _accessOrder.remove(key);
    _accessOrder.addLast(key);

    return entry.data;
  }

  Future<void> put(String key, dynamic data) async {
    // Enforce size limit with LRU eviction
    while (_cache.length >= 100) {
      final oldestKey = _accessOrder.removeFirst();
      _cache.remove(oldestKey);
    }

    _cache[key] = CacheEntry(data, DateTime.now());
    _accessOrder.remove(key); // Remove if already exists
    _accessOrder.addLast(key);
  }

  Future<void> clear() async {
    _cache.clear();
    _accessOrder.clear();
    generation++;
  }

  Map<String, dynamic> getStats() {
    int expiredCount = 0;
    int validCount = 0;

    for (final entry in _cache.values) {
      if (entry.isExpired(const Duration(minutes: 5))) {
        expiredCount++;
      } else {
        validCount++;
      }
    }

    return {
      'totalEntries': _cache.length,
      'validEntries': validCount,
      'expiredEntries': expiredCount,
      'maxSize': 100,
      'lastCleanup': _lastCleanupTime?.toIso8601String() ?? 'Never',
    };
  }

  DateTime? _lastCleanupTime;

  void _startPeriodicCleanup() {
    _cleanupTimer = Timer.periodic(_cleanupInterval, (_) => _cleanup());
  }

  void _cleanup() {
    final keysToRemove = <String>[];

    for (final entry in _cache.entries) {
      if (entry.value.isExpired(const Duration(minutes: 5))) {
        keysToRemove.add(entry.key);
      }
    }

    for (final key in keysToRemove) {
      _cache.remove(key);
      _accessOrder.remove(key);
    }

    _lastCleanupTime = DateTime.now();
  }

  void dispose() {
    _cleanupTimer?.cancel();
    _cache.clear();
    _accessOrder.clear();
  }
}
