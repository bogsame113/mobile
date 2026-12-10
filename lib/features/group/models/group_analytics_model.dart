import 'package:equatable/equatable.dart';
import 'package:veryfyd/features/post/models/post_model.dart';

/// The series/trend buckets in the analytics contract use date-only strings
/// (e.g. "2026-03-01"). `DateTime.parse` treats those as *local* time, which
/// would drift by the device's UTC offset. Normalize a bare `YYYY-MM-DD` value
/// to an explicit UTC midnight so buckets are timezone-stable.
dynamic _normalizeDateOnly(dynamic value) {
  if (value is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    return '${value}T00:00:00Z';
  }
  return value;
}

/// One bucket in a member-growth series.
class GrowthPoint extends Equatable {
  final DateTime periodStart;
  final int newMembers;
  final int cumulativeMembers;

  const GrowthPoint({
    required this.periodStart,
    required this.newMembers,
    required this.cumulativeMembers,
  });

  factory GrowthPoint.fromJson(Map<String, dynamic> json) {
    return GrowthPoint(
      periodStart: SafeParsingUtils.parseDateTimeSafe(
        _normalizeDateOnly(json['periodStart'] ?? json['period_start']),
        'periodStart',
        'GrowthPoint',
        fallback: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      newMembers: SafeParsingUtils.parseIntSafe(json['newMembers'] ?? json['new_members']),
      cumulativeMembers: SafeParsingUtils.parseIntSafe(
        json['cumulativeMembers'] ?? json['cumulative_members'],
      ),
    );
  }

  @override
  List<Object?> get props => [periodStart, newMembers, cumulativeMembers];
}

/// Member-growth analytics for a community (connection-service organization).
class MemberGrowthAnalytics extends Equatable {
  final String organizationId;
  final DateTime generatedAt;
  final int windowDays;
  final String granularity;
  final int totalMembers;
  final int newMembersInWindow;
  final double growthRatePct;
  final List<GrowthPoint> series;

  const MemberGrowthAnalytics({
    required this.organizationId,
    required this.generatedAt,
    required this.windowDays,
    required this.granularity,
    required this.totalMembers,
    required this.newMembersInWindow,
    required this.growthRatePct,
    required this.series,
  });

  factory MemberGrowthAnalytics.fromJson(Map<String, dynamic> json) {
    return MemberGrowthAnalytics(
      organizationId: SafeParsingUtils.parseStringSafe(
        json['organizationId'] ?? json['organization_id'],
      ),
      generatedAt: SafeParsingUtils.parseDateTimeSafe(
        json['generatedAt'] ?? json['generated_at'],
        'generatedAt',
        'MemberGrowthAnalytics',
        fallback: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      windowDays: SafeParsingUtils.parseIntSafe(json['windowDays'] ?? json['window_days']),
      granularity: SafeParsingUtils.parseStringSafe(
        json['granularity'] ?? json['granularity'],
        'weekly',
      ),
      totalMembers: SafeParsingUtils.parseIntSafe(json['totalMembers'] ?? json['total_members']),
      newMembersInWindow: SafeParsingUtils.parseIntSafe(
        json['newMembersInWindow'] ?? json['new_members_in_window'],
      ),
      growthRatePct: SafeParsingUtils.parseDoubleSafe(
        json['growthRatePct'] ?? json['growth_rate_pct'],
      ),
      series: SafeParsingUtils.parseListSafe(
        json['series'],
        GrowthPoint.fromJson,
        'series',
        'MemberGrowthAnalytics',
      ),
    );
  }

  @override
  List<Object?> get props => [
    organizationId,
    generatedAt,
    windowDays,
    granularity,
    totalMembers,
    newMembersInWindow,
    growthRatePct,
    series,
  ];
}

/// One bucket in the weekly engagement trend.
class EngagementPoint extends Equatable {
  final DateTime periodStart;
  final int posts;
  final int reactions;
  final int comments;

  const EngagementPoint({
    required this.periodStart,
    required this.posts,
    required this.reactions,
    required this.comments,
  });

  factory EngagementPoint.fromJson(Map<String, dynamic> json) {
    return EngagementPoint(
      periodStart: SafeParsingUtils.parseDateTimeSafe(
        _normalizeDateOnly(json['periodStart'] ?? json['period_start']),
        'periodStart',
        'EngagementPoint',
        fallback: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      posts: SafeParsingUtils.parseIntSafe(json['posts']),
      reactions: SafeParsingUtils.parseIntSafe(json['reactions']),
      comments: SafeParsingUtils.parseIntSafe(json['comments']),
    );
  }

  @override
  List<Object?> get props => [periodStart, posts, reactions, comments];
}

/// Post-engagement analytics for a group (post-service).
class GroupEngagementAnalytics extends Equatable {
  final String groupId;
  final DateTime generatedAt;
  final int windowDays;
  final int totalPosts;
  final int totalReactions;
  final int totalComments;
  final int totalViews;
  final double avgEngagementPerPost;
  final int activeAuthors;
  final List<EngagementPoint> trend;

