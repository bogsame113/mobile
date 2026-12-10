class ConnectionRequest {
  final String id;
  final String name;
  final String profilePic;
  final String userName;
  final String aboutMe;
  final int mutualConnections;
  final String timeAgo;
  final String? email;
  final String? userId;
  final DateTime? createdAt;

  ConnectionRequest({
    required this.id,
    required this.name,
    required this.profilePic,
    required this.userName,
    required this.aboutMe,
    required this.mutualConnections,
    required this.timeAgo,
    this.email,
    this.userId,
    this.createdAt,
  });

  factory ConnectionRequest.fromJson(Map<String, dynamic> json) {
    final sender = json['Sender'] as Map<String, dynamic>?;
    final senderProfile =
        (sender?['Profile'] ?? sender?['profile']) as Map<String, dynamic>?;
    final senderName =
        sender != null
            ? '${sender['FirstName'] ?? ''} ${sender['LastName'] ?? ''}'.trim()
            : json['name'] ?? json['username'] ?? 'Unknown User';

    // Handle profile picture from nested structure or direct property
    String profilePicture = '';
    if (sender != null &&
        sender['ProfilePic'] != null &&
        sender['ProfilePic'].toString().isNotEmpty) {
      profilePicture = sender['ProfilePic'].toString();
    } else if (sender != null &&
        sender['profilePic'] != null &&
        sender['profilePic'].toString().isNotEmpty) {
      profilePicture = sender['profilePic'].toString();
    } else if (json['profilePic'] != null &&
        json['profilePic'].toString().isNotEmpty) {
      profilePicture = json['profilePic'].toString();
    } else if (json['avatar'] != null && json['avatar'].toString().isNotEmpty) {
      profilePicture = json['avatar'].toString();
    } else if (json['profile_picture'] != null &&
        json['profile_picture'].toString().isNotEmpty) {
      profilePicture = json['profile_picture'].toString();
    }

    return ConnectionRequest(
      id: json['Id']?.toString() ?? json['id']?.toString() ?? '',
      name: senderName.isNotEmpty ? senderName : 'Unknown User',
      profilePic: profilePicture,
      userName: _readString(
        senderProfile?['UserName'] ??
            senderProfile?['userName'] ??
            sender?['UserName'] ??
            sender?['userName'] ??
            json['userName'] ??
            json['username'],
      ),
      aboutMe: _readString(
        senderProfile?['AboutMe'] ??
            senderProfile?['aboutMe'] ??
            sender?['AboutMe'] ??
            sender?['aboutMe'] ??
            json['aboutMe'],
      ),
      mutualConnections:
          json['mutualConnections'] ?? json['mutual_connections'] ?? 0,
      timeAgo:
          json['timeAgo'] ??
          json['time_ago'] ??
          _formatTimeAgo(json['CreatedAt'] ?? json['created_at']),
      email: sender?['Email'] ?? json['email'],
      userId: json['SenderId']?.toString() ?? json['user_id']?.toString(),
      createdAt:
          json['CreatedAt'] != null
              ? DateTime.tryParse(json['CreatedAt'])
              : json['created_at'] != null
              ? DateTime.tryParse(json['created_at'])
              : null,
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
}
