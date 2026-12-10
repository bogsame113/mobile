// Create a simple global singleton to track comments that should automatically show replies
// This needs to go in a separate file, e.g., 'lib/features/comment/utils/comment_storage.dart'

class CommentStorage {
  // Singleton instance
  static final CommentStorage _instance = CommentStorage._internal();
  factory CommentStorage() => _instance;
  CommentStorage._internal();

  // Set of comment IDs that should have their replies visible
  final Set<String> commentsWithVisibleReplies = {};

  // Add a comment ID to the set of comments that should show replies
  void setRepliesVisible(String commentId) {
    commentsWithVisibleReplies.add(commentId);
  }

  // Check if a comment should show replies
  bool shouldShowReplies(String commentId) {
    return commentsWithVisibleReplies.contains(commentId);
  }

  // Clear all stored state (useful when navigating away)
  void clear() {
    commentsWithVisibleReplies.clear();
  }
}
