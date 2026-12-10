import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import '../repositories/comment_repository.dart';
import 'comment_event.dart';
import 'comment_state.dart';
import '../models/comment_model.dart';
import '../../../core/services/reported_content_visibility_service.dart';
import '../../post/widgets/post_card_overrides.dart';

class CommentBloc extends Bloc<CommentEvent, CommentState> {
  final CommentRepository _commentRepository;
  List<Comment> _comments = [];
  final Map<String, List<Comment>> _commentsByPostId =
      <String, List<Comment>>{};
  final Map<String, List<Comment>> _commentReplies = {};

  CommentBloc({CommentRepository? commentRepository})
    : _commentRepository =
          commentRepository ?? GetIt.instance<CommentRepository>(),
      super(CommentInitialState()) {
    on<LoadPostCommentsEvent>(_onLoadComments);
    on<AddCommentEvent>(_onAddComment);
    on<AddReplyEvent>(_onAddReply);
    on<LoadCommentRepliesEvent>(_onLoadReplies);
    on<LoadCommentDetailsEvent>(_onLoadCommentDetails);
    on<AddTemporaryCommentEvent>(_onAddTemporaryComment);
    on<AddTemporaryReplyEvent>(_onAddTemporaryReply);
    on<DeleteCommentEvent>(_onDeleteComment);
    on<HideReportedCommentEvent>(_onHideReportedComment);
    on<UpdateCommentEvent>(_onUpdateComment);
  }

  Future<void> _onLoadComments(
    LoadPostCommentsEvent event,
    Emitter<CommentState> emit,
  ) async {
    emit(CommentLoadingState());
    try {
      final loaded = await _commentRepository.getPostComments(event.postId);
      // The server sends the newest first. Comments read oldest to newest, so a
      // new comment goes to the bottom of the list, where it was written.
      final comments = _oldestFirst(loaded);
      _comments = comments;
      _commentsByPostId[event.postId] = List<Comment>.of(comments);

      // Comments processed

      emit(CommentLoadedState(postId: event.postId, comments: comments));
    } catch (e) {
      emit(CommentErrorState(message: e.toString()));
    }
  }

  void _onAddTemporaryComment(
    AddTemporaryCommentEvent event,
    Emitter<CommentState> emit,
  ) {
    // DISABLED: Temporary comments cause flickering issues
    // Just wait for the real comment from the server
  }

  void _onAddTemporaryReply(
    AddTemporaryReplyEvent event,
    Emitter<CommentState> emit,
  ) {
    // DISABLED: Temporary replies cause flickering issues
    // Just wait for the real reply from the server
  }

  Future<void> _onAddComment(
    AddCommentEvent event,
    Emitter<CommentState> emit,
  ) async {
    final generation = PostCardOverrides.generation;
    _activatePost(event.postId);
    emit(
      CommentSubmittingState(
        content: event.content,
        postId: event.postId,
        imageFileId: event.imageFileId,
      ),
    );
    try {
      final comment = await _commentRepository.addComment(
        postId: event.postId,
        content: event.content,
        imageFileId: event.imageFileId,
        mentionedUserIds: event.mentionedUserIds,
      );
      _activatePost(event.postId);

      // Add the new comment to the list (no temporary comment logic)
      _comments = [..._comments, comment];
      _commentsByPostId[event.postId] = List<Comment>.of(_comments);

      // Total comment count including replies
      _emitCommentCount(emit, event.postId, generation: generation);
      emit(CommentSubmittedState(comment: comment));
      emit(CommentInsertedState(comment: comment, index: _comments.length - 1));

      // Emit updated comments list (same as delete pattern)
      emit(CommentLoadedState(postId: event.postId, comments: _comments));
    } catch (e) {
      emit(CommentErrorState(message: e.toString()));
    }
  }

