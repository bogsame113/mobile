import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/session_cleanup.dart';
import '../../../core/network/network_error_analyzer.dart';
import '../models/reaction_model.dart';
import 'reaction_batcher.dart';

typedef _CachedSummary = ({DateTime at, dynamic value});

class ReactionRepository {
  final ApiClient _apiClient;
  final bool _useDevMode = true; // Set to true to use mock data when API fails

  ReactionRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  // Shared by every repository instance, since the feed creates one per card.
  static final ReactionLookupBatcher<Map<String, dynamic>?>
  _userReactionBatcher = ReactionLookupBatcher<Map<String, dynamic>?>(
    bulk:
        (api, refs) =>
            ReactionRepository(apiClient: api)._fetchUserReactionsBulk(refs),
    single:
        (api, ref) => ReactionRepository(
          apiClient: api,
        )._loadUserReaction(ref.contentType, ref.contentId),
  );

  static final ReactionLookupBatcher<dynamic> _summaryBatcher =
      ReactionLookupBatcher<dynamic>(
        bulk:
            (api, refs) =>
                ReactionRepository(apiClient: api)._fetchSummariesBulk(refs),
        single:
            (api, ref) => ReactionRepository(
              apiClient: api,
            ).getReactionSummary(ref.contentType, ref.contentId),
      );

  // ponytail: 60 s map cache; move the summary into the post payload if the
  // endpoint stays hot after the feed stops keeping every card alive.
  /// The feed card's mount-time reads (batched summary, v2 summary, user reaction) are
  /// reused for this long, so a card scrolled back into view does not ask again.
  static const Duration summaryCacheTtl = Duration(seconds: 60);
  // Three keys for each card (batched summary, latest reactors, user reaction):
  // 600 entries cover 200 cards, so a long feed flung back within the minute
  // is still served from the cache.
  static const int _maxSummaryEntries = 600;
  static final Map<String, _CachedSummary> _summaryCache = _newSummaryCache();

  /// Bumped when the cache is cleared (the session ends) or some content is invalidated.
  /// A read that started before the bump does not store its result, which may already be
  /// out of date. Same pattern as ConnectionsCache._generation.
  static int _summaryGeneration = 0;

  static Map<String, _CachedSummary> _newSummaryCache() {
    final cache = <String, _CachedSummary>{};
    // One account's summaries are never kept for the next one.
    SessionCleanup.register(() {
      cache.clear();
      _summaryGeneration++;
    });
    return cache;
  }

  /// The reactions a user can pick from: the same for every post and for the
  /// whole session. The first read is kept and shared, see
  /// [getAvailableReactions].
  static Future<List<Reaction>>? _availableReactions;

  static void _forgetAvailableReactions() => _availableReactions = null;

  /// Clock for the cache; tests replace it.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  /// Forgets what is kept in memory: the cached reads and the available
  /// reactions.
  @visibleForTesting
  static void clearSummaryCache() {
    _summaryCache.clear();
    _availableReactions = null;
  }

  @visibleForTesting
  static int get summaryCacheLength => _summaryCache.length;

  /// Forgets the cached reads for one piece of content (its summaries and the user's
  /// reaction), e.g. after the user reacts. Reads already in flight are not stored either.
  /// The reaction calls run it before their request and again after it: a card
  /// that mounts during the round trip reads, and caches, the state from before
  /// the reaction.
  static void invalidateSummaries(String contentType, String contentId) {
    _summaryGeneration++;
    final prefix = '$contentType|$contentId|';
    _summaryCache.removeWhere((key, _) => key.startsWith(prefix));
  }

  /// Only posts are cached: a comment tile reads before its reaction invalidates, so
  /// comments always ask the server.
  static bool _isCacheable(String contentType) => contentType == 'post';

  /// A clock moved backwards (negative age) counts as expired.
  static bool _isFresh(DateTime at) {
    final age = now().difference(at);
    return age >= Duration.zero && age < summaryCacheTtl;
  }

