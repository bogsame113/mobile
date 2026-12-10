import 'package:equatable/equatable.dart';
import '../models/reaction_model.dart';

abstract class ReactionState extends Equatable {
  const ReactionState();

  @override
  List<Object?> get props => [];
}

class ReactionInitialState extends ReactionState {}

class ReactionsLoadingState extends ReactionState {}

class ReactionsLoadedState extends ReactionState {
  final List<Reaction> reactions;

  const ReactionsLoadedState({required this.reactions});

  @override
  List<Object?> get props => [reactions];
}

class ReactionsErrorState extends ReactionState {
  final String message;

  const ReactionsErrorState({required this.message});

  @override
  List<Object?> get props => [message];
}

class ReactionSubmittingState extends ReactionState {}

class ReactionSubmittedState extends ReactionState {
  final String postId;
  final String reactionId;

  const ReactionSubmittedState({required this.postId, required this.reactionId});

  @override
  List<Object?> get props => [postId, reactionId];
}

class ReactionDeletedState extends ReactionState {
  final String postId;

  const ReactionDeletedState({required this.postId});

  @override
  List<Object?> get props => [postId];
}

// New API states
class NewReactionSummaryLoadedState extends ReactionState {
  final String contentId;
  final Map<String, dynamic> summary;

  const NewReactionSummaryLoadedState({required this.contentId, required this.summary});

  @override
  List<Object?> get props => [contentId, summary];
}

class NewReactionToggledState extends ReactionState {
  final String contentId;
  final Map<String, dynamic> result;

  const NewReactionToggledState({required this.contentId, required this.result});

  /// The viewer's reaction on the content once the toggle succeeded, read from
  /// the server's answer: {action: added | updated | removed, reaction:
  /// {reaction_id: ...} | null}. A bare reaction_id is read too. A record with
  /// a null id means the reaction was removed; null means the answer does not
  /// say.
  ({String? id})? get viewerReaction {
    if (result.containsKey('reaction_id')) {
      return (id: result['reaction_id']?.toString());
    }
    if (result['action'] == 'removed') return (id: null);
    final reaction = result['reaction'];
    final id = reaction is Map ? reaction['reaction_id']?.toString() : null;
    return id == null ? null : (id: id);
  }

  @override
  List<Object?> get props => [contentId, result];
}

// New API event handlers so the current implementation can be preserved
class NewReactionSummaryLoadingState extends ReactionState {
  final String contentId;

  const NewReactionSummaryLoadingState({required this.contentId});

  @override
  List<Object?> get props => [contentId];
}

class NewReactionSummaryErrorState extends ReactionState {
  final String contentId;
  final String message;

  const NewReactionSummaryErrorState({required this.contentId, required this.message});

  @override
  List<Object?> get props => [contentId, message];
}

class NewReactionTogglingState extends ReactionState {
  final String contentId;
  final String reactionId;

  const NewReactionTogglingState({required this.contentId, required this.reactionId});

  @override
  List<Object?> get props => [contentId, reactionId];
}

class NewReactionToggleErrorState extends ReactionState {
  final String contentId;
  final String message;

  const NewReactionToggleErrorState({required this.contentId, required this.message});

  @override
  List<Object?> get props => [contentId, message];
}
