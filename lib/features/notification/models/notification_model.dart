class NotificationActor {
  final String id;
  final String fullName;
  final String? profilePictureUrl;

  NotificationActor({
    required this.id,
    required this.fullName,
    this.profilePictureUrl,
  });

  factory NotificationActor.fromJson(Map<String, dynamic> json) {
    final firstName = _readString(json['firstName']);
    final lastName = _readString(json['lastName']);
    final fullNameFromParts = '$firstName $lastName'.trim();
    final nestedProfile = _asMap(json['profile']);
    final profilePicture =
        _readString(json['profilePictureUrl']) ??
        _readString(json['profilePicture']) ??
        _readString(json['profilePic']) ??
        _readString(json['avatar']) ??
        _readString(json['avatarUrl']) ??
        _readString(nestedProfile?['profilePictureUrl']) ??
        _readString(nestedProfile?['profilePicture']) ??
        _readString(nestedProfile?['profilePic']) ??
        _readString(nestedProfile?['avatar']) ??
        _readString(nestedProfile?['avatarUrl']);

    return NotificationActor(
      id: _readString(json['id']) ?? _readString(json['userId']) ?? '',
      fullName:
          _readString(json['fullName']) ??
          (fullNameFromParts.isNotEmpty ? fullNameFromParts : null) ??
          _readString(json['displayName']) ??
          _readString(json['name']) ??
          _readString(json['username']) ??
          'Unknown User',
      profilePictureUrl: profilePicture,
    );
  }

  static Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  static String? _readString(dynamic value) {
    if (value == null) return null;
    final text = value.toString().trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return null;
    return text;
  }
}

class NotificationContent {
  final String id;
  final String type;
  final String? preview;
  final String? postId;
  final String? parentCommentId;
  final String? communityId;

  NotificationContent({
    required this.id,
    required this.type,
    this.preview,
    this.postId,
    this.parentCommentId,
    this.communityId,
  });

  factory NotificationContent.fromJson(Map<String, dynamic> json) {
    final nestedPost = _asMap(json['post']);
    final nestedComment = _asMap(json['comment']);
    final nestedMetadata = _asMap(json['metadata']);
    final nestedGroup = _asMap(json['group']);
    final nestedCommunity = _asMap(json['community']);
    final nestedOrganization = _asMap(json['organization']);

    return NotificationContent(
      id:
          _readString(json['id']) ??
          _readString(json['contentId']) ??
          _readString(json['_id']) ??
          '',
      type: _readString(json['type']) ?? '',
      preview: _readString(json['preview']),
      postId:
          _readString(json['postId']) ??
          _readString(json['post_id']) ??
          _readString(nestedPost?['id']) ??
          _readString(nestedComment?['postId']) ??
          _readString(nestedMetadata?['postId']) ??
          _readString(nestedMetadata?['post_id']),
      parentCommentId:
          _readString(json['parentCommentId']) ??
          _readString(json['parent_comment_id']) ??
          _readString(nestedComment?['parentCommentId']) ??
          _readString(nestedMetadata?['parentCommentId']) ??
          _readString(nestedMetadata?['parent_comment_id']),
      communityId:
          _readString(json['communityId']) ??
          _readString(json['community_id']) ??
          _readString(json['groupId']) ??
          _readString(json['group_id']) ??
          _readString(json['organizationId']) ??
          _readString(json['organization_id']) ??
          _readString(json['orgId']) ??
          _readString(json['org_id']) ??
          _readString(nestedMetadata?['communityId']) ??
          _readString(nestedMetadata?['community_id']) ??
          _readString(nestedMetadata?['groupId']) ??
          _readString(nestedMetadata?['group_id']) ??
          _readString(nestedMetadata?['organizationId']) ??
          _readString(nestedMetadata?['organization_id']) ??
          _readString(nestedMetadata?['orgId']) ??
          _readString(nestedMetadata?['org_id']) ??
          _readString(nestedGroup?['id']) ??
          _readString(nestedGroup?['groupId']) ??
          _readString(nestedCommunity?['id']) ??
          _readString(nestedCommunity?['communityId']) ??
          _readString(nestedOrganization?['id']) ??
          _readString(nestedOrganization?['organizationId']),
    );
  }

  static Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  static String? _readString(dynamic value) {
    if (value == null) return null;
    final text = value.toString().trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return null;
    return text;
  }
}

class NotificationReaction {
  final String id;
  final String name;
  final String? emoji;

  NotificationReaction({required this.id, required this.name, this.emoji});

  factory NotificationReaction.fromJson(Map<String, dynamic> json) {
    return NotificationReaction(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      emoji: json['emoji'],
    );
  }
}

class NotificationMetadata {
  final String? documentType;
  final String? route;

  const NotificationMetadata({this.documentType, this.route});

  factory NotificationMetadata.fromJson(Map<String, dynamic> json) {
    return NotificationMetadata(
      documentType: _readNotificationString(json['documentType']),
      route: _readNotificationString(json['route']),
    );
  }

  static String? _readNotificationString(dynamic value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty || text.toLowerCase() == 'null' ? null : text;
  }
}

class NotificationItem {
  final String id;
  final String type;
  final String message;
  final bool isRead;
  final String createdAt;
  final String relativeTime;
  final NotificationActor actor;
  final NotificationContent? content;
  final NotificationReaction? reaction;
  final NotificationMetadata? metadata;
  final int actorCount;
  final String displayText;

  NotificationItem({
    required this.id,
    required this.type,
    required this.message,
    required this.isRead,
    required this.createdAt,
    required this.relativeTime,
    required this.actor,
    this.content,
    this.reaction,
    this.metadata,
    this.actorCount = 1,
    this.displayText = '',
  });

  factory NotificationItem.fromJson(Map<String, dynamic> json) {
    return NotificationItem(
      id: json['id'] ?? '',
      type: json['type'] ?? '',
      message: json['message'] ?? '',
      isRead: json['isRead'] ?? false,
      createdAt: json['createdAt'] ?? '',
      relativeTime: json['relativeTime'] ?? '',
      actor: NotificationActor.fromJson(json['actor'] ?? {}),
      content:
          json['content'] != null
              ? NotificationContent.fromJson(json['content'])
              : null,
      reaction:
          json['reaction'] != null
              ? NotificationReaction.fromJson(json['reaction'])
              : null,
      metadata:
          _asMap(json['metadata']) == null
              ? null
              : NotificationMetadata.fromJson(_asMap(json['metadata'])!),
      actorCount: json['actorCount'] ?? 1,
      displayText: json['displayText'] ?? '',
    );
  }

  static Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }
}

class PaginatedNotificationsResponse {
  final List<NotificationItem> items;
  final int currentPage;
  final int pageSize;
  final int totalCount;
  final int totalPages;
  final bool hasPreviousPage;
  final bool hasNextPage;

  PaginatedNotificationsResponse({
    required this.items,
    required this.currentPage,
    required this.pageSize,
    required this.totalCount,
    required this.totalPages,
    required this.hasPreviousPage,
    required this.hasNextPage,
  });

  factory PaginatedNotificationsResponse.fromJson(Map<String, dynamic> json) {
    return PaginatedNotificationsResponse(
      items:
          (json['items'] as List?)
              ?.map((e) => NotificationItem.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      currentPage: json['currentPage'] ?? 1,
      pageSize: json['pageSize'] ?? 20,
      totalCount: json['totalCount'] ?? 0,
      totalPages: json['totalPages'] ?? 1,
      hasPreviousPage: json['hasPreviousPage'] ?? false,
      hasNextPage: json['hasNextPage'] ?? false,
    );
  }
}
