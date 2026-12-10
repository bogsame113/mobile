class ReportedContentVisibilityService {
  ReportedContentVisibilityService._();

  static final ReportedContentVisibilityService instance =
      ReportedContentVisibilityService._();

  final Map<String, Set<String>> _postIdsByUser = <String, Set<String>>{};
  final Map<String, Set<String>> _commentIdsByUser = <String, Set<String>>{};
  final Map<String, Map<String, int>> _commentCountAdjustmentsByUser =
      <String, Map<String, int>>{};
  final Map<String, Map<String, String?>> _commentParentsByUser =
      <String, Map<String, String?>>{};
  final Map<String, Map<String, int>> _commentRemovedCountsByUser =
      <String, Map<String, int>>{};

  bool isPostHidden(String userId, String postId) =>
      _isHidden(_postIdsByUser, userId, postId);

  bool isCommentHidden(String userId, String commentId) =>
      _isHidden(_commentIdsByUser, userId, commentId);

  void hidePost(String userId, String postId) =>
      _hide(_postIdsByUser, userId, postId);

  void hideComment(
    String userId,
    String commentId, {
    String? postId,
    String? parentCommentId,
    int removedCount = 1,
  }) {
    final normalizedUserId = userId.trim();
    final normalizedCommentId = commentId.trim();
    if (normalizedUserId.isEmpty || normalizedCommentId.isEmpty) return;

    final hiddenComments = _commentIdsByUser.putIfAbsent(
      normalizedUserId,
      () => <String>{},
    );
    if (!hiddenComments.add(normalizedCommentId)) return;

    final normalizedPostId = postId?.trim() ?? '';
    if (normalizedPostId.isEmpty || removedCount <= 0) return;
    final normalizedParentId = parentCommentId?.trim() ?? '';
    final parents = _commentParentsByUser.putIfAbsent(
      normalizedUserId,
      () => <String, String?>{},
    );
    final removedCounts = _commentRemovedCountsByUser.putIfAbsent(
      normalizedUserId,
      () => <String, int>{},
    );
    final adjustments = _commentCountAdjustmentsByUser.putIfAbsent(
      normalizedUserId,
      () => <String, int>{},
    );

    if (normalizedParentId.isNotEmpty &&
        hiddenComments.contains(normalizedParentId)) {
      parents[normalizedCommentId] = normalizedParentId;
      removedCounts[normalizedCommentId] = 0;
      return;
    }

    var overlap = 0;
    if (normalizedParentId.isEmpty) {
      for (final entry in parents.entries) {
        if (entry.value == normalizedCommentId) {
          overlap += removedCounts[entry.key] ?? 0;
        }
      }
    }
    parents[normalizedCommentId] =
        normalizedParentId.isEmpty ? null : normalizedParentId;
    removedCounts[normalizedCommentId] = removedCount;
    adjustments[normalizedPostId] =
        (adjustments[normalizedPostId] ?? 0) + removedCount - overlap;
  }

  int adjustedCommentCount(String userId, String postId, int count) {
    final adjustment =
        _commentCountAdjustmentsByUser[userId.trim()]?[postId.trim()] ?? 0;
    return (count - adjustment).clamp(0, count);
  }

  bool _isHidden(
    Map<String, Set<String>> idsByUser,
    String userId,
    String contentId,
  ) {
    final normalizedUserId = userId.trim();
    final normalizedContentId = contentId.trim();
    if (normalizedUserId.isEmpty || normalizedContentId.isEmpty) return false;
    return idsByUser[normalizedUserId]?.contains(normalizedContentId) ?? false;
  }

  void _hide(
    Map<String, Set<String>> idsByUser,
    String userId,
    String contentId,
  ) {
    final normalizedUserId = userId.trim();
    final normalizedContentId = contentId.trim();
    if (normalizedUserId.isEmpty || normalizedContentId.isEmpty) return;
    idsByUser
        .putIfAbsent(normalizedUserId, () => <String>{})
        .add(normalizedContentId);
  }
}
