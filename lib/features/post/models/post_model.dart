import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:veryfyd/features/group/models/community_access_type.dart';

import 'post_privacy.dart';

/// Custom exceptions for Post model parsing
class PostParsingException extends FormatException {
  final String field;
  final dynamic value;
  final String context;

  const PostParsingException(
    this.field,
    this.value,
    this.context, [
    String? message,
  ]) : super(message ?? 'Failed to parse $field');

  @override
  String toString() =>
      'PostParsingException: Failed to parse $field in $context. '
      'Value: $value (${value.runtimeType})';
}

class DateTimeParsingException extends PostParsingException {
  const DateTimeParsingException(String field, dynamic value, String context)
    : super(field, value, context, 'Invalid date format');
}

/// Utility class for safe data parsing with comprehensive error handling
class SafeParsingUtils {
  /// Safely parse DateTime with fallback and validation
  static DateTime parseDateTimeSafe(
    dynamic value,
    String fieldName,
    String context, {
    DateTime? fallback,
  }) {
    // Use provided fallback or default epoch date
    final defaultFallback = fallback ?? DateTime.fromMillisecondsSinceEpoch(0);

    if (value == null) {
      return defaultFallback;
    }

    try {
      if (value is String) {
        if (value.isEmpty) {
          return defaultFallback;
        }
        return DateTime.parse(value);
      } else if (value is int) {
        // Handle Unix timestamp (both seconds and milliseconds)
        if (value > 1000000000000) {
          // Milliseconds
          return DateTime.fromMillisecondsSinceEpoch(value);
        } else {
          // Seconds
          return DateTime.fromMillisecondsSinceEpoch(value * 1000);
        }
      } else {
        throw DateTimeParsingException(fieldName, value, context);
      }
    } on FormatException {
      return defaultFallback;
    } catch (e) {
      return defaultFallback;
    }
  }

  /// Generic safe list parsing with type safety
  static List<T> parseListSafe<T>(
    dynamic value,
    T Function(Map<String, dynamic>) fromJsonFactory,
    String fieldName,
    String context,
  ) {
    if (value == null) return <T>[];

    try {
      if (value is List) {
        return value
            .whereType<Map<String, dynamic>>()
            .map((e) {
              try {
                return fromJsonFactory(e);
              } catch (error) {
                return null;
              }
            })
            .whereType<T>() // Type-safe filtering
            .toList();
      } else if (value is Map<String, dynamic>) {
        if (value.isNotEmpty) {
          try {
            return [fromJsonFactory(value)];
          } catch (error) {
            return <T>[];
          }
        } else {
          return <T>[];
        }
      } else {
        return <T>[];
      }
    } catch (e) {
      return <T>[];
    }
  }

  /// Safe string parsing with null handling
  static String parseStringSafe(dynamic value, [String defaultValue = '']) {
    if (value == null) return defaultValue;
    if (value is String) return value;
    return value.toString();
  }

  /// Safe integer parsing with null handling
  static int parseIntSafe(dynamic value, [int defaultValue = 0]) {
    if (value == null) return defaultValue;
    if (value is int) return value;
    if (value is String) {
      return int.tryParse(value) ?? defaultValue;
    }
    if (value is double) return value.toInt();
    return defaultValue;
  }

  /// Safe boolean parsing with null handling
  static bool parseBoolSafe(dynamic value, [bool defaultValue = false]) {
    if (value == null) return defaultValue;
    if (value is bool) return value;
    if (value is String) {
      return value.toLowerCase() == 'true' || value == '1';
    }
    if (value is int) return value != 0;
    return defaultValue;
  }

  /// Safe string list parsing
  static List<String> parseStringListSafe(dynamic value) {
    if (value == null) return <String>[];
    if (value is List) {
      return value
          .map((e) {
            if (e == null) return '';
            if (e is String) return e;
            if (e is Map || e is List) {
              try {
                return jsonEncode(e);
              } catch (_) {
                return e.toString();
              }
            }
            return e.toString();
          })
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty && s.toLowerCase() != 'null')
          .toList();
    }
    return <String>[];
  }

  /// Safe double parsing with null handling
  static double parseDoubleSafe(dynamic value, [double defaultValue = 0.0]) {
    if (value == null) return defaultValue;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) {
      return double.tryParse(value) ?? defaultValue;
    }
    return defaultValue;
  }
}

class Post extends Equatable {
  final String id;
  final String? groupId;
  final PostGroupSummary? group;
  final String title;
  final String content;
  final DateTime publishedAt;
  final int totalPostReactions;
  final int like;
  final int love;
  final int funny;
  final int sad;
  final int commentsCount;
  final List<String> tags;
  final List<String> images;
  final PostPrivacy privacy;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final Author author;

