import 'package:equatable/equatable.dart';
import 'package:veryfyd/features/post/models/post_model.dart';

import 'community_access_type.dart';
import 'community_role.dart';

export 'community_access_type.dart';
export 'community_role.dart';

class Group extends Equatable {
  final String id;
  final String name;
  final String description;
  final String coverPhotoUrl;
  final CommunityAccessType accessType;
  final DateTime createdAt;
  final GroupUser creator;
  final int memberCount;
  final int pendingJoinRequestCount;
  final bool isCreator;
  final bool isJoined;
  final bool isJoinRequestPending;
  final CommunityRole currentUserRole;
  final List<String> tags;
  final GroupUser? invitedBy;

  bool get isPublic => accessType.isPublic;
  bool get isInviteOnly => accessType == CommunityAccessType.inviteOnly;
  bool get canModerate => isCreator || currentUserRole.isModerator;
  bool get canAdministrate => isCreator || currentUserRole.isAdmin;

  const Group({
    required this.id,
    required this.name,
    required this.description,
    required this.coverPhotoUrl,
    required this.accessType,
    required this.createdAt,
    required this.creator,
    required this.memberCount,
    required this.pendingJoinRequestCount,
    required this.isCreator,
    required this.isJoined,
    required this.isJoinRequestPending,
    this.currentUserRole = CommunityRole.member,
    this.tags = const [],
    this.invitedBy,
  });

  factory Group.fromJson(Map<String, dynamic> json) {
    return Group(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      name: SafeParsingUtils.parseStringSafe(json['name']),
      description: SafeParsingUtils.parseStringSafe(json['description']),
      coverPhotoUrl: SafeParsingUtils.parseStringSafe(
        json['coverPhotoUrl'] ?? json['cover_photo_url'],
      ),
      accessType: CommunityAccessType.fromString(
        json['accessType'] ?? json['access_type'],
      ),
      createdAt: SafeParsingUtils.parseDateTimeSafe(
        json['createdAt'] ?? json['created_at'],
        'createdAt',
        'Group',
        fallback: DateTime.now(),
      ),
      creator: GroupUser.fromJson(
        (json['creator'] as Map<String, dynamic>?) ?? const <String, dynamic>{},
      ),
      memberCount: SafeParsingUtils.parseIntSafe(
        json['memberCount'] ?? json['member_count'],
      ),
      pendingJoinRequestCount: SafeParsingUtils.parseIntSafe(
        json['pendingJoinRequestCount'] ?? json['pending_join_request_count'],
      ),
      isCreator: SafeParsingUtils.parseBoolSafe(
        json['isCreator'] ?? json['is_creator'],
      ),
      isJoined: SafeParsingUtils.parseBoolSafe(
        json['isJoined'] ?? json['is_joined'],
      ),
      isJoinRequestPending: SafeParsingUtils.parseBoolSafe(
        json['isJoinRequestPending'] ?? json['is_join_request_pending'],
      ),
      currentUserRole: CommunityRole.fromString(
        json['currentUserRole'] as String? ?? json['current_user_role'] as String?,
      ),
      tags: (json['tags'] as List<dynamic>?)
              ?.map((t) => t.toString())
              .toList() ??
          const [],
      invitedBy: json['invitedByUser'] != null
          ? GroupUser.fromJson(json['invitedByUser'] as Map<String, dynamic>)
          : null,
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    description,
    coverPhotoUrl,
    accessType,
    createdAt,
    creator,
    memberCount,
    pendingJoinRequestCount,
    isCreator,
    isJoined,
    isJoinRequestPending,
    currentUserRole,
    tags,
    invitedBy,
  ];
}

class GroupUser extends Equatable {
  final String id;
  final String firstName;
  final String lastName;
  final String email;
  final String profilePic;

  const GroupUser({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.profilePic,
  });

  String get fullName {
    final fullName = '$firstName $lastName'.trim();
    return fullName.isNotEmpty ? fullName : 'Veryfyd User';
  }

  factory GroupUser.fromJson(Map<String, dynamic> json) {
    return GroupUser(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      firstName: SafeParsingUtils.parseStringSafe(json['firstName']),
      lastName: SafeParsingUtils.parseStringSafe(json['lastName']),
      email: SafeParsingUtils.parseStringSafe(json['email']),
      profilePic: SafeParsingUtils.parseStringSafe(
        json['profilePic'] ?? json['profile_pic'],
      ),
    );
  }

  @override
  List<Object?> get props => [id, firstName, lastName, email, profilePic];
}

class PaginatedGroupsResponse extends Equatable {
  final List<Group> items;
  final int currentPage;
  final int pageSize;
  final int totalCount;
  final int totalPages;
  final bool hasPreviousPage;
  final bool hasNextPage;

  const PaginatedGroupsResponse({
    required this.items,
    required this.currentPage,
    required this.pageSize,
    required this.totalCount,
    required this.totalPages,
    required this.hasPreviousPage,
    required this.hasNextPage,
  });

