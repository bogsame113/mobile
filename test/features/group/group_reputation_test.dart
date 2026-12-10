// test/features/group/group_reputation_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/models/group_top_member_model.dart';
import 'package:veryfyd/features/group/utils/group_reputation.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';

GroupMember _member(String userId, {bool isCreator = false}) => GroupMember(
  id: 'm-$userId',
  organizationId: 'g1',
  userId: userId,
  isCreator: isCreator,
  isJoined: true,
  isJoinRequest: false,
  invitedOn: null,
  joinedOn: DateTime(2026, 1, 1),
  user: GroupUser(
    id: userId,
    firstName: 'F$userId',
    lastName: 'L$userId',
    email: '$userId@x.com',
    profilePic: '',
  ),
);

GroupTopMember _top(String userId, int netScore) => GroupTopMember(
  userId: userId,
  firstName: 'F$userId',
  lastName: 'L$userId',
  profilePic: '',
  likeCount: netScore,
  dislikeCount: 0,
  netScore: netScore,
  postCount: 3,
);

Post _post(String id, String authorId, int reactionCount, DateTime publishedAt) => Post(
  id: id,
  title: '',
  content: 'c',
  publishedAt: publishedAt,
  totalPostReactions: reactionCount,
  like: 0,
  love: 0,
  funny: 0,
  sad: 0,
  commentsCount: 0,
  tags: const [],
  images: const [],
  privacy: PostPrivacy.public,
  createdAt: publishedAt,
  author: Author(
    id: authorId,
    firstName: 'F',
    lastName: 'L',
    email: 'a@x.com',
    profile: Profile(
      id: 'p',
      userName: 'u',
      profilePic: '',
      aboutMe: '',
      gender: '',
      birthdate: DateTime(1990, 1, 1),
    ),
    educationalBackground: const [],
    contactInformation: const [],
    workplace: const [],
  ),
  reactionCount: reactionCount,
);

void main() {
  group('rankMembersForSheet', () {
    test('puts qualifiers first in server order with ranks, others after', () {
      final members = [_member('a'), _member('b'), _member('c'), _member('d')];
      final topMembers = [_top('c', 90), _top('a', 40)]; // server order: c then a
      final verified = {'a': true};

      final ranked = GroupReputation.rankMembersForSheet(
        members: members,
        topMembers: topMembers,
        verifiedById: verified,
      );

      expect(ranked.map((r) => r.member.userId).toList(), ['c', 'a', 'b', 'd']);
      expect(ranked[0].rank, 1);
      expect(ranked[0].netScore, 90);
      expect(ranked[0].isQualifier, isTrue);
      expect(ranked[1].rank, 2);
      expect(ranked[1].isVerified, isTrue);
      expect(ranked[2].rank, isNull);
      expect(ranked[2].isQualifier, isFalse);
    });
  });

  group('selectTopContributions', () {
    test('keeps only top-member posts, sorts by reactions, caps per author and total', () {
      final posts = [
        _post('p1', 'a', 10, DateTime(2026, 6, 1)),
        _post('p2', 'a', 50, DateTime(2026, 6, 2)),
        _post('p3', 'a', 30, DateTime(2026, 6, 3)),
        _post('p4', 'b', 40, DateTime(2026, 6, 4)),
        _post('p5', 'x', 99, DateTime(2026, 6, 5)), // x is NOT a top member
      ];

      final result = GroupReputation.selectTopContributions(
        posts: posts,
        topMemberIds: {'a', 'b'},
        limit: 3,
        maxPerAuthor: 2,
      );

      expect(result.map((p) => p.id).toList(), ['p2', 'p4', 'p3']);
      expect(result.any((p) => p.id == 'p5'), isFalse); // non-top excluded
      expect(result.where((p) => p.author.id == 'a').length, 2); // per-author cap
    });

    test('returns empty when no loaded post is by a top member', () {
      final posts = [_post('p1', 'x', 10, DateTime(2026, 6, 1))];
      final result = GroupReputation.selectTopContributions(posts: posts, topMemberIds: {'a'});
      expect(result, isEmpty);
    });
  });
}