  Future<void> _onAddReply(
    AddReplyEvent event,
    Emitter<CommentState> emit,
  ) async {
    final generation = PostCardOverrides.generation;
    _activatePost(event.postId);
    emit(
      CommentSubmittingState(
        content: event.content,
        postId: event.postId,
        parentCommentId: event.parentCommentId,
      ),
    );
    try {
      final reply = await _commentRepository.addComment(
        postId: event.postId,
        content: event.content,
        parentCommentId: event.parentCommentId,
        mentionedUserIds: event.mentionedUserIds,
      );

      // First emit the CommentSubmittedState with the new reply
      emit(CommentSubmittedState(comment: reply));

      // Add a small delay to ensure the backend has processed the reply
      // This helps with potential race conditions in the backend
      await Future.delayed(const Duration(milliseconds: 300));

      // Then load the updated comment details to get all replies
      final commentDetails = await _commentRepository.getCommentDetails(
        event.parentCommentId,
      );
      _activatePost(event.postId);

      _commentReplies[event.parentCommentId] = commentDetails.replies;
      _upsertTopLevelComment(commentDetails);

      // Emit count update state for replies (top-level comments + all replies)
      _emitCommentCount(emit, event.postId, generation: generation);

      // New reply insertion - emit with animation
      emit(
        ReplyInsertedState(
          reply: reply,
          parentCommentId: event.parentCommentId,
          index: 0,
        ),
      );

      // Emit updated parent comment state
      emit(CommentUpdatedState(comment: commentDetails));

      // Emit the updated comment details
      emit(CommentDetailsLoadedState(comment: commentDetails));

      // Emit updated comments list (same as delete pattern)
      emit(CommentLoadedState(postId: event.postId, comments: _comments));
    } catch (e) {
      emit(CommentErrorState(message: e.toString()));
    }
  }

  /// Calculates total comment count including top-level comments and all replies
  int _calculateTotalCommentCount(String postId) {
    final comments = _commentsByPostId[postId] ?? _comments;
    final topLevelComments = comments.length;
    final allReplies = comments.fold<int>(
      0,
      (sum, comment) => sum + comment.replyCount,
    );
    final rawCount = topLevelComments + allReplies;
    return rawCount;
  }

  /// Emits the new comment count of [postId] and keeps it in
  /// [PostCardOverrides] too, so a card of the post that is not mounted now
  /// shows it when it is. What is kept is the count as the server has it, the
  /// comments the viewer hid included: each card takes off its own viewer's.
  /// [userId], when given, is the viewer whose hidden comments the emitted
  /// count leaves out. [generation] is [PostCardOverrides.generation] from
  /// before the request this follows, so a session that ended meanwhile does
  /// not get the count.
  void _emitCommentCount(
    Emitter<CommentState> emit,
    String postId, {
    String? userId,
    int? generation,
  }) {
    final totalCount = _calculateTotalCommentCount(postId);
    PostCardOverrides.setCommentsCount(
      postId,
      totalCount,
      generation: generation,
    );
    emit(
      PostCommentCountUpdatedState(
        postId: postId,
        newCount:
            userId == null
                ? totalCount
                : ReportedContentVisibilityService.instance
                    .adjustedCommentCount(userId, postId, totalCount),
        userId: userId,
      ),
    );
  }

  void _onHideReportedComment(
    HideReportedCommentEvent event,
    Emitter<CommentState> emit,
  ) {
    ReportedContentVisibilityService.instance.hideComment(
      event.userId,
      event.commentId,
      postId: event.postId,
      parentCommentId: event.parentCommentId,
      removedCount: event.removedCount,
    );
    _emitCommentCount(emit, event.postId, userId: event.userId);
  }

  Future<void> _onLoadReplies(
    LoadCommentRepliesEvent event,
    Emitter<CommentState> emit,
  ) async {
    emit(ReplyLoadingState(commentId: event.commentId));
    try {
      final replies = await _commentRepository.getCommentReplies(
        event.commentId,
      );

      // Store replies in the local map
      _commentReplies[event.commentId] = replies;

      emit(ReplyLoadedState(commentId: event.commentId, replies: replies));
    } catch (e) {
      emit(CommentErrorState(message: e.toString()));
    }
  }

  Future<void> _onLoadCommentDetails(
    LoadCommentDetailsEvent event,
    Emitter<CommentState> emit,
  ) async {
    emit(CommentDetailsLoadingState(commentId: event.commentId));
    try {
      final commentDetails = await _commentRepository.getCommentDetails(
        event.commentId,
      );
      _activatePost(commentDetails.postId);

      if (commentDetails.replies.isNotEmpty) {
        // Store replies in the local map
        _commentReplies[event.commentId] = commentDetails.replies;
      } else {}

      // Update the comment in the local list
      _upsertTopLevelComment(commentDetails);

      // Always emit CommentDetailsLoadedState
      emit(CommentDetailsLoadedState(comment: commentDetails));
      emit(
        CommentLoadedState(postId: commentDetails.postId, comments: _comments),
      );
    } catch (e) {
      emit(CommentErrorState(message: e.toString()));
    }
  }