  factory PaginatedGroupsResponse.fromJson(Map<String, dynamic> json) {
    return PaginatedGroupsResponse(
      items: SafeParsingUtils.parseListSafe(
        json['items'],
        Group.fromJson,
        'items',
        'Groups',
      ),
      currentPage: SafeParsingUtils.parseIntSafe(
        json['currentPage'] ?? json['current_page'],
        1,
      ),
      pageSize: SafeParsingUtils.parseIntSafe(
        json['pageSize'] ?? json['page_size'],
        10,
      ),
      totalCount: SafeParsingUtils.parseIntSafe(
        json['totalCount'] ?? json['total_count'],
      ),
      totalPages: SafeParsingUtils.parseIntSafe(
        json['totalPages'] ?? json['total_pages'],
        1,
      ),
      hasPreviousPage: SafeParsingUtils.parseBoolSafe(
        json['hasPreviousPage'] ?? json['has_previous_page'],
      ),
      hasNextPage: SafeParsingUtils.parseBoolSafe(
        json['hasNextPage'] ?? json['has_next_page'],
      ),
    );
  }

  @override
  List<Object?> get props => [
    items,
    currentPage,
    pageSize,
    totalCount,
    totalPages,
    hasPreviousPage,
    hasNextPage,
  ];
}

class GroupInvitation extends Equatable {
  final String organizationId;
  final String organizationName;
  final bool isPublic;
  final GroupInvitationMembership membership;
  final GroupUser? invitedBy;

  const GroupInvitation({
    required this.organizationId,
    required this.organizationName,
    required this.isPublic,
    required this.membership,
    this.invitedBy,
  });

  factory GroupInvitation.fromJson(Map<String, dynamic> json) {
    return GroupInvitation(
      organizationId: SafeParsingUtils.parseStringSafe(
        json['organizationId'] ?? json['groupId'] ?? json['id'],
      ),
      organizationName: SafeParsingUtils.parseStringSafe(
        json['organizationName'] ?? json['name'],
      ),
      isPublic: SafeParsingUtils.parseBoolSafe(
        json['isPublic'] ?? json['is_public'],
      ),
      membership: GroupInvitationMembership.fromJson(
        (json['membership'] as Map<String, dynamic>?) ??
            const <String, dynamic>{},
      ),
      invitedBy: json['invitedByUser'] != null
          ? GroupUser.fromJson(json['invitedByUser'] as Map<String, dynamic>)
          : null,
    );
  }

  @override
  List<Object?> get props => [
    organizationId,
    organizationName,
    isPublic,
    membership,
    invitedBy,
  ];
}

class GroupInvitationMembership extends Equatable {
  final String id;
  final String organizationId;
  final String userId;
  final bool isCreator;
  final bool isJoined;
  final bool isJoinRequest;
  final DateTime? invitedOn;
  final DateTime? joinedOn;

  const GroupInvitationMembership({
    required this.id,
    required this.organizationId,
    required this.userId,
    required this.isCreator,
    required this.isJoined,
    required this.isJoinRequest,
    required this.invitedOn,
    required this.joinedOn,
  });

  factory GroupInvitationMembership.fromJson(Map<String, dynamic> json) {
    return GroupInvitationMembership(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      organizationId: SafeParsingUtils.parseStringSafe(
        json['organizationId'] ?? json['groupId'],
      ),
      userId: SafeParsingUtils.parseStringSafe(json['userId']),
      isCreator: SafeParsingUtils.parseBoolSafe(
        json['isCreator'] ?? json['is_creator'],
      ),
      isJoined: SafeParsingUtils.parseBoolSafe(
        json['isJoined'] ?? json['is_joined'],
      ),
      isJoinRequest: SafeParsingUtils.parseBoolSafe(
        json['isJoinRequest'] ?? json['is_join_request'],
      ),
      invitedOn: _parseOptionalDateTime(
        json['invitedOn'] ?? json['invited_on'],
      ),
      joinedOn: _parseOptionalDateTime(json['joinedOn'] ?? json['joined_on']),
    );
  }

  static DateTime? _parseOptionalDateTime(dynamic value) {
    final raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) {
      return null;
    }

    return SafeParsingUtils.parseDateTimeSafe(
      raw,
      'dateTime',
      'GroupInvitationMembership',
      fallback: DateTime.now(),
    );
  }

  @override
  List<Object?> get props => [
    id,
    organizationId,
    userId,
    isCreator,
    isJoined,
    isJoinRequest,
    invitedOn,
    joinedOn,
  ];
}

class PaginatedGroupInvitationsResponse extends Equatable {
  final List<GroupInvitation> items;
  final int currentPage;
  final int pageSize;
  final int totalCount;
  final int totalPages;
  final bool hasPreviousPage;
  final bool hasNextPage;

  const PaginatedGroupInvitationsResponse({
    required this.items,
    required this.currentPage,
    required this.pageSize,
    required this.totalCount,
    required this.totalPages,
    required this.hasPreviousPage,
    required this.hasNextPage,
  });

