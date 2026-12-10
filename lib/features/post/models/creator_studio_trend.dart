import 'creator_studio_dashboard_model.dart';

/// One point of the Creator Studio trend chart: a post and how it performed.
class CreatorStudioTrendPoint {
  const CreatorStudioTrendPoint({
    required this.date,
    required this.views,
    required this.reactions,
    required this.comments,
    required this.shares,
  });

  final DateTime date;
  final int views;
  final int reactions;
  final int comments;
  final int shares;
}

/// Performance of the creator's top posts in publishing order, oldest first,
/// for the trend chart. The API has no per-day series, so each point is one
/// post placed at its publish date.
List<CreatorStudioTrendPoint> buildCreatorStudioTrend(
  Iterable<CreatorStudioTopPost> topPosts,
) {
  final points = <CreatorStudioTrendPoint>[
    for (final item in topPosts)
      CreatorStudioTrendPoint(
        date: item.post.publishedAt,
        views: item.totalViews,
        reactions: item.post.reactionCount,
        comments: item.post.commentsCount,
        shares: item.totalShareActions,
      ),
  ];
  points.sort((a, b) => a.date.compareTo(b.date));
  return points;
}
