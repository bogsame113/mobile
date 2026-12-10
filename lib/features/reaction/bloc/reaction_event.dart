import 'package:equatable/equatable.dart';

abstract class ReactionEvent extends Equatable {
  const ReactionEvent();

  @override
  List<Object?> get props => [];
}

class LoadAvailableReactionsEvent extends ReactionEvent {
  const LoadAvailableReactionsEvent();
}

class AddReactionToPostEvent extends ReactionEvent {
  final String postId;
  final String reactionId;

  const AddReactionToPostEvent({required this.postId, required this.reactionId});

  @override
  List<Object?> get props => [postId, reactionId];
}

class DeleteReactionFromPostEvent extends ReactionEvent {
  final String postId;

  const DeleteReactionFromPostEvent({required this.postId});

  @override
  List<Object> get props => [postId];
}

// New API event handlers so the current implementation can be preserved
class LoadNewAvailableReactionsEvent extends ReactionEvent {
  const LoadNewAvailableReactionsEvent();
}

class NewGetReactionSummaryEvent extends ReactionEvent {
  final String contentType;
  final String contentId;

  const NewGetReactionSummaryEvent({required this.contentType, required this.contentId});

  @override
  List<Object?> get props => [contentType, contentId];
}

class NewToggleReactionEvent extends ReactionEvent {
  final String contentType;
  final String contentId;
  final String reactionId;

  const NewToggleReactionEvent({
    required this.contentType,
    required this.contentId,
    required this.reactionId,
  });

  @override
  List<Object?> get props => [contentType, contentId, reactionId];
}