  // New fields from backend
  final List<PostReactionSummary> reactions;
  final UserReaction? currentUserReaction;
  final int shareCount;
  final SharedPost? sharedPost;
  final List<MentionedUser> mentionedUsers;
  final int reactionCount;
  final DateTime? lastEngagementAt;
  final double popularityScore;
  final int viewCount;
  final bool isSaved;
  final bool isPinned;
  final DateTime? pinnedAt;
  final bool commentsEnabled;
  final bool isLocked;
  final bool isReported;
  final String? authorCommunityRole;
  final String approvalStatus;

  bool get isPendingApproval => approvalStatus == 'pending';
  bool get isHiddenInCommunity =>
      approvalStatus == 'rejected' || approvalStatus == 'hidden';

  const Post({
    required this.id,
    this.groupId,
    this.group,
    required this.title,
    required this.content,
    required this.publishedAt,
    required this.totalPostReactions,
    required this.like,
    required this.love,
    required this.funny,
    required this.sad,
    required this.commentsCount,
    required this.tags,
    required this.images,
    required this.privacy,
    required this.createdAt,
    this.updatedAt,
    required this.author,
    this.reactions = const [],
    this.currentUserReaction,
    this.shareCount = 0,
    this.sharedPost,
    this.mentionedUsers = const [],
    this.reactionCount = 0,
    this.lastEngagementAt,
    this.popularityScore = 0.0,
    this.viewCount = 0,
    this.isSaved = false,
    this.isPinned = false,
    this.pinnedAt,
    this.commentsEnabled = true,
    this.isLocked = false,
    this.isReported = false,
    this.authorCommunityRole,
    this.approvalStatus = 'approved',
  });

  Post copyWith({
    String? id,
    String? groupId,
    PostGroupSummary? group,
    String? title,
    String? content,
    DateTime? publishedAt,
    int? totalPostReactions,
    int? like,
    int? love,
    int? funny,
    int? sad,
    int? commentsCount,
    List<String>? tags,
    List<String>? images,
    PostPrivacy? privacy,
    DateTime? createdAt,
    DateTime? updatedAt,
    Author? author,
    List<PostReactionSummary>? reactions,
    UserReaction? currentUserReaction,
    int? shareCount,
    SharedPost? sharedPost,
    List<MentionedUser>? mentionedUsers,
    int? reactionCount,
    DateTime? lastEngagementAt,
    double? popularityScore,
    int? viewCount,
    bool? isSaved,
    bool? isPinned,
    DateTime? pinnedAt,
    bool? commentsEnabled,
    bool? isLocked,
    bool? isReported,
    String? authorCommunityRole,
    String? approvalStatus,
  }) {
    return Post(
      id: id ?? this.id,
      groupId: groupId ?? this.groupId,
      group: group ?? this.group,
      title: title ?? this.title,
      content: content ?? this.content,
      publishedAt: publishedAt ?? this.publishedAt,
      totalPostReactions: totalPostReactions ?? this.totalPostReactions,
      like: like ?? this.like,
      love: love ?? this.love,
      funny: funny ?? this.funny,
      sad: sad ?? this.sad,
      commentsCount: commentsCount ?? this.commentsCount,
      tags: tags ?? this.tags,
      images: images ?? this.images,
      privacy: privacy ?? this.privacy,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      author: author ?? this.author,
      reactions: reactions ?? this.reactions,
      currentUserReaction: currentUserReaction ?? this.currentUserReaction,
      shareCount: shareCount ?? this.shareCount,
      sharedPost: sharedPost ?? this.sharedPost,
      mentionedUsers: mentionedUsers ?? this.mentionedUsers,
      reactionCount: reactionCount ?? this.reactionCount,
      lastEngagementAt: lastEngagementAt ?? this.lastEngagementAt,
      popularityScore: popularityScore ?? this.popularityScore,
      viewCount: viewCount ?? this.viewCount,
      isSaved: isSaved ?? this.isSaved,
      isPinned: isPinned ?? this.isPinned,
      pinnedAt: pinnedAt ?? this.pinnedAt,
      commentsEnabled: commentsEnabled ?? this.commentsEnabled,
      isLocked: isLocked ?? this.isLocked,
      isReported: isReported ?? this.isReported,
      authorCommunityRole: authorCommunityRole ?? this.authorCommunityRole,
      approvalStatus: approvalStatus ?? this.approvalStatus,
    );
  }

