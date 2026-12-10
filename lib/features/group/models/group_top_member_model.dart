import 'package:equatable/equatable.dart';
import 'package:veryfyd/features/post/models/post_model.dart';

class GroupTopMember extends Equatable {
  final String userId;
  final String firstName;
  final String lastName;
  final String profilePic;
  final int likeCount;
  final int dislikeCount;
  final int netScore;
  final int postCount;

  const GroupTopMember({
    required this.userId,
    required this.firstName,
    required this.lastName,
    required this.profilePic,
    required this.likeCount,
    required this.dislikeCount,
    required this.netScore,
    required this.postCount,
  });

  String get fullName {
    final name = '$firstName $lastName'.trim();
    return name.isNotEmpty ? name : 'Veryfyd User';
  }

  /// "Ava M." — first name + last initial, for the compact strip.
  String get shortName {
    final first = firstName.trim();
    if (first.isEmpty) return fullName;
    final last = lastName.trim();
    return last.isEmpty ? first : '$first ${last[0]}.';
  }

  factory GroupTopMember.fromJson(Map<String, dynamic> json) {
    final user = (json['user'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    return GroupTopMember(
      userId: SafeParsingUtils.parseStringSafe(user['id'] ?? user['userId']),
      firstName: SafeParsingUtils.parseStringSafe(user['firstName'] ?? user['first_name']),
      lastName: SafeParsingUtils.parseStringSafe(user['lastName'] ?? user['last_name']),
      profilePic: SafeParsingUtils.parseStringSafe(user['profilePic'] ?? user['profile_pic']),
      likeCount: SafeParsingUtils.parseIntSafe(json['likeCount'] ?? json['like_count']),
      dislikeCount: SafeParsingUtils.parseIntSafe(json['dislikeCount'] ?? json['dislike_count']),
      netScore: SafeParsingUtils.parseIntSafe(json['netScore'] ?? json['net_score']),
      postCount: SafeParsingUtils.parseIntSafe(json['postCount'] ?? json['post_count']),
    );
  }

  @override
  List<Object?> get props => [
    userId,
    firstName,
    lastName,
    profilePic,
    likeCount,
    dislikeCount,
    netScore,
    postCount,
  ];
}

class GroupTopMembersResponse extends Equatable {
  final String groupId;
  final DateTime generatedAt;
  final List<GroupTopMember> members;

  const GroupTopMembersResponse({
    required this.groupId,
    required this.generatedAt,
    required this.members,
  });

  factory GroupTopMembersResponse.fromJson(Map<String, dynamic> json) {
    return GroupTopMembersResponse(
      groupId: SafeParsingUtils.parseStringSafe(json['groupId'] ?? json['group_id']),
      generatedAt: SafeParsingUtils.parseDateTimeSafe(
        json['generatedAt'] ?? json['generated_at'],
        'generatedAt',
        'GroupTopMembersResponse',
        fallback: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      members: SafeParsingUtils.parseListSafe(
        json['members'],
        GroupTopMember.fromJson,
        'members',
        'GroupTopMembersResponse',
      ),
    );
  }

  @override
  List<Object?> get props => [groupId, generatedAt, members];
}
