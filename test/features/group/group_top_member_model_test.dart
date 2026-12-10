// test/features/group/group_top_member_model_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/group/models/group_top_member_model.dart';

void main() {
  group('GroupTopMembersResponse.fromJson', () {
    test('parses members with nested user and camelCase metrics', () {
      final response = GroupTopMembersResponse.fromJson(const {
        'groupId': 'g1',
        'generatedAt': '2026-06-11T08:00:00Z',
        'members': [
          {
            'user': {
              'id': 'u1',
              'firstName': 'Ava',
              'lastName': 'Mendoza',
              'profilePic': 'pic.jpg',
            },
            'likeCount': 130,
            'dislikeCount': 2,
            'netScore': 128,
            'postCount': 9,
          },
        ],
      });

      expect(response.groupId, 'g1');
      expect(response.members, hasLength(1));
      final m = response.members.first;
      expect(m.userId, 'u1');
      expect(m.fullName, 'Ava Mendoza');
      expect(m.shortName, 'Ava M.');
      expect(m.profilePic, 'pic.jpg');
      expect(m.netScore, 128);
      expect(m.postCount, 9);
      expect(m.likeCount, 130);
      expect(m.dislikeCount, 2);
      expect(response.generatedAt, DateTime.utc(2026, 6, 11, 8));
    });

    test('tolerates snake_case metrics and missing/empty members', () {
      final snake = GroupTopMember.fromJson(const {
        'user': {'id': 'u2', 'first_name': 'Jon', 'last_name': 'Reyes'},
        'net_score': 96,
        'post_count': 4,
      });
      expect(snake.userId, 'u2');
      expect(snake.netScore, 96);
      expect(snake.postCount, 4);

      final empty = GroupTopMembersResponse.fromJson(const {'groupId': 'g2'});
      expect(empty.members, isEmpty);
    });
  });
}