  factory Post.fromJson(Map<String, dynamic> json) {
    final metricSources = <Map<String, dynamic>>[
      json,
      _readMetricMap(json['analytics']),
      _readMetricMap(json['engagement']),
      _readMetricMap(json['engagementSummary']),
      _readMetricMap(json['stats']),
    ];

    return Post(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      groupId: (json['groupId'] ?? json['group_id'])?.toString(),
      group: _parseGroupSummary(json['group']),
      title: SafeParsingUtils.parseStringSafe(json['title']),
      content: SafeParsingUtils.parseStringSafe(json['content']),
      publishedAt: SafeParsingUtils.parseDateTimeSafe(
        json['publishedAt'] ?? json['published_at'],
        'publishedAt',
        'Post',
        fallback: DateTime.now(),
      ),
      totalPostReactions: _readMaxIntMetric(metricSources, const [
        'totalPostReactions',
        'total_post_reactions',
        'totalReactions',
        'total_reactions',
        'totalReactionCount',
        'reactionCount',
        'reaction_count',
      ]),
      like: SafeParsingUtils.parseIntSafe(json['like']),
      love: SafeParsingUtils.parseIntSafe(json['love']),
      funny: SafeParsingUtils.parseIntSafe(json['funny']),
      sad: SafeParsingUtils.parseIntSafe(json['sad']),
      commentsCount: _readMaxIntMetric(metricSources, const [
        'commentsCount',
        'comments_count',
        'commentCount',
        'comment_count',
        'totalComments',
        'total_comments',
      ]),
      tags: SafeParsingUtils.parseStringListSafe(json['tags']),
      images: SafeParsingUtils.parseStringListSafe(json['images']),
      privacy: PostPrivacy.fromString(json['privacy'] as String?),
      createdAt: SafeParsingUtils.parseDateTimeSafe(
        json['createdAt'] ?? json['created_at'],
        'createdAt',
        'Post',
        fallback: DateTime.now(),
      ),
      updatedAt:
          (json['updatedAt'] ?? json['updated_at']) != null
              ? SafeParsingUtils.parseDateTimeSafe(
                json['updatedAt'] ?? json['updated_at'],
                'updatedAt',
                'Post',
              )
              : null,
      author: Author.fromJson(json['author'] ?? {}),
      reactions: SafeParsingUtils.parseListSafe(
        json['reactions'],
        PostReactionSummary.fromJson,
        'reactions',
        'Post',
      ),
      currentUserReaction:
          (json['currentUserReaction'] ?? json['current_user_reaction']) != null
              ? UserReaction.fromJson(
                (json['currentUserReaction'] ?? json['current_user_reaction'])
                    as Map<String, dynamic>,
              )
              : null,
      shareCount: _readMaxIntMetric(metricSources, const [
        'shareCount',
        'share_count',
        'sharesCount',
        'shares_count',
        'totalShares',
        'total_shares',
      ]),
      sharedPost:
          json['sharedPost'] != null
              ? SharedPost.fromJson(json['sharedPost'])
              : null,
      mentionedUsers: SafeParsingUtils.parseListSafe(
        json['mentionedUsers'],
        MentionedUser.fromJson,
        'mentionedUsers',
        'Post',
      ),
      reactionCount: _readMaxIntMetric(metricSources, const [
        'reactionCount',
        'reaction_count',
        'totalReactions',
        'total_reactions',
        'totalReactionCount',
        'totalPostReactions',
        'total_post_reactions',
      ]),
      lastEngagementAt:
          _readFirstMetricValue(metricSources, const [
                    'lastEngagementAt',
                    'last_engagement_at',
                    'lastActivityAt',
                    'last_activity_at',
                  ]) !=
                  null
              ? SafeParsingUtils.parseDateTimeSafe(
                _readFirstMetricValue(metricSources, const [
                  'lastEngagementAt',
                  'last_engagement_at',
                  'lastActivityAt',
                  'last_activity_at',
                ]),
                'lastEngagementAt',
                'Post',
              )
              : null,
      popularityScore: _readMaxDoubleMetric(metricSources, const [
        'popularityScore',
        'popularity_score',
      ]),
      viewCount: _readMaxIntMetric(metricSources, const [
        'viewCount',
        'view_count',
        'totalViews',
        'total_views',
      ]),
      isSaved: SafeParsingUtils.parseBoolSafe(
        json['isSaved'] ?? json['is_saved'],
      ),
      isPinned: SafeParsingUtils.parseBoolSafe(
        json['isPinned'] ?? json['is_pinned'],
      ),
      commentsEnabled: SafeParsingUtils.parseBoolSafe(
        json['commentsEnabled'] ?? json['comments_enabled'],
        true,
      ),
      isLocked: SafeParsingUtils.parseBoolSafe(
        json['isLocked'] ?? json['is_locked'],
      ),
      isReported: SafeParsingUtils.parseBoolSafe(
        json['reported'] ??
            json['Reported'] ??
            json['isReported'] ??
            json['IsReported'] ??
            json['is_reported'],
      ),
      authorCommunityRole:
          json['authorCommunityRole'] as String? ??
          json['author_community_role'] as String?,
      approvalStatus:
          (json['approvalStatus'] ?? json['approval_status'] ?? 'approved')
              .toString(),
      pinnedAt:
          (json['pinnedAt'] ?? json['pinned_at']) != null
              ? SafeParsingUtils.parseDateTimeSafe(
                json['pinnedAt'] ?? json['pinned_at'],
                'pinnedAt',
                'Post',
              )
              : null,
    );
  }

