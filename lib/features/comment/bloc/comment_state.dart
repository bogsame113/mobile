import 'package:equatable/equatable.dart';
import '../models/comment_model.dart';

abstract class CommentState extends Equatable {
  const CommentState();

  @override
  List<Object?> get props => [];
}

class CommentInitialState extends CommentState {}

class CommentLoadingState extends CommentState {}

class CommentLoadedState extends CommentState {
  final String postId;
  final List<Comment> comments;

  const CommentLoadedState({required this.postId, required this.comments});

  @override
  List<Object?> get props => [postId, comments];
}

class CommentSubmittingState extends CommentState {
  final String content;
  final String postId;
  final String? imageFileId;
  final String? parentCommentId;

  const CommentSubmittingState({
    required this.content,
    required this.postId,
    this.imageFileId,
    this.parentCommentId,
  });

  @override
  List<Object?> get props => [content, postId, imageFileId, parentCommentId];
}

class CommentSubmittedState extends CommentState {
  final Comment comment;

  const CommentSubmittedState({required this.comment});

  @override
  List<Object?> get props => [comment];
}

class TemporaryCommentAddedState extends CommentState {
  final Comment comment;

  const TemporaryCommentAddedState({required this.comment});

  @override
  List<Object?> get props => [comment];
}

class TemporaryReplyAddedState extends CommentState {
  final Comment reply;
  final String parentCommentId;

  const TemporaryReplyAddedState({required this.reply, required this.parentCommentId});

  @override
  List<Object?> get props => [reply, parentCommentId];
}

class CommentErrorState extends CommentState {
  final String message;

  const CommentErrorState({required this.message});

  @override
  List<Object?> get props => [message];
}

class ReplyLoadingState extends CommentState {
  final String commentId;

  const ReplyLoadingState({required this.commentId});

  @override
  List<Object?> get props => [commentId];
}

class ReplyLoadedState extends CommentState {
  final String commentId;
  final List<Comment> replies;

  const ReplyLoadedState({required this.commentId, required this.replies});

  @override
  List<Object?> get props => [commentId, replies];
}

class CommentDetailsLoadingState extends CommentState {
  final String commentId;

  const CommentDetailsLoadingState({required this.commentId});

  @override
  List<Object?> get props => [commentId];
}

class CommentDetailsLoadedState extends CommentState {
  final Comment comment;

  const CommentDetailsLoadedState({required this.comment});

  @override
  List<Object?> get props => [comment];
}

class CommentDeletedState extends CommentState {
  final String commentId;

  const CommentDeletedState({required this.commentId});

  @override
  List<Object?> get props => [commentId];
}

class PostCommentCountUpdatedState extends CommentState {
  final String postId;
  final int newCount;
  final String? userId;

  const PostCommentCountUpdatedState({
    required this.postId,
    required this.newCount,
    this.userId,
  });

  @override
  List<Object?> get props => [postId, newCount, userId];
}

// Granular update states for optimized rendering
class CommentInsertedState extends CommentState {
  final Comment comment;
  final int index;

  const CommentInsertedState({required this.comment, required this.index});

  @override
  List<Object?> get props => [comment, index];
}

class CommentReplacedState extends CommentState {
  final Comment comment;
  final int index;

  const CommentReplacedState({required this.comment, required this.index});

  @override
  List<Object?> get props => [comment, index];
}

class CommentRemovedState extends CommentState {
  final String commentId;
  final int index;

  const CommentRemovedState({required this.commentId, required this.index});

  @override
  List<Object?> get props => [commentId, index];
}

class CommentUpdatedState extends CommentState {
  final Comment comment;

  const CommentUpdatedState({required this.comment});

  @override
  List<Object?> get props => [comment];
}

class CommentUpdatingState extends CommentState {
  final String commentId;

  const CommentUpdatingState({required this.commentId});

  @override
  List<Object?> get props => [commentId];
}

class ReplyInsertedState extends CommentState {
  final Comment reply;
  final String parentCommentId;
  final int index;

  const ReplyInsertedState({
    required this.reply,
    required this.parentCommentId,
    required this.index,
  });

  @override
  List<Object?> get props => [reply, parentCommentId, index];
}

class ReplyReplacedState extends CommentState {
  final Comment reply;
  final String parentCommentId;
  final int index;

  const ReplyReplacedState({
    required this.reply,
    required this.parentCommentId,
    required this.index,
  });

  @override
  List<Object?> get props => [reply, parentCommentId, index];
}

class ReplyRemovedState extends CommentState {
  final String replyId;
  final String parentCommentId;
  final int index;

  const ReplyRemovedState({
    required this.replyId,
    required this.parentCommentId,
    required this.index,
  });

  @override
  List<Object?> get props => [replyId, parentCommentId, index];
}
