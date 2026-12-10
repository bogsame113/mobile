import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/models/creator_studio_dashboard_model.dart';
import 'package:veryfyd/features/post/models/creator_studio_trend.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';

CreatorStudioTopPost _item({
  required String id,
  required DateTime publishedAt,
  int views = 0,
  int shares = 0,
  int reactions = 0,
  int comments = 0,
}) {
  final post = Post(
    id: id,
    title: id,
    content: '',
    publishedAt: publishedAt,
    totalPostReactions: reactions,
    like: 0,
    love: 0,
    funny: 0,
    sad: 0,
    commentsCount: comments,
    tags: const [],
    images: const [],
    privacy: PostPrivacy.public,
    createdAt: publishedAt,
    author: Author.fromJson(const {'id': 'a'}),
    reactionCount: reactions,
    shareCount: shares,
    viewCount: views,
  );
  return CreatorStudioTopPost(
    post: post,
    totalViews: views,
    totalShareActions: shares,
  );
}

void main() {
  test('orders points by publish date, oldest first', () {
    final points = buildCreatorStudioTrend([
      _item(id: 'new', publishedAt: DateTime(2026, 10, 11), views: 30),
      _item(id: 'old', publishedAt: DateTime(2026, 10, 1), views: 5),
      _item(id: 'mid', publishedAt: DateTime(2026, 10, 6), views: 12),
    ]);

    expect(points.map((p) => p.views), [5, 12, 30]);
  });

  test('carries views, reactions, comments and shares of each post', () {
    final points = buildCreatorStudioTrend([
      _item(
        id: 'p',
        publishedAt: DateTime(2026, 10, 1),
        views: 24,
        reactions: 4,
        comments: 2,
        shares: 1,
      ),
    ]);

    expect(points.single.views, 24);
    expect(points.single.reactions, 4);
    expect(points.single.comments, 2);
    expect(points.single.shares, 1);
  });

  test('has no points without posts', () {
    expect(buildCreatorStudioTrend(const []), isEmpty);
  });
}