  Future<T> _cached<T>(
    String key,
    Future<T> Function() load, {
    required bool cacheable,
  }) async {
    if (!cacheable) return load();
    final hit = _summaryCache[key];
    if (hit != null && _isFresh(hit.at)) return hit.value as T;
    final generation = _summaryGeneration;
    final value = await load();
    // Invalidated or cleared (logout) while loading: the caller gets the value, nothing is kept.
    if (generation != _summaryGeneration) return value;
    _summaryCache.remove(key); // stored last, so keys.first is always the oldest entry
    _summaryCache[key] = (at: now(), value: value);
    if (_summaryCache.length > _maxSummaryEntries) {
      _summaryCache.removeWhere((_, entry) => !_isFresh(entry.at));
      while (_summaryCache.length > _maxSummaryEntries) {
        _summaryCache.remove(_summaryCache.keys.first);
      }
    }
    return value;
  }

  /// [getUserReaction] for a feed: the lookups made together (one per card)
  /// go to the server as one request. A post's reaction is cached for [summaryCacheTtl].
  Future<Map<String, dynamic>?> getUserReactionBatched({
    required String contentType,
    required String contentId,
  }) async {
    try {
      return await _cached(
        '$contentType|$contentId|user',
        () => _userReactionBatcher.load(_apiClient, ReactionContentRef(contentType, contentId)),
        cacheable: _isCacheable(contentType),
      );
    } catch (_) {
      // A failed lookup reads as "no reaction", as in getUserReaction, but is never kept.
      return null;
    }
  }

  /// [getReactionSummary] for a feed, batched like [getUserReactionBatched]. A post's
  /// summary is cached for [summaryCacheTtl].
  Future<dynamic> getReactionSummaryBatched(String contentType, String contentId) =>
      _cached(
        '$contentType|$contentId|batched',
        () => _summaryBatcher.load(_apiClient, ReactionContentRef(contentType, contentId)),
        cacheable: _isCacheable(contentType),
      );

  List<Map<String, String>> _bulkItems(List<ReactionContentRef> refs) => [
    for (final ref in refs)
      {'content_type': ref.contentType, 'content_id': ref.contentId},
  ];

  Future<Map<String, Map<String, dynamic>?>> _fetchUserReactionsBulk(
    List<ReactionContentRef> refs,
  ) async {
    final response = await _apiClient.post(
      '/reactions/user-reactions-bulk',
      data: _bulkItems(refs),
    );
    final data = response.data;
    // The server answers an internal failure with an empty list, which is not
    // "no reactions": treat it as no answer.
    if (response.statusCode != 200 || data is! List || data.isEmpty) {
      throw Exception('Bulk user reactions unavailable.');
    }

    final answers = <String, Map<String, dynamic>?>{};
    for (final entry in data) {
      if (entry is! Map) continue;
      final type = entry['content_type']?.toString();
      final id = entry['content_id']?.toString();
      if (type == null || id == null) continue;
      final reaction = entry['user_reaction'];
      answers[ReactionContentRef(type, id).key] =
          reaction is Map<String, dynamic>
              ? _normalizeUserReactionPayload(reaction)
              : null;
    }
    return answers;
  }

  Future<Map<String, dynamic>> _fetchSummariesBulk(
    List<ReactionContentRef> refs,
  ) async {
    final response = await _apiClient.post(
      '/reactions/bulk-summary',
      data: _bulkItems(refs),
    );
    final data = response.data;
    if (response.statusCode != 200 || data is! List) {
      throw Exception('Bulk reaction summary unavailable.');
    }

    final answers = <String, dynamic>{};
    for (final entry in data) {
      if (entry is! Map) continue;
      final type = entry['content_type']?.toString();
      final id = entry['content_id']?.toString();
      final reactions = entry['reactions'];
      if (type == null || id == null || reactions is! List) continue;
      answers[ReactionContentRef(type, id).key] = reactions;
    }
    return answers;
  }

  String _normalizeErrorMessage(
    Object error, {
    required String fallback,
  }) {
    if (error is DioException) {
      final info = NetworkErrorAnalyzer.analyzeError(error);
      switch (info.type) {
        case NetworkErrorType.timeout:
          return 'Connection is too slow. Try again.';
        case NetworkErrorType.noInternet:
          return 'No internet connection.';
        case NetworkErrorType.serverError:
          return 'Server is temporarily unavailable.';
        case NetworkErrorType.unauthorized:
          return 'Please log in again.';
        case NetworkErrorType.rateLimited:
          return 'Too many requests. Please wait a moment.';
        case NetworkErrorType.notFound:
          return 'Content is unavailable.';
        case NetworkErrorType.badRequest:
        case NetworkErrorType.unknown:
          return info.userFriendlyMessage.trim().isNotEmpty
              ? info.userFriendlyMessage
              : fallback;
      }
    }

    final message = error.toString().replaceFirst('Exception: ', '').trim();
    return message.isNotEmpty ? message : fallback;
  }

