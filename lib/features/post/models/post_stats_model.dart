class PostStats {
  final int total;
  final int publicCount;
  final int privateCount;

  PostStats({required this.total, required this.publicCount, required this.privateCount});

  factory PostStats.fromJson(Map<String, dynamic> json) {
    return PostStats(
      total: json['total'] ?? 0,
      publicCount: json['publicCount'] ?? 0,
      privateCount: json['privateCount'] ?? 0,
    );
  }
}