  static Map<String, dynamic> _readMetricMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return value.map(
        (key, metricValue) => MapEntry(key.toString(), metricValue),
      );
    }
    return const <String, dynamic>{};
  }

  static dynamic _readFirstMetricValue(
    List<Map<String, dynamic>> sources,
    List<String> keys,
  ) {
    for (final source in sources) {
      for (final key in keys) {
        if (!source.containsKey(key)) {
          continue;
        }
        final value = source[key];
        if (value != null) {
          return value;
        }
      }
    }
    return null;
  }

  static int _readMaxIntMetric(
    List<Map<String, dynamic>> sources,
    List<String> keys,
  ) {
    var maxValue = 0;
    for (final source in sources) {
      for (final key in keys) {
        final value = SafeParsingUtils.parseIntSafe(source[key]);
        if (value > maxValue) {
          maxValue = value;
        }
      }
    }
    return maxValue;
  }

  static double _readMaxDoubleMetric(
    List<Map<String, dynamic>> sources,
    List<String> keys,
  ) {
    var maxValue = 0.0;
    for (final source in sources) {
      for (final key in keys) {
        final value = SafeParsingUtils.parseDoubleSafe(source[key]);
        if (value > maxValue) {
          maxValue = value;
        }
      }
    }
    return maxValue;
  }

  static PostGroupSummary? _parseGroupSummary(dynamic rawGroup) {
    if (rawGroup is Map<String, dynamic>) {
      return PostGroupSummary.fromJson(rawGroup);
    }
    if (rawGroup is Map) {
      return PostGroupSummary.fromJson(
        rawGroup.map((key, value) => MapEntry(key.toString(), value)),
      );
    }
    return null;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'groupId': groupId,
      'group': group?.toJson(),
      'title': title,
      'content': content,
      'publishedAt': publishedAt.toIso8601String(),
      'totalPostReactions': totalPostReactions,
      'like': like,
      'love': love,
      'funny': funny,
      'sad': sad,
      'commentsCount': commentsCount,
      'tags': tags,
      'images': images,
      'privacy': privacy.value,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
      'author': author.toJson(),
      'reactions': reactions.map((r) => r.toJson()).toList(),
      'currentUserReaction': currentUserReaction?.toJson(),
      'shareCount': shareCount,
      'sharedPost': sharedPost?.toJson(),
      'mentionedUsers': mentionedUsers.map((m) => m.toJson()).toList(),
      'reactionCount': reactionCount,
      'lastEngagementAt': lastEngagementAt?.toIso8601String(),
      'popularityScore': popularityScore,
      'viewCount': viewCount,
      'isSaved': isSaved,
      'isPinned': isPinned,
      'commentsEnabled': commentsEnabled,
      'isLocked': isLocked,
      'reported': isReported,
      'pinnedAt': pinnedAt?.toIso8601String(),
      'authorCommunityRole': authorCommunityRole,
      'approvalStatus': approvalStatus,
    };
  }

  @override
  List<Object?> get props => [
    id,
    groupId,
    group,
    title,
    content,
    publishedAt,
    totalPostReactions,
    like,
    love,
    funny,
    sad,
    commentsCount,
    tags,
    images,
    privacy,
    createdAt,
    updatedAt,
    author,
    reactions,
    currentUserReaction,
    shareCount,
    sharedPost,
    mentionedUsers,
    reactionCount,
    lastEngagementAt,
    popularityScore,
    viewCount,
    isSaved,
    isPinned,
    commentsEnabled,
    isLocked,
    isReported,
    pinnedAt,
    authorCommunityRole,
    approvalStatus,
  ];
}

/// Reaction summary from backend
class PostReactionSummary extends Equatable {
  final String reactionId;
  final String reactionName;
  final int count;
  final String emoji;