  Future<List<Reaction>> getAllAvailableReactions() async {
    try {
      // Log the request for debugging

      // Use the full endpoint path as specified in the requirements
      final String endpoint = '/reactions/get-all-available-reactions';

      // Ensure we have an access token
      final prefs = await SharedPreferences.getInstance();
      final accessToken = prefs.getString('access_token');

      if (accessToken == null || accessToken.isEmpty) {
        if (_useDevMode) {
          return _getMockReactions();
        }
        throw Exception('Authentication required. Please log in again.');
      }

      final response = await _apiClient.get(endpoint);

      if (response.statusCode == 200) {
        if (response.data is List) {
          final List<dynamic> reactionsJson = response.data;

          return reactionsJson.map((json) => Reaction.fromJson(json)).toList();
        } else if (response.data is Map<String, dynamic>) {
          // Handle case where response might be wrapped in a data object
          final Map<String, dynamic> responseMap = response.data;

          if (responseMap.containsKey('data')) {
            final List<dynamic> reactionsJson = responseMap['data'];

            return reactionsJson
                .map((json) => Reaction.fromJson(json))
                .toList();
          }

          if (_useDevMode) {
            return _getMockReactions();
          }
          throw Exception('Unexpected response format: ${response.data}');
        } else {
          if (_useDevMode) {
            return _getMockReactions();
          }
          throw Exception(
            'Unexpected response format: ${response.data.runtimeType}',
          );
        }
      } else if (response.statusCode == 401 || response.statusCode == 422) {
        if (_useDevMode) {
          return _getMockReactions();
        }
        throw Exception('Authentication failed. Please log in again.');
      } else {
        if (_useDevMode) {
          return _getMockReactions();
        }
        throw Exception('Failed to load reactions: ${response.statusCode}');
      }
    } on DioException catch (e) {
      if (e.response != null) {}

      if (_useDevMode) {
        return _getMockReactions();
      }

      throw Exception(
        _normalizeErrorMessage(
          e,
          fallback: 'Unable to load reactions.',
        ),
      );
    } catch (e) {
      if (_useDevMode) {
        return _getMockReactions();
      }

      throw Exception(
        _normalizeErrorMessage(
          e,
          fallback: 'Unable to load reactions.',
        ),
      );
    }
  }

  Future<void> addReactionToPost(String postId, String reactionId) async {
    invalidateSummaries('post', postId);
    try {
      // Use the ApiClient with proper query parameters
      final String endpoint = '/reactions/react-to-post';
      final Map<String, dynamic> queryParams = {
        'post_id': postId,
        'reaction_id': reactionId,
      };

      await _apiClient.post(endpoint, queryParameters: queryParams);
    } catch (e) {
      if (_useDevMode) {
        return;
      }

      throw Exception(
        _normalizeErrorMessage(
          e,
          fallback: 'Unable to add reaction.',
        ),
      );
    } finally {
      invalidateSummaries('post', postId); // again, see invalidateSummaries
    }
  }

  Future<void> deleteReactionFromPost(String postId) async {
    invalidateSummaries('post', postId);
    try {
      // Use the correct endpoint based on environment
      final isProd = const bool.fromEnvironment('dart.vm.product');
      final String endpoint =
          isProd
              ? '/reactions/react-to-post/$postId'
              : '/reactions/react-to-post/$postId';

      await _apiClient.delete(endpoint);
    } catch (e) {
      if (_useDevMode) {
        return;
      }

      throw Exception(
        _normalizeErrorMessage(
          e,
          fallback: 'Unable to remove reaction.',
        ),
      );
    } finally {
      invalidateSummaries('post', postId); // again, see invalidateSummaries
    }
  }

