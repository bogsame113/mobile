import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/models/post_model.dart';

Map<String, dynamic> _authorJson(String key, Object? value) => {
  'id': 'author-1',
  'firstName': 'Sharon',
  'lastName': 'Amot',
  'email': 'sharon@example.com',
  key: value,
  'profile': {
    'id': 'profile-1',
    'userName': 'sharon',
    'profilePic': 'avatar-file-id',
    'aboutMe': '',
    'gender': '',
    'birthdate': '1990-01-01T00:00:00.000Z',
  },
};

void main() {
  group('Author.fromJson', () {
    test('normalizes supported author level keys', () {
      expect(Author.fromJson(_authorJson('userLevel', 1)).userLevel, 1);
      expect(Author.fromJson(_authorJson('user_level', '3')).userLevel, 3);
      expect(Author.fromJson(_authorJson('level', 5)).userLevel, 5);
    });

    test('keeps levels above five and gives no border to level 0', () {
      expect(Author.fromJson(_authorJson('userLevel', 6)).userLevel, 6);
      expect(Author.fromJson(_authorJson('userLevel', 9)).userLevel, 9);
      expect(Author.fromJson(_authorJson('userLevel', 0)).userLevel, isNull);
      expect(Author.fromJson(_authorJson('userLevel', -1)).userLevel, isNull);
    });

    test('falls back to level 6 when the level is missing or invalid', () {
      expect(Author.fromJson(_authorJson('userLevel', null)).userLevel, 6);
      expect(Author.fromJson(_authorJson('other', 1)).userLevel, 6);
      expect(
        Author.fromJson(_authorJson('userLevel', 'invalid')).userLevel,
        6,
      );
    });
  });

  group('Post.fromJson', () {
    test('parses popular analytics from nested and alternate keys', () {
      final post = Post.fromJson(const {
        'id': 'post-1',
        'title': 'Popular post',
        'content': 'Testing analytics parsing',
        'publishedAt': '2026-03-10T08:00:00.000Z',
        'createdAt': '2026-03-10T08:00:00.000Z',
        'privacy': 'public',
        'author': {
          'id': 'author-1',
          'firstName': 'Dindo',
          'lastName': 'Reyes',
          'email': 'dindo@example.com',
          'profile': {
            'id': 'profile-1',
            'userName': 'dindo',
            'profilePic': '',
            'aboutMe': '',
            'gender': '',
            'birthdate': '1990-01-01T00:00:00.000Z',
          },
        },
        'analytics': {
          'totalViews': 128,
          'totalShares': 9,
          'totalReactions': 17,
          'totalComments': 4,
          'popularityScore': 42.5,
          'lastEngagementAt': '2026-03-10T09:15:00.000Z',
        },
        'reaction_count': 15,
        'comments_count': 3,
        'share_count': 7,
        'view_count': 120,
        'popularity_score': 39.5,
      });

      expect(post.viewCount, 128);
      expect(post.shareCount, 9);
      expect(post.reactionCount, 17);
      expect(post.totalPostReactions, 17);
      expect(post.commentsCount, 4);
      expect(post.popularityScore, 42.5);
      expect(post.lastEngagementAt, DateTime.parse('2026-03-10T09:15:00.000Z'));
    });
  });
}