  void _onDeleteComment(
    DeleteCommentEvent event,
    Emitter<CommentState> emit,
  ) async {
    final generation = PostCardOverrides.generation;
    _activatePost(event.postId);
    try {
      // Find the comment to check if it's a reply
      String? parentCommentId;
      int replyIndex = -1;

      // First, check if it's a top-level comment
      var topLevelIndex = _comments.indexWhere((c) => c.id == event.commentId);

      if (topLevelIndex < 0) {
        // It's a reply - search within comment replies
        for (var comment in _comments) {
          replyIndex = comment.replies.indexWhere(
            (r) => r.id == event.commentId,
          );
          if (replyIndex >= 0) {
            parentCommentId = comment.id;
            break;
          }
        }
      }

      // Delete the comment from the backend
      await _commentRepository.deleteComment(event.commentId);
      _activatePost(event.postId);
      parentCommentId = null;
      replyIndex = -1;
      topLevelIndex = _comments.indexWhere((c) => c.id == event.commentId);
      if (topLevelIndex < 0) {
        for (final comment in _comments) {
          replyIndex = comment.replies.indexWhere(
            (reply) => reply.id == event.commentId,
          );
          if (replyIndex >= 0) {
            parentCommentId = comment.id;
            break;
          }
        }
      }

      // Handle reply deletion
      if (parentCommentId != null) {
        // It's a reply - update parent comment
        final parentIndex = _comments.indexWhere(
          (c) => c.id == parentCommentId,
        );
        if (parentIndex >= 0) {
          final parentComment = _comments[parentIndex];
          final updatedReplies =
              parentComment.replies
                  .where((r) => r.id != event.commentId)
                  .toList();

          _comments[parentIndex] = parentComment.copyWith(
            replies: updatedReplies,
            replyCount: parentComment.replyCount - 1,
          );
          _commentsByPostId[event.postId] = List<Comment>.of(_comments);

          // Emit updated comment count state (including replies)
          _emitCommentCount(emit, event.postId, generation: generation);

          // Emit deletion state for immediate feedback
          emit(CommentDeletedState(commentId: event.commentId));

          // Emit granular reply removal state
          emit(
            ReplyRemovedState(
              replyId: event.commentId,
              parentCommentId: parentCommentId,
              index: replyIndex,
            ),
          );

          // Emit updated parent comment
          emit(CommentUpdatedState(comment: _comments[parentIndex]));
        }
      } else {
        // It's a top-level comment
        _comments = _comments.where((c) => c.id != event.commentId).toList();
        _commentsByPostId[event.postId] = List<Comment>.of(_comments);

        // Emit updated comment count state (including replies)
        _emitCommentCount(emit, event.postId, generation: generation);

        // Emit deletion state for immediate feedback
        emit(CommentDeletedState(commentId: event.commentId));

        // Emit granular removal state with index
        if (topLevelIndex >= 0) {
          emit(
            CommentRemovedState(
              commentId: event.commentId,
              index: topLevelIndex,
            ),
          );
        }
      }

      // Emit updated comments list
      emit(CommentLoadedState(postId: event.postId, comments: _comments));
    } catch (e) {
      emit(CommentErrorState(message: e.toString()));
    }
  }

  Future<void> _onUpdateComment(
    UpdateCommentEvent event,
    Emitter<CommentState> emit,
  ) async {
    _activatePost(event.postId);
    emit(CommentUpdatingState(commentId: event.commentId));

    try {
      final updatedComment = await _commentRepository.updateComment(
        commentId: event.commentId,
        postId: event.postId,
        content: event.content,
        parentCommentId: event.parentCommentId,
        imageFileId: event.imageFileId,
        mentionedUserIds: event.mentionedUserIds,
      );
      _activatePost(event.postId);

      final existingComment = _findCachedComment(
        event.commentId,
        event.parentCommentId,
      );
      final mergedComment = _mergeCommentDetails(
        updatedComment,
        existingComment,
      );

      // Determine if we need to refresh mention metadata (API may omit mentionedUsers in update response)
      final requestedMentionIds = event.mentionedUserIds;
      final mergedMentionIds =
          mergedComment.mentionedUsers.map((u) => u.id).toList();

      Comment finalComment = mergedComment;
      final needsMentionRefresh =
          requestedMentionIds != null &&
          !_listsContainSameElements(mergedMentionIds, requestedMentionIds);

      if (needsMentionRefresh) {
        try {
          final detailedComment = await _commentRepository.getCommentDetails(
            event.commentId,
          );
          finalComment = _mergeCommentDetails(detailedComment, mergedComment);
        } catch (_) {
          // Ignore detail fetch errors; fall back to mergedComment
        }
      }

      _activatePost(event.postId);

      // Find and update the comment in the local list
      if (event.parentCommentId != null) {
        // It's a reply - find and update within parent comment's replies
        final parentIndex = _comments.indexWhere(
          (c) => c.id == event.parentCommentId,
        );
        if (parentIndex >= 0) {
          final parentComment = _comments[parentIndex];
          final replyIndex = parentComment.replies.indexWhere(
            (r) => r.id == event.commentId,
          );
          if (replyIndex >= 0) {
            final updatedReplies = List<Comment>.from(parentComment.replies);
            updatedReplies[replyIndex] = finalComment;
            _comments[parentIndex] = parentComment.copyWith(
              replies: updatedReplies,
            );
          }
        }
      } else {
        // It's a top-level comment
        final commentIndex = _comments.indexWhere(
          (c) => c.id == event.commentId,
        );
        if (commentIndex >= 0) {
          _comments[commentIndex] = finalComment;
          _commentsByPostId[event.postId] = List<Comment>.of(_comments);
        }
      }

      // Emit success states
      emit(CommentUpdatedState(comment: finalComment));
      emit(CommentLoadedState(postId: event.postId, comments: _comments));
    } catch (e) {
      emit(CommentErrorState(message: e.toString()));
    }
  }

