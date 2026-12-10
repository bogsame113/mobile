import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/models/group_top_member_model.dart';
import 'package:veryfyd/features/post/models/post_model.dart';

/// A group member annotated with reputation rank and badge flags for display.
/// `rank`/`netScore` are null for non-qualifiers (members the server did not
/// rank). Pure value object — no I/O.
class RankedMember {
  final GroupMember member;
  final int? rank;
  final int? netScore;
  final bool isVerified;

  const RankedMember({required this.member, required this.isVerified, this.rank, this.netScore});

  bool get isQualifier => rank != null;
  bool get isCreator => member.isCreator;
}

/// Pure, I/O-free reputation blending — mirrors the backend's GroupMemberRanking.
class GroupReputation {
  /// Orders a loaded member page for the member sheet: server-ranked qualifiers
  /// first (in server order, 1-based rank), then everyone else in their existing
  /// order. The server ranks at most 10 members, so most members are "others".
  static List<RankedMember> rankMembersForSheet({
    required List<GroupMember> members,
    required List<GroupTopMember> topMembers,
    required Map<String, bool> verifiedById,
  }) {
    final orderByUserId = <String, int>{};
    final netByUserId = <String, int>{};
    for (var i = 0; i < topMembers.length; i++) {
      orderByUserId[topMembers[i].userId] = i;
      netByUserId[topMembers[i].userId] = topMembers[i].netScore;
    }

    final qualifiers = <GroupMember>[];
    final others = <GroupMember>[];
    for (final member in members) {
      if (orderByUserId.containsKey(member.userId)) {
        qualifiers.add(member);
      } else {
        others.add(member);
      }
    }

    qualifiers.sort((a, b) => orderByUserId[a.userId]!.compareTo(orderByUserId[b.userId]!));

    final ranked = <RankedMember>[];
    for (var i = 0; i < qualifiers.length; i++) {
      final member = qualifiers[i];
      ranked.add(
        RankedMember(
          member: member,
          rank: i + 1,
          netScore: netByUserId[member.userId],
          isVerified: verifiedById[member.userId] ?? false,
        ),
      );
    }
    for (final member in others) {
      ranked.add(RankedMember(member: member, isVerified: verifiedById[member.userId] ?? false));
    }

    // Creator always first, regardless of reputation rank.
    final creatorIndex = ranked.indexWhere((r) => r.isCreator);
    if (creatorIndex > 0) {
      final creator = ranked.removeAt(creatorIndex);
      ranked.insert(0, creator);
    }

    return ranked;
  }

  /// Picks the posts to pin from the loaded feed: only posts authored by a top
  /// member, sorted by reaction count (newest as tiebreak), capped at [limit]
  /// with at most [maxPerAuthor] per author. Empty when no candidate exists.
  static List<Post> selectTopContributions({
    required List<Post> posts,
    required Set<String> topMemberIds,
    int limit = 3,
    int maxPerAuthor = 2,
  }) {
    final candidates = posts.where((post) => topMemberIds.contains(post.author.id)).toList();
    candidates.sort((a, b) {
      final byReactions = b.reactionCount.compareTo(a.reactionCount);
      if (byReactions != 0) return byReactions;
      return b.publishedAt.compareTo(a.publishedAt);
    });

    final perAuthor = <String, int>{};
    final result = <Post>[];
    for (final post in candidates) {
      if (result.length >= limit) break;
      final count = perAuthor[post.author.id] ?? 0;
      if (count >= maxPerAuthor) continue;
      perAuthor[post.author.id] = count + 1;
      result.add(post);
    }
    return result;
  }
}
