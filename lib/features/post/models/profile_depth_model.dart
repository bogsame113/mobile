import 'post_model.dart';

class ProfileDepthSummary {
  final String userId;
  final int totalPosts;
  final int pinnedPostsCount;
  final int mediaPostsCount;
  final int likedPostsCount;
  final int repostedPostsCount;
  final int totalViews;
  final int totalShares;
  final int totalReactions;
  final int totalComments;
  final List<Post> pinnedPosts;
  final List<ProfileBadge> badges;

  const ProfileDepthSummary({
    required this.userId,
    required this.totalPosts,
    required this.pinnedPostsCount,
    required this.mediaPostsCount,
    required this.likedPostsCount,
    required this.repostedPostsCount,
    required this.totalViews,
    required this.totalShares,
    required this.totalReactions,
    required this.totalComments,
    this.pinnedPosts = const [],
    this.badges = const [],
  });

  factory ProfileDepthSummary.fromJson(Map<String, dynamic> json) {
    return ProfileDepthSummary(
      userId: (json['userId'] ?? json['user_id'] ?? '').toString(),
      totalPosts: _readInt(json['totalPosts']),
      pinnedPostsCount: _readInt(json['pinnedPostsCount']),
      mediaPostsCount: _readInt(json['mediaPostsCount']),
      likedPostsCount: _readInt(json['likedPostsCount']),
      repostedPostsCount: _readInt(json['repostedPostsCount']),
      totalViews: _readInt(json['totalViews']),
      totalShares: _readInt(json['totalShares']),
      totalReactions: _readInt(json['totalReactions']),
      totalComments: _readInt(json['totalComments']),
      pinnedPosts:
          (json['pinnedPosts'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(Post.fromJson)
              .toList(),
      badges:
          (json['badges'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(ProfileBadge.fromJson)
              .toList(),
    );
  }
}

class ProfileBadge {
  final String key;
  final String label;
  final String description;
  final String tone;
  final String iconKey;

  const ProfileBadge({
    required this.key,
    required this.label,
    required this.description,
    required this.tone,
    required this.iconKey,
  });

  factory ProfileBadge.fromJson(Map<String, dynamic> json) {
    return ProfileBadge(
      key: (json['key'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      tone: (json['tone'] ?? 'neutral').toString(),
      iconKey: (json['iconKey'] ?? json['icon_key'] ?? 'award').toString(),
    );
  }
}

int _readInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