  Comment? _findCachedComment(String commentId, String? parentCommentId) {
    if (parentCommentId != null) {
      final parentIndex = _comments.indexWhere((c) => c.id == parentCommentId);
      if (parentIndex >= 0) {
        final parentComment = _comments[parentIndex];
        final replyIndex = parentComment.replies.indexWhere(
          (r) => r.id == commentId,
        );
        if (replyIndex >= 0) {
          return parentComment.replies[replyIndex];
        }
      }
      return null;
    }

    final commentIndex = _comments.indexWhere((c) => c.id == commentId);
    if (commentIndex >= 0) {
      return _comments[commentIndex];
    }
    return null;
  }

  void _activatePost(String postId) {
    final cachedComments = _commentsByPostId[postId];
    if (cachedComments != null) {
      _comments = List<Comment>.of(cachedComments);
    }
  }

  void _upsertTopLevelComment(Comment comment) {
    final commentIndex = _comments.indexWhere((c) => c.id == comment.id);
    if (commentIndex >= 0) {
      _comments[commentIndex] = comment;
      _commentsByPostId[comment.postId] = List<Comment>.of(_comments);
      return;
    }

    _comments = [..._comments, comment];
    _commentsByPostId[comment.postId] = List<Comment>.of(_comments);
  }

  /// A copy ordered by time, oldest first (equal times: the reverse of the
  /// server's newest-first order).
  List<Comment> _oldestFirst(List<Comment> comments) {
    final indexed = comments.asMap().entries.toList();
    indexed.sort((a, b) {
      final byTime = a.value.createdAt.compareTo(b.value.createdAt);
      return byTime != 0 ? byTime : b.key.compareTo(a.key);
    });
    return [for (final entry in indexed) entry.value];
  }

  Comment _mergeCommentDetails(
    Comment updatedComment,
    Comment? existingComment,
  ) {
    if (existingComment == null) {
      return updatedComment;
    }

    Comment mergedComment = updatedComment;

    final updatedAuthor = updatedComment.author;
    final hasValidAuthor =
        updatedAuthor.id.isNotEmpty &&
        (updatedAuthor.firstName.isNotEmpty ||
            updatedAuthor.lastName.isNotEmpty);
    final shouldPreserveAuthor = !hasValidAuthor;

    if (shouldPreserveAuthor) {
      mergedComment = mergedComment.copyWith(author: existingComment.author);
    }

    final shouldPreserveReplies =
        existingComment.replies.isNotEmpty && updatedComment.replies.isEmpty;
    if (shouldPreserveReplies) {
      mergedComment = mergedComment.copyWith(
        replies: existingComment.replies,
        replyCount: existingComment.replyCount,
      );
    }

    // Preserve mentionedUsers if API response doesn't include them but existing comment has them
    final shouldPreserveMentions =
        existingComment.mentionedUsers.isNotEmpty &&
        updatedComment.mentionedUsers.isEmpty;
    if (shouldPreserveMentions) {
      mergedComment = mergedComment.copyWith(
        mentionedUsers: existingComment.mentionedUsers,
      );
    }

    return mergedComment;
  }

  bool _listsContainSameElements(List<String> first, List<String> second) {
    if (first.length != second.length) return false;
    final setA = first.toSet();
    final setB = second.toSet();
    if (setA.length != setB.length) return false;
    for (final id in setA) {
      if (!setB.contains(id)) {
        return false;
      }
    }
    return true;
  }
}
