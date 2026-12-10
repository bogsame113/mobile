import 'post_model.dart';

class CreatorStudioDashboard {
  final String userId;
  final int totalPosts;
  final int mediaPostsCount;
  final int totalViews;
  final int totalShareActions;
  final int totalReactions;
  final int totalComments;
  final int totalWatchSessions;
  final int completedWatchSessions;
  final int uniqueViewers;
  final double averageCompletionRate;
  final DateTime? lastPublishedAt;
  final List<CreatorStudioHashtagInsight> topHashtags;
  final List<CreatorStudioTopPost> topPosts;

  const CreatorStudioDashboard({
    required this.userId,
    this.totalPosts = 0,
    this.mediaPostsCount = 0,
    this.totalViews = 0,
    this.totalShareActions = 0,
    this.totalReactions = 0,
    this.totalComments = 0,
    this.totalWatchSessions = 0,
    this.completedWatchSessions = 0,
    this.uniqueViewers = 0,
    this.averageCompletionRate = 0,
    this.lastPublishedAt,
    this.topHashtags = const [],
    this.topPosts = const [],
  });

  /// Reactions, comments and shares together.
  int get totalInteractions =>
      totalReactions + totalComments + totalShareActions;

  /// Interactions per view, as a percentage. Zero when there are no views.
  double get engagementRate =>
      totalViews <= 0 ? 0 : totalInteractions * 100 / totalViews;

  factory CreatorStudioDashboard.fromJson(Map<String, dynamic> json) {
    return CreatorStudioDashboard(
      userId: (json['userId'] ?? json['user_id'] ?? '').toString(),
      totalPosts: _readInt(json['totalPosts']),
      mediaPostsCount: _readInt(json['mediaPostsCount']),
      totalViews: _readInt(json['totalViews']),
      totalShareActions: _readInt(json['totalShareActions']),
      totalReactions: _readInt(json['totalReactions']),
      totalComments: _readInt(json['totalComments']),
      totalWatchSessions: _readInt(json['totalWatchSessions']),
      completedWatchSessions: _readInt(json['completedWatchSessions']),
      uniqueViewers: _readInt(json['uniqueViewers']),
      averageCompletionRate: _readDouble(json['averageCompletionRate']),
      lastPublishedAt: _readDateTime(json['lastPublishedAt']),
      topHashtags:
          (json['topHashtags'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(CreatorStudioHashtagInsight.fromJson)
              .toList(),
      topPosts:
          (json['topPosts'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(CreatorStudioTopPost.fromJson)
              .toList(),
    );
  }
}

class CreatorStudioHashtagInsight {
  final String hashtag;
  final int postCount;
  final int mediaPostsCount;
  final int totalViews;
  final int totalShareActions;
  final int totalReactions;
  final int totalComments;
  final int totalWatchSessions;
  final int completedWatchSessions;
  final double averageCompletionRate;
  final double performanceScore;

  const CreatorStudioHashtagInsight({
    required this.hashtag,
    this.postCount = 0,
    this.mediaPostsCount = 0,
    this.totalViews = 0,
    this.totalShareActions = 0,
    this.totalReactions = 0,
    this.totalComments = 0,
    this.totalWatchSessions = 0,
    this.completedWatchSessions = 0,
    this.averageCompletionRate = 0,
    this.performanceScore = 0,
  });

  factory CreatorStudioHashtagInsight.fromJson(Map<String, dynamic> json) {
    return CreatorStudioHashtagInsight(
      hashtag: (json['hashtag'] ?? '').toString(),
      postCount: _readInt(json['postCount']),
      mediaPostsCount: _readInt(json['mediaPostsCount']),
      totalViews: _readInt(json['totalViews']),
      totalShareActions: _readInt(json['totalShareActions']),
      totalReactions: _readInt(json['totalReactions']),
      totalComments: _readInt(json['totalComments']),
      totalWatchSessions: _readInt(json['totalWatchSessions']),
      completedWatchSessions: _readInt(json['completedWatchSessions']),
      averageCompletionRate: _readDouble(json['averageCompletionRate']),
      performanceScore: _readDouble(json['performanceScore']),
    );
  }
}

class CreatorStudioTopPost {
  final Post post;
  final int totalViews;
  final int totalShareActions;
  final int uniqueSharers;
  final int totalWatchSessions;
  final int completedWatchSessions;
  final double averageCompletionRate;
  final double performanceScore;

  const CreatorStudioTopPost({
    required this.post,
    this.totalViews = 0,
    this.totalShareActions = 0,
    this.uniqueSharers = 0,
    this.totalWatchSessions = 0,
    this.completedWatchSessions = 0,
    this.averageCompletionRate = 0,
    this.performanceScore = 0,
  });

  factory CreatorStudioTopPost.fromJson(Map<String, dynamic> json) {
    return CreatorStudioTopPost(
      post: Post.fromJson(
        (json['post'] as Map<String, dynamic>? ?? const <String, dynamic>{}),
      ),
      totalViews: _readInt(json['totalViews']),
      totalShareActions: _readInt(json['totalShareActions']),
      uniqueSharers: _readInt(json['uniqueSharers']),
      totalWatchSessions: _readInt(json['totalWatchSessions']),
      completedWatchSessions: _readInt(json['completedWatchSessions']),
      averageCompletionRate: _readDouble(json['averageCompletionRate']),
      performanceScore: _readDouble(json['performanceScore']),
    );
  }
}

int _readInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

double _readDouble(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

DateTime? _readDateTime(dynamic value) {
  final normalized = value?.toString().trim();
  if (normalized == null || normalized.isEmpty) return null;
  return DateTime.tryParse(normalized);
}
