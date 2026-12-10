// test/features/group/group_analytics_model_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/group/models/group_analytics_model.dart';

void main() {
  group('MemberGrowthAnalytics.fromJson', () {
    test('parses camelCase contract fields and series', () {
      final m = MemberGrowthAnalytics.fromJson(const {
        'organizationId': 'org-1',
        'generatedAt': '2026-06-16T08:00:00Z',
        'windowDays': 90,
        'granularity': 'weekly',
        'totalMembers': 128,
        'newMembersInWindow': 34,
        'growthRatePct': 36.2,
        'series': [
          {'periodStart': '2026-03-01', 'newMembers': 5, 'cumulativeMembers': 99},
          {'periodStart': '2026-03-08', 'newMembers': 7, 'cumulativeMembers': 106},
        ],
      });

      expect(m.organizationId, 'org-1');
      expect(m.generatedAt, DateTime.utc(2026, 6, 16, 8));
      expect(m.windowDays, 90);
      expect(m.granularity, 'weekly');
      expect(m.totalMembers, 128);
      expect(m.newMembersInWindow, 34);
      expect(m.growthRatePct, 36.2);
      expect(m.series, hasLength(2));
      expect(m.series.first.periodStart, DateTime.utc(2026, 3, 1));
      expect(m.series.first.newMembers, 5);
      expect(m.series.first.cumulativeMembers, 99);
      expect(m.series.last.cumulativeMembers, 106);
    });

    test('tolerates snake_case keys and missing series', () {
      final m = MemberGrowthAnalytics.fromJson(const {
        'organization_id': 'org-2',
        'generated_at': '2026-06-16T08:00:00Z',
        'window_days': 30,
        'granularity': 'daily',
        'total_members': 4,
        'new_members_in_window': 0,
        'growth_rate_pct': 0,
      });

      expect(m.organizationId, 'org-2');
      expect(m.windowDays, 30);
      expect(m.granularity, 'daily');
      expect(m.totalMembers, 4);
      expect(m.growthRatePct, 0.0);
      expect(m.series, isEmpty);
    });
  });

  group('GroupEngagementAnalytics.fromJson', () {
    test('parses camelCase contract fields and trend', () {
      final m = GroupEngagementAnalytics.fromJson(const {
        'groupId': 'g-1',
        'generatedAt': '2026-06-16T08:00:00Z',
        'windowDays': 90,
        'totalPosts': 240,
        'totalReactions': 1820,
        'totalComments': 540,
        'totalViews': 30210,
        'avgEngagementPerPost': 9.8,
        'activeAuthors': 22,
        'trend': [
          {'periodStart': '2026-03-01', 'posts': 12, 'reactions': 90, 'comments': 30},
        ],
      });

      expect(m.groupId, 'g-1');
      expect(m.windowDays, 90);
      expect(m.totalPosts, 240);
      expect(m.totalReactions, 1820);
      expect(m.totalComments, 540);
      expect(m.totalViews, 30210);
      expect(m.avgEngagementPerPost, 9.8);
      expect(m.activeAuthors, 22);
      expect(m.trend, hasLength(1));
      expect(m.trend.first.periodStart, DateTime.utc(2026, 3, 1));
      expect(m.trend.first.posts, 12);
      expect(m.trend.first.reactions, 90);
      expect(m.trend.first.comments, 30);
    });

    test('tolerates snake_case keys and missing trend', () {
      final m = GroupEngagementAnalytics.fromJson(const {
        'group_id': 'g-2',
        'generated_at': '2026-06-16T08:00:00Z',
        'window_days': 7,
        'total_posts': 0,
        'total_reactions': 0,
        'total_comments': 0,
        'total_views': 0,
        'avg_engagement_per_post': 0,
        'active_authors': 0,
      });

      expect(m.groupId, 'g-2');
      expect(m.windowDays, 7);
      expect(m.totalPosts, 0);
      expect(m.trend, isEmpty);
    });
  });

  group('GroupTrustAnalytics.fromJson', () {
    test('parses camelCase contract fields and breakdown', () {
      final m = GroupTrustAnalytics.fromJson(const {
        'organizationId': 'org-1',
        'generatedAt': '2026-06-16T08:00:00Z',
        'memberCount': 128,
        'verifiedMemberCount': 86,
        'trustScorePct': 67.2,
        'partial': false,
        'breakdown': {'emailVerified': 110, 'identityVerified': 86, 'unverified': 18},
      });

      expect(m.organizationId, 'org-1');
      expect(m.memberCount, 128);
      expect(m.verifiedMemberCount, 86);
      expect(m.trustScorePct, 67.2);
      expect(m.partial, isFalse);
      expect(m.breakdown.emailVerified, 110);
      expect(m.breakdown.identityVerified, 86);
      expect(m.breakdown.unverified, 18);
    });

    test('tolerates snake_case keys and missing breakdown', () {
      final m = GroupTrustAnalytics.fromJson(const {
        'organization_id': 'org-2',
        'generated_at': '2026-06-16T08:00:00Z',
        'member_count': 0,
        'verified_member_count': 0,
        'trust_score_pct': 0,
        'partial': true,
      });

      expect(m.organizationId, 'org-2');
      expect(m.memberCount, 0);
      expect(m.partial, isTrue);
      expect(m.breakdown.emailVerified, 0);
      expect(m.breakdown.identityVerified, 0);
      expect(m.breakdown.unverified, 0);
    });
  });
}