  // Mock data for development and testing
  List<Reaction> _getMockReactions() {
    final now = DateTime.now();
    return [
      Reaction(
        id: '967e19b0-69b4-45cb-a667-ebfbb7bf026c',
        name: 'like',
        createdAt: now,
        updatedAt: now,
      ),
      Reaction(
        id: 'f1f735ad-1e44-451a-8478-cf9caa394e28',
        name: 'love',
        createdAt: now,
        updatedAt: now,
      ),
      Reaction(
        id: 'c162fdb4-a46d-42eb-b7d8-98496f270be8',
        name: 'funny',
        createdAt: now,
        updatedAt: now,
      ),
      Reaction(
        id: 'f2fba8b1-bf13-4f0f-a618-11594c525c5c',
        name: 'sad',
        createdAt: now,
        updatedAt: now,
      ),
    ];
  }

  /// The reactions a user can pick from. The feed asks once for every card it
  /// mounts and the answer never changes within a session, so the first read is
  /// kept: calls made while it is on its way share it, later ones get a copy
  /// of its result. A failed read or an empty list is not kept, so the next
  /// call asks again.
  Future<List<Reaction>> getAvailableReactions() {
    final read = _availableReactions ??= _startAvailableReactionsRead();
    return read.then((reactions) => List<Reaction>.of(reactions));
  }

  Future<List<Reaction>> _startAvailableReactionsRead() {
    // Registered here as well as with the summary cache: this can be the first
    // read of a session.
    SessionCleanup.register(_forgetAvailableReactions);
    final read = _loadAvailableReactions();
    void forgetThisRead() {
      if (identical(_availableReactions, read)) _availableReactions = null;
    }

    // A failed read is not kept, and neither is an empty list: it is no answer
    // that is good for the session, and every card would show it until logout.
    read.then<void>(
      (reactions) {
        if (reactions.isEmpty) forgetThisRead();
      },
      onError: (Object _) => forgetThisRead(),
    );
    return read;
  }

  // New endpoint for reactions API
  Future<List<Reaction>> _loadAvailableReactions() async {
    try {
      final response = await _apiClient.get('/reactions/available');

      if (response.statusCode == 200) {
        if (response.data is List) {
          final List<dynamic> reactionsJson = response.data;

          // Map the new API format to Reaction objects
          return reactionsJson.map((json) {
            return Reaction(
              id: json['id'] ?? '',
              name: json['name'] ?? '',
              createdAt: DateTime.now(), // New API doesn't provide these
              updatedAt: DateTime.now(), // New API doesn't provide these
            );
          }).toList();
        } else if (response.data is Map<String, dynamic>) {
          final Map<String, dynamic> responseMap = response.data;
          if (responseMap.containsKey('data')) {
            final List<dynamic> reactionsJson = responseMap['data'];

            return reactionsJson.map((json) {
              return Reaction(
                id: json['id'] ?? '',
                name: json['name'] ?? '',
                createdAt: DateTime.now(),
                updatedAt: DateTime.now(),
              );
            }).toList();
          }
        }
      }

      throw Exception('Unable to load reactions.');
    } catch (e) {
      throw Exception(
        _normalizeErrorMessage(
          e,
          fallback: 'Unable to load reactions.',
        ),
      );
    }
  }

  Future<dynamic> getReactionSummary(
    String contentType,
    String contentId,
  ) async {
    final String endpoint = '/v2/reactions/summary';
    final Map<String, dynamic> queryParams = {
      'content_type': contentType,
      'content_id': contentId,
    };

    final response = await _apiClient.get(
      endpoint,
      queryParameters: queryParams,
    );

    // The API returns a List directly, so return response.data
    return response.data;
  }

  Future<Map<String, dynamic>> toggleReaction(
    String contentType,
    String contentId,
    String reactionId,
  ) async {
    invalidateSummaries(contentType, contentId);
    try {
      final String endpoint = '/reactions/toggle';
      final Map<String, dynamic> queryParams = {
        'content_type': contentType,
        'content_id': contentId,
        'reaction_id': reactionId,
      };

      final response = await _apiClient.post(
        endpoint,
        queryParameters: queryParams,
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return response.data;
      }

      throw Exception('Unable to update reaction.');
    } catch (e) {
      throw Exception(
        _normalizeErrorMessage(
          e,
          fallback: 'Unable to update reaction.',
        ),
      );
    } finally {
      invalidateSummaries(contentType, contentId); // again
    }
  }

