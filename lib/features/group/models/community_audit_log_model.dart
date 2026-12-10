import 'package:equatable/equatable.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/post/models/post_model.dart';

class CommunityAuditLog extends Equatable {
  final String id;
  final String organizationId;
  final String actorUserId;
  final String actorRole;
  final String actionType;
  final String targetType;
  final String targetId;
  final String targetUserId;
  final String previousValue;
  final String newValue;
  final Map<String, String> metadata;
  final DateTime createdAt;
  final GroupUser? actor;
  final GroupUser? targetUser;

  const CommunityAuditLog({
    required this.id,
    required this.organizationId,
    required this.actorUserId,
    required this.actorRole,
    required this.actionType,
    required this.targetType,
    required this.targetId,
    required this.targetUserId,
    required this.previousValue,
    required this.newValue,
    required this.metadata,
    required this.createdAt,
    this.actor,
    this.targetUser,
  });

  factory CommunityAuditLog.fromJson(Map<String, dynamic> json) {
    final rawMetadata = json['metadata'];
    final metadata = <String, String>{};
    if (rawMetadata is Map) {
      rawMetadata.forEach((key, value) {
        metadata[key.toString()] = value?.toString() ?? '';
      });
    }

    return CommunityAuditLog(
      id: SafeParsingUtils.parseStringSafe(json['id']),
      organizationId: SafeParsingUtils.parseStringSafe(
        json['organizationId'] ?? json['organization_id'],
      ),
      actorUserId: SafeParsingUtils.parseStringSafe(
        json['actorUserId'] ?? json['actor_user_id'],
      ),
      actorRole: SafeParsingUtils.parseStringSafe(
        json['actorRole'] ?? json['actor_role'],
      ),
      actionType: SafeParsingUtils.parseStringSafe(
        json['actionType'] ?? json['action_type'],
      ),
      targetType: SafeParsingUtils.parseStringSafe(
        json['targetType'] ?? json['target_type'],
      ),
      targetId: SafeParsingUtils.parseStringSafe(
        json['targetId'] ?? json['target_id'],
      ),
      targetUserId: SafeParsingUtils.parseStringSafe(
        json['targetUserId'] ?? json['target_user_id'],
      ),
      previousValue: SafeParsingUtils.parseStringSafe(
        json['previousValue'] ?? json['previous_value'],
      ),
      newValue: SafeParsingUtils.parseStringSafe(
        json['newValue'] ?? json['new_value'],
      ),
      metadata: metadata,
      createdAt: SafeParsingUtils.parseDateTimeSafe(
        json['createdAt'] ?? json['created_at'],
        'createdAt',
        'CommunityAuditLog',
        fallback: DateTime.now(),
      ),
      actor:
          json['actor'] is Map<String, dynamic>
              ? GroupUser.fromJson(json['actor'] as Map<String, dynamic>)
              : null,
      targetUser:
          json['targetUser'] is Map<String, dynamic>
              ? GroupUser.fromJson(json['targetUser'] as Map<String, dynamic>)
              : null,
    );
  }

  String get actorName => actor?.fullName ?? 'Community staff';
  String get targetUserName => targetUser?.fullName ?? 'member';

  String get actionLabel {
    switch (actionType) {
      case 'role_changed':
        return 'changed role';
      case 'post_hidden':
        return 'hid a post';
      case 'post_shown':
        return 'showed a post';
      case 'post_approved':
        return 'approved a post';
      case 'post_rejected':
        return 'declined a post';
      case 'post_deleted':
        return 'deleted a post';
      case 'comments_enabled':
        return 'enabled comments';
      case 'comments_disabled':
        return 'disabled comments';
      case 'post_pinned':
        return 'pinned a post';
      case 'post_unpinned':
        return 'unpinned a post';
      case 'post_locked':
        return 'locked a post';
      case 'post_unlocked':
        return 'unlocked a post';
      case 'member_removed':
        return 'removed a member';
      default:
        return actionType.replaceAll('_', ' ');
    }
  }

  @override
  List<Object?> get props => [
    id,
    organizationId,
    actorUserId,
    actorRole,
    actionType,
    targetType,
    targetId,
    targetUserId,
    previousValue,
    newValue,
    metadata,
    createdAt,
    actor,
    targetUser,
  ];
}

class PaginatedCommunityAuditLogsResponse extends Equatable {
  final List<CommunityAuditLog> items;
  final int currentPage;
  final int pageSize;
  final int totalCount;
  final int totalPages;
  final bool hasPreviousPage;
  final bool hasNextPage;

  const PaginatedCommunityAuditLogsResponse({
    required this.items,
    required this.currentPage,
    required this.pageSize,
    required this.totalCount,
    required this.totalPages,
    required this.hasPreviousPage,
    required this.hasNextPage,
  });

  factory PaginatedCommunityAuditLogsResponse.fromJson(
    Map<String, dynamic> json,
  ) {
    return PaginatedCommunityAuditLogsResponse(
      items: SafeParsingUtils.parseListSafe(
        json['items'],
        CommunityAuditLog.fromJson,
        'items',
        'CommunityAuditLogs',
      ),
      currentPage: SafeParsingUtils.parseIntSafe(
        json['currentPage'] ?? json['current_page'],
        1,
      ),
      pageSize: SafeParsingUtils.parseIntSafe(
        json['pageSize'] ?? json['page_size'],
        50,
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