  const GroupEngagementAnalytics({
    required this.groupId,
    required this.generatedAt,
    required this.windowDays,
    required this.totalPosts,
    required this.totalReactions,
    required this.totalComments,
    required this.totalViews,
    required this.avgEngagementPerPost,
    required this.activeAuthors,
    required this.trend,
  });

  factory GroupEngagementAnalytics.fromJson(Map<String, dynamic> json) {
    return GroupEngagementAnalytics(
      groupId: SafeParsingUtils.parseStringSafe(json['groupId'] ?? json['group_id']),
      generatedAt: SafeParsingUtils.parseDateTimeSafe(
        json['generatedAt'] ?? json['generated_at'],
        'generatedAt',
        'GroupEngagementAnalytics',
        fallback: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      windowDays: SafeParsingUtils.parseIntSafe(json['windowDays'] ?? json['window_days']),
      totalPosts: SafeParsingUtils.parseIntSafe(json['totalPosts'] ?? json['total_posts']),
      totalReactions: SafeParsingUtils.parseIntSafe(
        json['totalReactions'] ?? json['total_reactions'],
      ),
      totalComments: SafeParsingUtils.parseIntSafe(json['totalComments'] ?? json['total_comments']),
      totalViews: SafeParsingUtils.parseIntSafe(json['totalViews'] ?? json['total_views']),
      avgEngagementPerPost: SafeParsingUtils.parseDoubleSafe(
        json['avgEngagementPerPost'] ?? json['avg_engagement_per_post'],
      ),
      activeAuthors: SafeParsingUtils.parseIntSafe(json['activeAuthors'] ?? json['active_authors']),
      trend: SafeParsingUtils.parseListSafe(
        json['trend'],
        EngagementPoint.fromJson,
        'trend',
        'GroupEngagementAnalytics',
      ),
    );
  }

  @override
  List<Object?> get props => [
    groupId,
    generatedAt,
    windowDays,
    totalPosts,
    totalReactions,
    totalComments,
    totalViews,
    avgEngagementPerPost,
    activeAuthors,
    trend,
  ];
}

/// Verification breakdown inside the trust score.
class TrustBreakdown extends Equatable {
  final int emailVerified;
  final int identityVerified;
  final int unverified;

  const TrustBreakdown({
    required this.emailVerified,
    required this.identityVerified,
    required this.unverified,
  });

  factory TrustBreakdown.fromJson(Map<String, dynamic> json) {
    return TrustBreakdown(
      emailVerified: SafeParsingUtils.parseIntSafe(json['emailVerified'] ?? json['email_verified']),
      identityVerified: SafeParsingUtils.parseIntSafe(
        json['identityVerified'] ?? json['identity_verified'],
      ),
      unverified: SafeParsingUtils.parseIntSafe(json['unverified']),
    );
  }

  @override
  List<Object?> get props => [emailVerified, identityVerified, unverified];
}

/// Aggregate trust score for a community (connection-service organization).
class GroupTrustAnalytics extends Equatable {
  final String organizationId;
  final DateTime generatedAt;
  final int memberCount;
  final int verifiedMemberCount;
  final double trustScorePct;
  final bool partial;
  final TrustBreakdown breakdown;

  const GroupTrustAnalytics({
    required this.organizationId,
    required this.generatedAt,
    required this.memberCount,
    required this.verifiedMemberCount,
    required this.trustScorePct,
    required this.partial,
    required this.breakdown,
  });

  factory GroupTrustAnalytics.fromJson(Map<String, dynamic> json) {
    final breakdownJson = (json['breakdown'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    return GroupTrustAnalytics(
      organizationId: SafeParsingUtils.parseStringSafe(
        json['organizationId'] ?? json['organization_id'],
      ),
      generatedAt: SafeParsingUtils.parseDateTimeSafe(
        json['generatedAt'] ?? json['generated_at'],
        'generatedAt',
        'GroupTrustAnalytics',
        fallback: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      memberCount: SafeParsingUtils.parseIntSafe(json['memberCount'] ?? json['member_count']),
      verifiedMemberCount: SafeParsingUtils.parseIntSafe(
        json['verifiedMemberCount'] ?? json['verified_member_count'],
      ),
      trustScorePct: SafeParsingUtils.parseDoubleSafe(
        json['trustScorePct'] ?? json['trust_score_pct'],
      ),
      partial: SafeParsingUtils.parseBoolSafe(json['partial']),
      breakdown: TrustBreakdown.fromJson(breakdownJson),
    );
  }

  @override
  List<Object?> get props => [
    organizationId,
    generatedAt,
    memberCount,
    verifiedMemberCount,
    trustScorePct,
    partial,
    breakdown,
  ];
}