  factory PaginatedGroupInvitationsResponse.fromJson(
    Map<String, dynamic> json,
  ) {
    return PaginatedGroupInvitationsResponse(
      items: SafeParsingUtils.parseListSafe(
        json['items'],
        GroupInvitation.fromJson,
        'items',
        'GroupInvitations',
      ),
      currentPage: SafeParsingUtils.parseIntSafe(
        json['currentPage'] ?? json['current_page'],
        1,
      ),
      pageSize: SafeParsingUtils.parseIntSafe(
        json['pageSize'] ?? json['page_size'],
        10,
      ),
      totalCount: SafeParsingUtils.parseIntSafe(
        json['totalCount'] ?? json['total_count'],
      ),
      totalPages: SafeParsingUtils.parseIntSafe(
        json['totalPages'] ?? json['total_pages'],
        1,
      ),
      hasPreviousPage: SafeParsingUtils.parseBoolSafe(
        json['hasPreviousPage'] ?? json['has_previous_page'],
      ),
      hasNextPage: SafeParsingUtils.parseBoolSafe(
        json['hasNextPage'] ?? json['has_next_page'],
      ),
    );
  }

  @override
  List<Object?> get props => [
    items,
    currentPage,
    pageSize,
    totalCount,
    totalPages,
    hasPreviousPage,
    hasNextPage,
  ];
}

class GroupMember extends Equatable {
  final String id;
  final String organizationId;
  final String userId;
  final bool isCreator;
  final bool isJoined;
  final bool isJoinRequest;
  final DateTime? invitedOn;
  final DateTime? joinedOn;
  final GroupUser user;
  final String role;

  const GroupMember({
    required this.id,
    required this.organizationId,
    required this.userId,
    required this.isCreator,
    required this.isJoined,
    required this.isJoinRequest,
    required this.invitedOn,
    required this.joinedOn,
    required this.user,
    this.role = 'member',
  });

  factory GroupMember.fromJson(Map<String, dynamic> json) {
    return GroupMember(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      organizationId: SafeParsingUtils.parseStringSafe(
        json['organizationId'] ?? json['groupId'],
      ),
      userId: SafeParsingUtils.parseStringSafe(json['userId']),
      isCreator: SafeParsingUtils.parseBoolSafe(
        json['isCreator'] ?? json['is_creator'],
      ),
      isJoined: SafeParsingUtils.parseBoolSafe(
        json['isJoined'] ?? json['is_joined'],
      ),
      isJoinRequest: SafeParsingUtils.parseBoolSafe(
        json['isJoinRequest'] ?? json['is_join_request'],
      ),
      invitedOn: GroupInvitationMembership._parseOptionalDateTime(
        json['invitedOn'] ?? json['invited_on'],
      ),
      joinedOn: GroupInvitationMembership._parseOptionalDateTime(
        json['joinedOn'] ?? json['joined_on'],
      ),
      user: GroupUser.fromJson(
        (json['user'] as Map<String, dynamic>?) ?? const <String, dynamic>{},
      ),
      role: (json['role'] as String?) ?? 'member',
    );
  }

  @override
  List<Object?> get props => [
    id,
    organizationId,
    userId,
    isCreator,
    isJoined,
    isJoinRequest,
    invitedOn,
    joinedOn,
    user,
    role,
  ];
}

class PaginatedGroupMembersResponse extends Equatable {
  final List<GroupMember> items;
  final int currentPage;
  final int pageSize;
  final int totalCount;
  final int totalPages;
  final bool hasPreviousPage;
  final bool hasNextPage;

  const PaginatedGroupMembersResponse({
    required this.items,
    required this.currentPage,
    required this.pageSize,
    required this.totalCount,
    required this.totalPages,
    required this.hasPreviousPage,
    required this.hasNextPage,
  });

  factory PaginatedGroupMembersResponse.fromJson(Map<String, dynamic> json) {
    return PaginatedGroupMembersResponse(
      items: SafeParsingUtils.parseListSafe(
        json['items'],
        GroupMember.fromJson,
        'items',
        'GroupMembers',
      ),
      currentPage: SafeParsingUtils.parseIntSafe(
        json['currentPage'] ?? json['current_page'],
        1,
      ),
      pageSize: SafeParsingUtils.parseIntSafe(
        json['pageSize'] ?? json['page_size'],
        10,
      ),
      totalCount: SafeParsingUtils.parseIntSafe(
        json['totalCount'] ?? json['total_count'],
      ),
      totalPages: SafeParsingUtils.parseIntSafe(
        json['totalPages'] ?? json['total_pages'],
        1,
      ),
      hasPreviousPage: SafeParsingUtils.parseBoolSafe(
        json['hasPreviousPage'] ?? json['has_previous_page'],
      ),
      hasNextPage: SafeParsingUtils.parseBoolSafe(
        json['hasNextPage'] ?? json['has_next_page'],
      ),
    );
  }

  @override
  List<Object?> get props => [
    items,
    currentPage,
    pageSize,
    totalCount,
    totalPages,
    hasPreviousPage,
    hasNextPage,
  ];
}
