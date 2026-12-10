import '../../post/models/post_model.dart';
import '../models/comment_model.dart';

/// Utility class for creating temporary comments.
///
/// This is the single source of truth for temporary comment creation.
/// The [CommentStatus] extension in comment_model.dart only provides
/// the [isTemporary] getter for checking if a comment is temporary.
class TempCommentUtility {
  TempCommentUtility._(); // Private constructor to prevent instantiation

  /// Create a temporary comment for optimistic UI updates.
  static Comment createTemporary({
    required String content,
    required String postId,
    String? parentCommentId,
    String? imageFileId,
    required Author author,
    List<MentionedUser>? mentionedUsers,
  }) {
    return Comment(
      id: 'temp-${DateTime.now().millisecondsSinceEpoch}',
      content: content,
      createdAt: DateTime.now(),
      postId: postId,
      parentCommentId: parentCommentId,
      author: author,
      imageFileId: imageFileId,
      mentionedUsers: mentionedUsers ?? const [],
    );
  }
}
