import 'package:equatable/equatable.dart';
import '../models/comment_model.dart';

abstract class CommentEvent extends Equatable {
  const CommentEvent();

  @override
  List<Object?> get props => [];
}

class LoadPostCommentsEvent extends CommentEvent {
  final String postId;

  const LoadPostCommentsEvent({required this.postId});

  @override
  List<Object?> get props => [postId];
}

class AddCommentEvent extends CommentEvent {
  final String postId;
  final String content;
  final String? imageFileId;
  final List<String>? mentionedUserIds;

  const AddCommentEvent({
    required this.postId,
    required this.content,
    this.imageFileId,
    this.mentionedUserIds,
  });

  @override
  List<Object?> get props => [postId, content, imageFileId, mentionedUserIds];
}

class AddReplyEvent extends CommentEvent {
  final String postId;
  final String parentCommentId;
  final String content;
  final List<String>? mentionedUserIds;

  const AddReplyEvent({
    required this.postId,
    required this.parentCommentId,
    required this.content,
    this.mentionedUserIds,
  });

  @override
  List<Object?> get props => [
    postId,
    parentCommentId,
    content,
    mentionedUserIds,
  ];
}

class AddTemporaryCommentEvent extends CommentEvent {
  final Comment comment;

  const AddTemporaryCommentEvent({required this.comment});

  @override
  List<Object?> get props => [comment];
}

class AddTemporaryReplyEvent extends CommentEvent {
  final Comment reply;
  final String parentCommentId;

  const AddTemporaryReplyEvent({
    required this.reply,
    required this.parentCommentId,
  });

  @override
  List<Object?> get props => [reply, parentCommentId];
}

class LoadCommentRepliesEvent extends CommentEvent {
  final String commentId;

  const LoadCommentRepliesEvent({required this.commentId});

  @override
  List<Object?> get props => [commentId];
}

class LoadCommentDetailsEvent extends CommentEvent {
  final String commentId;

  const LoadCommentDetailsEvent({required this.commentId});

  @override
  List<Object?> get props => [commentId];
}

class DeleteCommentEvent extends CommentEvent {
  final String postId;
  final String commentId;

  const DeleteCommentEvent({required this.postId, required this.commentId});

  @override
  List<Object?> get props => [postId, commentId];
}

class HideReportedCommentEvent extends CommentEvent {
  final String userId;
  final String postId;
  final String commentId;
  final String? parentCommentId;
  final int removedCount;

  const HideReportedCommentEvent({
    required this.userId,
    required this.postId,
    required this.commentId,
    this.parentCommentId,
    this.removedCount = 1,
  });

  @override
  List<Object?> get props => [
    userId,
    postId,
    commentId,
    parentCommentId,
    removedCount,
  ];
}

class UpdateCommentEvent extends CommentEvent {
  final String commentId;
  final String postId;
  final String? content;
  final String? parentCommentId;
  final String? imageFileId;
  final List<String>? mentionedUserIds;

  const UpdateCommentEvent({
    required this.commentId,
    required this.postId,
    this.content,
    this.parentCommentId,
    this.imageFileId,
    this.mentionedUserIds,
  });

  @override
  List<Object?> get props => [
    commentId,
    postId,
    content,
    parentCommentId,
    imageFileId,
    mentionedUserIds,
  ];
}
