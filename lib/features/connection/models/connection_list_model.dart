class BlockedByUser {
  final String id;
  final String firstName;
  final String lastName;
  final String email;
  final String? profilePic;

  BlockedByUser({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.email,
    this.profilePic,
  });

  factory BlockedByUser.fromJson(Map<String, dynamic> json) {
    return BlockedByUser(
      id: json['id'] ?? '',
      firstName: json['firstName'] ?? '',
      lastName: json['lastName'] ?? '',
      email: json['email'] ?? '',
      profilePic: json['profilePic'],
    );
  }

  String get fullName => '$firstName $lastName';
}

class Connection {
  final String connectionId;
  final String userId;
  final String firstName;
  final String lastName;
  final String email;
  final String profilePic;
  final String userName;
  final String aboutMe;
  final int mutualConnections;
  final String timeAgo;
  final bool isBlocked;
  final BlockedByUser? blockedBy;

  Connection({
    required this.connectionId,
    required this.userId,
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.profilePic,
    required this.userName,
    required this.aboutMe,
    required this.mutualConnections,
    required this.timeAgo,
    required this.isBlocked,
    this.blockedBy,
  });

  String get fullName => '$firstName $lastName';

  factory Connection.fromJson(Map<String, dynamic> json) {
    final connectedUser = json['connectedUser'] as Map<String, dynamic>? ?? {};
    final connectedProfile =
        connectedUser['profile'] as Map<String, dynamic>? ?? {};

    // Parse blockedBy field if present
    BlockedByUser? blockedBy;
    if (json['blockedBy'] != null &&
        json['blockedBy'] is Map<String, dynamic>) {
      blockedBy = BlockedByUser.fromJson(json['blockedBy']);
    }

    return Connection(
      connectionId: json['connectionId'] ?? '',
      userId: connectedUser['id'] ?? connectedUser['userId'] ?? '',
      firstName: connectedUser['firstName'] ?? '',
      lastName: connectedUser['lastName'] ?? '',
      email: connectedUser['email'] ?? '',
      profilePic: connectedUser['profilePic'] ?? '',
      userName: _readString(
        connectedProfile['userName'] ??
            connectedProfile['username'] ??
            connectedUser['userName'] ??
            connectedUser['username'] ??
            json['userName'] ??
            json['username'],
      ),
      aboutMe: _readString(
        connectedProfile['aboutMe'] ??
            connectedUser['aboutMe'] ??
            json['aboutMe'],
      ),
      mutualConnections:
          int.tryParse(json['mutualConnections']?.toString() ?? '0') ?? 0,
      timeAgo: json['timeAgo'] ?? _formatTimeAgo(json['createdAt']),
      isBlocked: json['isBlocked'] ?? false,
      blockedBy: blockedBy,
    );
  }

  static String _readString(dynamic value) {
    return value?.toString().trim() ?? '';
  }

  static String _formatTimeAgo(dynamic dateTime) {
    if (dateTime == null) return 'Unknown';

    try {
      final DateTime dt =
          dateTime is DateTime ? dateTime : DateTime.parse(dateTime.toString());
      final Duration difference = DateTime.now().difference(dt);

      if (difference.inMinutes < 1) {
        return 'Just now';
      } else if (difference.inMinutes < 60) {
        return '${difference.inMinutes}m ago';
      } else if (difference.inHours < 24) {
        return '${difference.inHours}h ago';
      } else if (difference.inDays < 7) {
        return '${difference.inDays}d ago';
      } else if (difference.inDays < 30) {
        return '${(difference.inDays / 7).floor()}w ago';
      } else {
        return '${(difference.inDays / 30).floor()}mo ago';
      }
    } catch (e) {
      return 'Unknown';
    }
  }

  /// Returns true if this user has blocked the current user
  bool get hasBlockedCurrentUser => blockedBy != null;

  /// Returns true if this connection should be hidden from the current user
  /// (either blocked by current user or current user is blocked by this user)
  bool get shouldBeHidden => isBlocked || hasBlockedCurrentUser;

  Map<String, dynamic> toJson() {
    return {
      'connectionId': connectionId,
      'connectedUser': {
        'id': userId,
        'firstName': firstName,
        'lastName': lastName,
        'email': email,
        'profilePic': profilePic,
        'userName': userName,
        'aboutMe': aboutMe,
      },
      'mutualConnections': mutualConnections,
      'timeAgo': timeAgo,
      'isBlocked': isBlocked,
      'blockedBy':
          blockedBy != null
              ? {
                'id': blockedBy!.id,
                'firstName': blockedBy!.firstName,
                'lastName': blockedBy!.lastName,
                'email': blockedBy!.email,
                'profilePic': blockedBy!.profilePic,
              }
              : null,
    };
  }
}

class ConnectionsResponse {
  final List<Connection> items;
  final int currentPage;
  final int pageSize;
  final int totalCount;
  final int totalPages;
  final bool hasPreviousPage;
  final bool hasNextPage;

  ConnectionsResponse({
    required this.items,
    required this.currentPage,
    required this.pageSize,
    required this.totalCount,
    required this.totalPages,
    required this.hasPreviousPage,
    required this.hasNextPage,
  });

  factory ConnectionsResponse.fromJson(Map<String, dynamic> json) {
    return ConnectionsResponse(
      items:
          (json['items'] as List? ?? [])
              .map((item) => Connection.fromJson(item))
              .toList(),
      currentPage: int.tryParse(json['currentPage']?.toString() ?? '1') ?? 1,
      pageSize: int.tryParse(json['pageSize']?.toString() ?? '10') ?? 10,
      totalCount: int.tryParse(json['totalCount']?.toString() ?? '0') ?? 0,
      totalPages: int.tryParse(json['totalPages']?.toString() ?? '0') ?? 0,
      hasPreviousPage: json['hasPreviousPage'] ?? false,
      hasNextPage: json['hasNextPage'] ?? false,
    );
  }
}