  const PostReactionSummary({
    required this.reactionId,
    required this.reactionName,
    required this.count,
    required this.emoji,
  });

  factory PostReactionSummary.fromJson(Map<String, dynamic> json) {
    return PostReactionSummary(
      reactionId: SafeParsingUtils.parseStringSafe(
        json['reactionId'] ?? json['reaction_id'],
      ),
      reactionName: SafeParsingUtils.parseStringSafe(
        json['reactionName'] ?? json['reaction_name'],
      ),
      count: SafeParsingUtils.parseIntSafe(json['count']),
      emoji: SafeParsingUtils.parseStringSafe(json['emoji']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'reactionId': reactionId,
      'reactionName': reactionName,
      'count': count,
      'emoji': emoji,
    };
  }

  @override
  List<Object?> get props => [reactionId, reactionName, count, emoji];
}

/// Current user's reaction on a post
class UserReaction extends Equatable {
  final String id;
  final String userId;
  final String contentType;
  final String contentId;
  final String reactionId;
  final String reactionName;
  final String emoji;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const UserReaction({
    required this.id,
    required this.userId,
    required this.contentType,
    required this.contentId,
    required this.reactionId,
    required this.reactionName,
    required this.emoji,
    required this.createdAt,
    this.updatedAt,
  });

  factory UserReaction.fromJson(Map<String, dynamic> json) {
    return UserReaction(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      userId: SafeParsingUtils.parseStringSafe(
        json['userId'] ?? json['user_id'],
      ),
      contentType: SafeParsingUtils.parseStringSafe(
        json['contentType'] ?? json['content_type'],
      ),
      contentId: SafeParsingUtils.parseStringSafe(
        json['contentId'] ?? json['content_id'],
      ),
      reactionId: SafeParsingUtils.parseStringSafe(
        json['reactionId'] ?? json['reaction_id'],
      ),
      reactionName: SafeParsingUtils.parseStringSafe(
        json['reactionName'] ?? json['reaction_name'],
      ),
      emoji: SafeParsingUtils.parseStringSafe(json['emoji']),
      createdAt: SafeParsingUtils.parseDateTimeSafe(
        json['createdAt'] ?? json['created_at'],
        'createdAt',
        'UserReaction',
        fallback: DateTime.now(),
      ),
      updatedAt:
          (json['updatedAt'] ?? json['updated_at']) != null
              ? SafeParsingUtils.parseDateTimeSafe(
                json['updatedAt'] ?? json['updated_at'],
                'updatedAt',
                'UserReaction',
              )
              : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'userId': userId,
      'contentType': contentType,
      'contentId': contentId,
      'reactionId': reactionId,
      'reactionName': reactionName,
      'emoji': emoji,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
    };
  }

  @override
  List<Object?> get props => [
    id,
    userId,
    contentType,
    contentId,
    reactionId,
    reactionName,
    emoji,
    createdAt,
    updatedAt,
  ];
}

/// Mentioned user in a post (@tagging)
class MentionedUser extends Equatable {
  final String id;
  final String firstName;
  final String lastName;
  final String? profilePictureUrl;

  const MentionedUser({
    required this.id,
    required this.firstName,
    required this.lastName,
    this.profilePictureUrl,
  });

  String get fullName => '$firstName $lastName';

  factory MentionedUser.fromJson(Map<String, dynamic> json) {
    return MentionedUser(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      firstName: SafeParsingUtils.parseStringSafe(json['firstName']),
      lastName: SafeParsingUtils.parseStringSafe(json['lastName']),
      profilePictureUrl: json['profilePictureUrl'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'firstName': firstName,
      'lastName': lastName,
      'profilePictureUrl': profilePictureUrl,
    };
  }

  @override
  List<Object?> get props => [id, firstName, lastName, profilePictureUrl];
}

/// Shared post data
class SharedPost extends Equatable {
  final String id;
  final String title;
  final String content;
  final DateTime publishedAt;
  final int totalPostReactions;
  final int like;
  final int love;
  final int funny;
  final int sad;
  final int commentsCount;
  final int shareCount;
  final List<String> tags;
  final List<String> images;
  final PostPrivacy privacy;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final Author author;

  const SharedPost({
    required this.id,
    required this.title,
    required this.content,
    required this.publishedAt,
    required this.totalPostReactions,
    required this.like,
    required this.love,
    required this.funny,
    required this.sad,
    required this.commentsCount,
    this.shareCount = 0,
    required this.tags,
    required this.images,
    required this.privacy,
    required this.createdAt,
    this.updatedAt,
    required this.author,
  });

