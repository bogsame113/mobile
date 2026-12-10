class ConnectionStats {
  final String userId;
  final int connections;
  final int pendingRequests;
  final int userRequests;
  final int blockedUsers;

  ConnectionStats({
    required this.userId,
    required this.connections,
    required this.pendingRequests,
    required this.userRequests,
    required this.blockedUsers,
  });

  factory ConnectionStats.fromJson(Map<String, dynamic> json) {
    return ConnectionStats(
      userId: json['userId'] ?? '',
      connections: int.tryParse(json['connections']?.toString() ?? '0') ?? 0,
      pendingRequests: int.tryParse(json['pendingRequests']?.toString() ?? '0') ?? 0,
      userRequests: int.tryParse(json['userRequests']?.toString() ?? '0') ?? 0,
      blockedUsers: int.tryParse(json['blockedUsers']?.toString() ?? '0') ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'connections': connections,
      'pendingRequests': pendingRequests,
      'userRequests': userRequests,
      'blockedUsers': blockedUsers,
    };
  }
}