  /// Fetch the current user's reaction for a given content (post, comment, etc.)
  Future<Map<String, dynamic>?> getUserReaction({
    required String contentType,
    required String contentId,
  }) async {
    try {
      return await _loadUserReaction(contentType, contentId);
    } catch (e) {
      return null;
    }
  }

  /// [getUserReaction] without the catch: a failed request throws, so a cache can tell
  /// it from "no reaction".
  Future<Map<String, dynamic>?> _loadUserReaction(
    String contentType,
    String contentId,
  ) async {
    final String endpoint = '/reactions/user-reaction';
    final Map<String, dynamic> queryParams = {
      'content_type': contentType,
      'content_id': contentId,
    };

    final response = await _apiClient.get(
      endpoint,
      queryParameters: queryParams,
    );
    if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
      return _normalizeUserReactionPayload(
        response.data as Map<String, dynamic>,
      );
    }
    return null;
  }

  Map<String, dynamic> _normalizeUserReactionPayload(
    Map<String, dynamic> payload,
  ) {
    final Map<String, dynamic> source =
        payload['data'] is Map<String, dynamic>
            ? payload['data'] as Map<String, dynamic>
            : payload;

    String? readString(List<String> keys) {
      for (final key in keys) {
        final value = source[key];
        if (value == null) continue;
        final text = value.toString().trim();
        if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
      }
      return null;
    }

    final normalized = <String, dynamic>{...source};
    final id = readString(['id']);
    final userId = readString(['user_id', 'userId']);
    final contentType = readString(['content_type', 'contentType']);
    final contentId = readString(['content_id', 'contentId']);
    final reactionId = readString(['reaction_id', 'reactionId']);
    final reactionName = readString(['reaction_name', 'reactionName']);
    final emoji = readString(['emoji']);

    if (id != null) normalized['id'] = id;
    if (userId != null) {
      normalized['user_id'] = userId;
      normalized['userId'] = userId;
    }
    if (contentType != null) {
      normalized['content_type'] = contentType;
      normalized['contentType'] = contentType;
    }
    if (contentId != null) {
      normalized['content_id'] = contentId;
      normalized['contentId'] = contentId;
    }
    if (reactionId != null) {
      normalized['reaction_id'] = reactionId;
      normalized['reactionId'] = reactionId;
    }
    if (reactionName != null) {
      normalized['reaction_name'] = reactionName;
      normalized['reactionName'] = reactionName;
    }
    if (emoji != null) normalized['emoji'] = emoji;

    return normalized;
  }

  /// Asks the server, unless the caller opts in with [cache]: then a post's summary is
  /// reused for [summaryCacheTtl] and the caller must not modify what it gets back.
  /// Only the feed card opts in. The reactors page appends to the lists it receives,
  /// so it always asks the server, and so do comments.
  Future<dynamic> getReactionSummary2(
    String contentType,
    String contentId, {
    int? page,
    int? size,
    bool? includeUsers,
    String? reactionType,
    bool cache = false,
  }) => _cached(
    '$contentType|$contentId|v2|$page|$size|$includeUsers|$reactionType',
    () => _fetchReactionSummary2(
      contentType,
      contentId,
      page: page,
      size: size,
      includeUsers: includeUsers,
      reactionType: reactionType,
    ),
    cacheable: cache && _isCacheable(contentType),
  );

  Future<dynamic> _fetchReactionSummary2(
    String contentType,
    String contentId, {
    int? page,
    int? size,
    bool? includeUsers,
    String? reactionType,
  }) async {
    try {
      final String endpoint = '/v2/reactions/summary';
      final Map<String, dynamic> queryParams = {
        'content_type': contentType,
        'content_id': contentId,
      };

      // Add optional parameters if provided
      if (page != null) queryParams['page'] = page;
      if (size != null) queryParams['size'] = size;
      if (includeUsers != null) queryParams['include_users'] = includeUsers;
      if (reactionType != null && reactionType.isNotEmpty) {
        queryParams['reaction_type'] = reactionType;
      }

      final response = await _apiClient.get(
        endpoint,
        queryParameters: queryParams,
      );

      if (response.statusCode == 200) {
        return response.data;
      } else {
        throw Exception(
          'Failed to load reaction summary: ${response.statusCode}',
        );
      }
    } on DioException catch (e) {
      if (e.response != null) {}

      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error processing reaction summary: $e');
    }
  }
}