  factory SharedPost.fromJson(Map<String, dynamic> json) {
    return SharedPost(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      title: SafeParsingUtils.parseStringSafe(json['title']),
      content: SafeParsingUtils.parseStringSafe(json['content']),
      publishedAt: SafeParsingUtils.parseDateTimeSafe(
        json['publishedAt'],
        'publishedAt',
        'SharedPost',
        fallback: DateTime.now(),
      ),
      totalPostReactions: SafeParsingUtils.parseIntSafe(
        json['totalPostReactions'],
      ),
      like: SafeParsingUtils.parseIntSafe(json['like']),
      love: SafeParsingUtils.parseIntSafe(json['love']),
      funny: SafeParsingUtils.parseIntSafe(json['funny']),
      sad: SafeParsingUtils.parseIntSafe(json['sad']),
      commentsCount: SafeParsingUtils.parseIntSafe(json['commentsCount']),
      shareCount: SafeParsingUtils.parseIntSafe(
        json['shareCount'] ?? json['share_count'],
      ),
      tags: SafeParsingUtils.parseStringListSafe(json['tags']),
      images: SafeParsingUtils.parseStringListSafe(json['images']),
      privacy: PostPrivacy.fromString(json['privacy'] as String?),
      createdAt: SafeParsingUtils.parseDateTimeSafe(
        json['createdAt'],
        'createdAt',
        'SharedPost',
        fallback: DateTime.now(),
      ),
      updatedAt:
          json['updatedAt'] != null
              ? SafeParsingUtils.parseDateTimeSafe(
                json['updatedAt'],
                'updatedAt',
                'SharedPost',
              )
              : null,
      author: Author.fromJson(json['author'] ?? {}),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'content': content,
      'publishedAt': publishedAt.toIso8601String(),
      'totalPostReactions': totalPostReactions,
      'like': like,
      'love': love,
      'funny': funny,
      'sad': sad,
      'commentsCount': commentsCount,
      'shareCount': shareCount,
      'tags': tags,
      'images': images,
      'privacy': privacy.value,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
      'author': author.toJson(),
    };
  }

  @override
  List<Object?> get props => [
    id,
    title,
    content,
    publishedAt,
    totalPostReactions,
    like,
    love,
    funny,
    sad,
    commentsCount,
    shareCount,
    tags,
    images,
    privacy,
    createdAt,
    updatedAt,
    author,
  ];
}

class Author extends Equatable {
  final String id;
  final String firstName;
  final String lastName;
  final String email;
  final int? userLevel;
  final Profile profile;
  final List<EducationalBackground> educationalBackground;
  final List<ContactInformation> contactInformation;
  final List<Workplace> workplace;

  const Author({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.email,
    this.userLevel,
    required this.profile,
    required this.educationalBackground,
    required this.contactInformation,
    required this.workplace,
  });

  factory Author.fromJson(Map<String, dynamic> json) {
    return Author(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      firstName: SafeParsingUtils.parseStringSafe(json['firstName']),
      lastName: SafeParsingUtils.parseStringSafe(json['lastName']),
      email: SafeParsingUtils.parseStringSafe(json['email']),
      userLevel: _parseUserLevel(
        json['userLevel'] ?? json['user_level'] ?? json['level'],
      ),
      profile: Profile.fromJson(json['profile'] ?? {}),
      educationalBackground: SafeParsingUtils.parseListSafe(
        json['educationalBackground'],
        EducationalBackground.fromJson,
        'educationalBackground',
        'Author',
      ),
      contactInformation: SafeParsingUtils.parseListSafe(
        json['contactInformation'],
        ContactInformation.fromJson,
        'contactInformation',
        'Author',
      ),
      workplace: SafeParsingUtils.parseListSafe(
        json['workplace'],
        Workplace.fromJson,
        'workplace',
        'Author',
      ),
    );
  }

  String get fullName => '$firstName $lastName';

  /// Same author with [level] as the user level. Level 0 (minor) has no
  /// border, like [Author.fromJson] treats it.
  Author withUserLevel(int level) {
    return Author(
      id: id,
      firstName: firstName,
      lastName: lastName,
      email: email,
      userLevel: level < 1 ? null : level,
      profile: profile,
      educationalBackground: educationalBackground,
      contactInformation: contactInformation,
      workplace: workplace,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'firstName': firstName,
      'lastName': lastName,
      'email': email,
      'userLevel': userLevel,
      'profile': profile.toJson(),
      'educationalBackground':
          educationalBackground.map((e) => e.toJson()).toList(),
      'contactInformation': contactInformation.map((e) => e.toJson()).toList(),
      'workplace': workplace.map((e) => e.toJson()).toList(),
    };
  }

