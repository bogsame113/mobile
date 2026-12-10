class PostSaveState {
  final String postId;
  final bool isSaved;

  const PostSaveState({required this.postId, required this.isSaved});

  factory PostSaveState.fromJson(Map<String, dynamic> json) {
    return PostSaveState(
      postId: (json['postId'] ?? json['post_id'] ?? '').toString(),
      isSaved: json['isSaved'] == true,
    );
  }
}

class PostPinState {
  final String postId;
  final bool isPinned;
  final DateTime? pinnedAt;

  const PostPinState({
    required this.postId,
    required this.isPinned,
    this.pinnedAt,
  });

  factory PostPinState.fromJson(Map<String, dynamic> json) {
    return PostPinState(
      postId: (json['postId'] ?? json['post_id'] ?? json['PostId'] ?? '')
          .toString(),
      isPinned: _readBool(
        json['isPinned'] ?? json['is_pinned'] ?? json['IsPinned'],
      ),
      pinnedAt: _readDateTime(
        json['pinnedAt'] ?? json['pinned_at'] ?? json['PinnedAt'],
      ),
    );
  }
}

bool _readBool(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value != 0;

  final normalized = value?.toString().trim().toLowerCase();
  if (normalized == null || normalized.isEmpty) return false;

  return normalized == 'true' || normalized == '1' || normalized == 'yes';
}

class PostShareAnalytics {
  final String postId;
  final int totalShareActions;
  final int feedReposts;
  final int copyLinks;
  final int directMessages;
  final int groupShares;
  final int externalShares;
  final int uniqueSharers;
  final DateTime? lastSharedAt;

  const PostShareAnalytics({
    required this.postId,
    required this.totalShareActions,
    required this.feedReposts,
    required this.copyLinks,
    required this.directMessages,
    required this.groupShares,
    required this.externalShares,
    required this.uniqueSharers,
    this.lastSharedAt,
  });

  factory PostShareAnalytics.fromJson(Map<String, dynamic> json) {
    return PostShareAnalytics(
      postId: (json['postId'] ?? '').toString(),
      totalShareActions: _readInt(json['totalShareActions']),
      feedReposts: _readInt(json['feedReposts']),
      copyLinks: _readInt(json['copyLinks']),
      directMessages: _readInt(json['directMessages']),
      groupShares: _readInt(json['groupShares']),
      externalShares: _readInt(json['externalShares']),
      uniqueSharers: _readInt(json['uniqueSharers']),
      lastSharedAt: _readDateTime(json['lastSharedAt']),
    );
  }
}

class PostWatchProgress {
  final String postId;
  final String? mediaFileId;
  final double positionSeconds;
  final double durationSeconds;
  final double progressPercent;
  final bool completed;
  final DateTime? lastWatchedAt;
  final bool viewRegistered;
  final int viewCount;

  const PostWatchProgress({
    required this.postId,
    this.mediaFileId,
    required this.positionSeconds,
    required this.durationSeconds,
    required this.progressPercent,
    required this.completed,
    this.lastWatchedAt,
    this.viewRegistered = false,
    this.viewCount = 0,
  });

  factory PostWatchProgress.fromJson(Map<String, dynamic> json) {
    return PostWatchProgress(
      postId: (json['postId'] ?? json['post_id'] ?? '').toString(),
      mediaFileId: _readString(json['mediaFileId'] ?? json['media_file_id']),
      positionSeconds: _readDouble(json['positionSeconds']),
      durationSeconds: _readDouble(json['durationSeconds']),
      progressPercent: _readDouble(json['progressPercent']),
      completed: json['completed'] == true,
      lastWatchedAt: _readDateTime(json['lastWatchedAt']),
      viewRegistered: json['viewRegistered'] == true,
      viewCount: _readInt(json['viewCount']),
    );
  }
}

int _readInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

double _readDouble(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0.0;
}

String? _readString(dynamic value) {
  final normalized = value?.toString().trim();
  if (normalized == null || normalized.isEmpty) return null;
  return normalized;
}

DateTime? _readDateTime(dynamic value) {
  final normalized = value?.toString().trim();
  if (normalized == null || normalized.isEmpty) return null;
  return DateTime.tryParse(normalized);
}