  @override
  List<Object?> get props => [
    id,
    firstName,
    lastName,
    email,
    userLevel,
    profile,
    educationalBackground,
    contactInformation,
    workplace,
  ];
}

/// A missing level means the backend did not return one (it only returns
/// levels 0-5), so it is treated as the top level and shows the level 6
/// border. Level 0 (minor) still gets no border.
const int _missingUserLevelFallback = 6;

int? _parseUserLevel(dynamic value) {
  final parsed = int.tryParse(value?.toString() ?? '');
  if (parsed == null) return _missingUserLevelFallback;
  if (parsed < 1) return null;
  return parsed;
}

class Profile extends Equatable {
  final bool useNickname;
  final String id;
  final String userName;
  final String profilePic;
  final String aboutMe;
  final String gender;
  final DateTime birthdate;
  final bool hasBadge;
  final bool hasBadgeInfo;

  const Profile({
    this.useNickname = false,
    required this.id,
    required this.userName,
    required this.profilePic,
    required this.aboutMe,
    required this.gender,
    required this.birthdate,
    this.hasBadge = false,
    this.hasBadgeInfo = true,
  });

  factory Profile.fromJson(Map<String, dynamic> json) {
    return Profile(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      userName: SafeParsingUtils.parseStringSafe(json['userName']),
      useNickname: json['useNickname'] == true,
      profilePic: SafeParsingUtils.parseStringSafe(json['profilePic']),
      hasBadge: json['hasBadge'] == true,
      hasBadgeInfo: json['hasBadge'] is bool,
      aboutMe: SafeParsingUtils.parseStringSafe(json['aboutMe']),
      gender: SafeParsingUtils.parseStringSafe(json['gender']),
      birthdate: SafeParsingUtils.parseDateTimeSafe(
        json['birthdate'],
        'birthdate',
        'Profile',
        fallback: DateTime.fromMillisecondsSinceEpoch(0),
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'userName': userName,
      'useNickname': useNickname,
      'profilePic': profilePic,
      if (hasBadgeInfo) 'hasBadge': hasBadge,
      'aboutMe': aboutMe,
      'gender': gender,
      'birthdate': birthdate.toIso8601String(),
    };
  }

  @override
  List<Object?> get props => [
    id,
    userName,
    useNickname,
    profilePic,
    aboutMe,
    gender,
    birthdate,
    hasBadge,
    hasBadgeInfo,
  ];
}

class EducationalBackground extends Equatable {
  final String degree;
  final String schoolName;
  final String schoolLogo;
  final String location;
  final String description;
  final DateTime timeFrom;
  final DateTime timeTo;
  final bool isGraduated;

  const EducationalBackground({
    required this.degree,
    required this.schoolName,
    required this.schoolLogo,
    required this.location,
    required this.description,
    required this.timeFrom,
    required this.timeTo,
    required this.isGraduated,
  });

  factory EducationalBackground.fromJson(Map<String, dynamic> json) {
    return EducationalBackground(
      degree: SafeParsingUtils.parseStringSafe(json['degree']),
      schoolName: SafeParsingUtils.parseStringSafe(json['schoolName']),
      schoolLogo: SafeParsingUtils.parseStringSafe(json['schoolLogo']),
      location: SafeParsingUtils.parseStringSafe(json['location']),
      description: SafeParsingUtils.parseStringSafe(json['description']),
      timeFrom: SafeParsingUtils.parseDateTimeSafe(
        json['timeFrom'],
        'timeFrom',
        'EducationalBackground',
        fallback: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      timeTo: SafeParsingUtils.parseDateTimeSafe(
        json['timeTo'],
        'timeTo',
        'EducationalBackground',
        fallback: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      isGraduated: SafeParsingUtils.parseBoolSafe(json['isGraduated']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'degree': degree,
      'schoolName': schoolName,
      'schoolLogo': schoolLogo,
      'location': location,
      'description': description,
      'timeFrom': timeFrom.toIso8601String(),
      'timeTo': timeTo.toIso8601String(),
      'isGraduated': isGraduated,
    };
  }

  @override
  List<Object?> get props => [
    degree,
    schoolName,
    schoolLogo,
    location,
    description,
    timeFrom,
    timeTo,
    isGraduated,
  ];
}

class ContactInformation extends Equatable {
  final String location;
  final String cityState;
  final String country;
  final String contactNumber;
  final String website;

  const ContactInformation({
    required this.location,
    required this.cityState,
    required this.country,
    required this.contactNumber,
    required this.website,
  });

  factory ContactInformation.fromJson(Map<String, dynamic> json) {
    return ContactInformation(
      location: SafeParsingUtils.parseStringSafe(json['location']),
      cityState: SafeParsingUtils.parseStringSafe(json['cityState']),
      country: SafeParsingUtils.parseStringSafe(json['country']),
      contactNumber: SafeParsingUtils.parseStringSafe(json['contactNumber']),
      website: SafeParsingUtils.parseStringSafe(json['website']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'location': location,
      'cityState': cityState,
      'country': country,
      'contactNumber': contactNumber,
      'website': website,
    };
  }

  @override
  List<Object?> get props => [
    location,
    cityState,
    country,
    contactNumber,
    website,
  ];
}

class Workplace extends Equatable {
  final String id;
  final String position;
  final String companyName;
  final String companyLogo;
  final String location;
  final String description;
  final DateTime timeFrom;
  final DateTime timeTo;
  final bool isEnded;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const Workplace({
    required this.id,
    required this.position,
    required this.companyName,
    required this.companyLogo,
    required this.location,
    required this.description,
    required this.timeFrom,
    required this.timeTo,
    required this.isEnded,
    required this.createdAt,
    this.updatedAt,
  });

  factory Workplace.fromJson(Map<String, dynamic> json) {
    return Workplace(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      position: SafeParsingUtils.parseStringSafe(json['position']),
      companyName: SafeParsingUtils.parseStringSafe(json['companyName']),
      companyLogo: SafeParsingUtils.parseStringSafe(json['companyLogo']),
      location: SafeParsingUtils.parseStringSafe(json['location']),
      description: SafeParsingUtils.parseStringSafe(json['description']),
      timeFrom: SafeParsingUtils.parseDateTimeSafe(
        json['timeFrom'],
        'timeFrom',
        'Workplace',
        fallback: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      timeTo: SafeParsingUtils.parseDateTimeSafe(
        json['timeTo'],
        'timeTo',
        'Workplace',
        fallback: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      isEnded: SafeParsingUtils.parseBoolSafe(json['isEnded']),
      createdAt: SafeParsingUtils.parseDateTimeSafe(
        json['createdAt'],
        'createdAt',
        'Workplace',
        fallback: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      updatedAt:
          json['updatedAt'] != null
              ? SafeParsingUtils.parseDateTimeSafe(
                json['updatedAt'],
                'updatedAt',
                'Workplace',
              )
              : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'position': position,
      'companyName': companyName,
      'companyLogo': companyLogo,
      'location': location,
      'description': description,
      'timeFrom': timeFrom.toIso8601String(),
      'timeTo': timeTo.toIso8601String(),
      'isEnded': isEnded,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
    };
  }

  @override
  List<Object?> get props => [
    id,
    position,
    companyName,
    companyLogo,
    location,
    description,
    timeFrom,
    timeTo,
    isEnded,
    createdAt,
    updatedAt,
  ];
}

class PostGroupSummary extends Equatable {
  final String id;
  final String name;
  final bool isPublic;
  final CommunityAccessType accessType;
  final String? coverPhotoUrl;

  const PostGroupSummary({
    required this.id,
    required this.name,
    required this.isPublic,
    this.accessType = CommunityAccessType.public,
    this.coverPhotoUrl,
  });

  factory PostGroupSummary.fromJson(Map<String, dynamic> json) {
    final rawCover =
        json['coverPhotoUrl'] ?? json['cover_photo_url'] ?? json['coverPhoto'];
    final accessType = CommunityAccessType.fromString(
      json['accessType'] ?? json['access_type'],
    );
    return PostGroupSummary(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      name: SafeParsingUtils.parseStringSafe(json['name']),
      isPublic: accessType.isPublic,
      accessType: accessType,
      coverPhotoUrl:
          rawCover is String && rawCover.trim().isNotEmpty ? rawCover : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'isPublic': isPublic,
      'accessType': accessType.toApiString(),
      if (coverPhotoUrl != null) 'coverPhotoUrl': coverPhotoUrl,
    };
  }

  @override
  List<Object?> get props => [id, name, isPublic, accessType, coverPhotoUrl];
}

extension PostAuthorUserLevel on Post {
  /// A post the current user just created or shared is returned without the
  /// author's level, which the app would show as the top (level 6) border.
  /// The signed-in user's own level is known, so it is applied here. Null
  /// leaves the post as it came.
  Post withAuthorUserLevel(int? level) {
    if (level == null) return this;
    return copyWith(author: author.withUserLevel(level));
  }
}
