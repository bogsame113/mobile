import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import '../models/reaction_model.dart';
import '../../post/widgets/post_card_overrides.dart';
import '../repositories/reaction_repository.dart';
import 'reaction_event.dart';
import 'reaction_state.dart';

class ReactionBloc extends Bloc<ReactionEvent, ReactionState> {
  final ReactionRepository _reactionRepository;
  bool _isLoadingReactions = false;

  /// The catalog of reactions hardly ever changes, yet every post card and
  /// reaction button asks for it when it is built. One copy younger than
  /// [availableReactionsTtl] answers all of them.
  static const Duration availableReactionsTtl = Duration(minutes: 30);
  final DateTime Function() _now;
  List<Reaction>? _availableReactions;
  DateTime? _availableReactionsAt;

  ReactionBloc({ReactionRepository? reactionRepository, DateTime Function()? now})
    : _now = now ?? DateTime.now,
      _reactionRepository = reactionRepository ?? GetIt.instance<ReactionRepository>(),
      super(ReactionInitialState()) {
    on<LoadAvailableReactionsEvent>(_onLoadAvailableReactions);
    on<AddReactionToPostEvent>(_onAddReactionToPost);
    on<DeleteReactionFromPostEvent>(_onDeleteReactionFromPost);

    // New API event handlers
    on<LoadNewAvailableReactionsEvent>(_onLoadNewAvailableReactions);
    on<NewGetReactionSummaryEvent>(_onNewGetReactionSummary);
    on<NewToggleReactionEvent>(_onNewToggleReaction);
  }

  String _readableErrorMessage(Object error, {required String fallback}) {
    final message = error.toString().replaceFirst('Exception: ', '').trim();
    return message.isNotEmpty ? message : fallback;
  }

  Future<void> _onLoadAvailableReactions(
    LoadAvailableReactionsEvent event,
    Emitter<ReactionState> emit,
  ) async {
    // Prevent multiple simultaneous loading requests
    if (_isLoadingReactions) {
      return;
    }

    _isLoadingReactions = true;
    emit(ReactionsLoadingState());

    try {
      final reactions = await _reactionRepository.getAllAvailableReactions();

      if (reactions.isEmpty) {
        emit(const ReactionsErrorState(message: 'No reactions available'));
      } else {
        emit(ReactionsLoadedState(reactions: reactions));
      }
    } catch (e) {
      emit(
        ReactionsErrorState(
          message: _readableErrorMessage(
            e,
            fallback: 'Unable to load reactions.',
          ),
        ),
      );
    } finally {
      _isLoadingReactions = false;
    }
  }

  Future<void> _onAddReactionToPost(
    AddReactionToPostEvent event,
    Emitter<ReactionState> emit,
  ) async {
    // Preserve current state to restore after operation
    final currentState = state;
    emit(ReactionSubmittingState());

    try {
      await _reactionRepository.addReactionToPost(event.postId, event.reactionId);

      emit(ReactionSubmittedState(postId: event.postId, reactionId: event.reactionId));

      // Reload available reactions to get updated counts
      add(const LoadAvailableReactionsEvent());
    } catch (e) {
      emit(
        ReactionsErrorState(
          message: _readableErrorMessage(
            e,
            fallback: 'Unable to add reaction.',
          ),
        ),
      );

      // After a short delay, restore previous state
      await Future.delayed(const Duration(seconds: 2));
      emit(currentState);
    }
  }

  Future<void> _onDeleteReactionFromPost(
    DeleteReactionFromPostEvent event,
    Emitter<ReactionState> emit,
  ) async {
    // Preserve current state to restore after operation
    final currentState = state;
    emit(ReactionSubmittingState());

    try {
      await _reactionRepository.deleteReactionFromPost(event.postId);

      emit(ReactionDeletedState(postId: event.postId));

      // Reload available reactions to get updated counts
      add(const LoadAvailableReactionsEvent());
    } catch (e) {
      emit(
        ReactionsErrorState(
          message: _readableErrorMessage(
            e,
            fallback: 'Unable to remove reaction.',
          ),
        ),
      );

      // After a short delay, restore previous state
      await Future.delayed(const Duration(seconds: 2));
      emit(currentState);
    }
  }

  // New API event handlers so the current implementation can be preserved
  Future<void> _onNewGetReactionSummary(
    NewGetReactionSummaryEvent event,
    Emitter<ReactionState> emit,
  ) async {
    emit(NewReactionSummaryLoadingState(contentId: event.contentId));

    try {
      final summary = await _reactionRepository.getReactionSummary(
        event.contentType,
        event.contentId,
      );

      emit(NewReactionSummaryLoadedState(contentId: event.contentId, summary: summary));
    } catch (e) {
      emit(
        NewReactionSummaryErrorState(
          contentId: event.contentId,
          message: _readableErrorMessage(
            e,
            fallback: 'Unable to load reaction summary.',
          ),
        ),
      );
    }
  }

  Future<void> _onNewToggleReaction(
    NewToggleReactionEvent event,
    Emitter<ReactionState> emit,
  ) async {
    emit(NewReactionTogglingState(contentId: event.contentId, reactionId: event.reactionId));
    // The session this toggle belongs to (see PostCardOverrides.generation).
    final generation = PostCardOverrides.generation;

    try {
      final result = await _reactionRepository.toggleReaction(
        event.contentType,
        event.contentId,
        event.reactionId,
      );

      // The session ended while the toggle was on its way: the answer belongs
      // to the account that left, so it is neither recorded nor announced to
      // the cards of the next one, which listen to this bloc as well.
      if (generation != PostCardOverrides.generation) return;
      final toggled = NewReactionToggledState(
        contentId: event.contentId,
        result: result,
      );
      // The card that asked may be gone by the time the server answers (it
      // scrolled away), and no listener of it is left to record the answer.
      // Recorded here, before the answer is emitted, so every card that is
      // mounted later shows it and the ones listening now read it back. Not
      // when the session ended meanwhile: the next account must not get it.
      final reaction = toggled.viewerReaction;
      if (event.contentType == 'post' && reaction != null) {
        PostCardOverrides.setReaction(
          event.contentId,
          reaction.id,
          generation: generation,
        );
      }
      emit(toggled);
    } catch (e) {
      // The next account is not told that the toggle of the one before failed.
      if (generation != PostCardOverrides.generation) return;
      emit(
        NewReactionToggleErrorState(
          contentId: event.contentId,
          message: _readableErrorMessage(
            e,
            fallback: 'Unable to update reaction.',
          ),
        ),
      );
    }
  }

  Future<void> _onLoadNewAvailableReactions(
    LoadNewAvailableReactionsEvent event,
    Emitter<ReactionState> emit,
  ) async {
    // Prevent multiple simultaneous loading requests
    if (_isLoadingReactions) {
      return;
    }

    // A fresh copy answers without the server. The loaded state is only sent
    // again when something else (a submit, an error, the legacy catalog)
    // replaced it.
    final cached = _availableReactions;
    final cachedAt = _availableReactionsAt;
    if (cached != null &&
        cachedAt != null &&
        _now().difference(cachedAt) < availableReactionsTtl) {
      final current = state;
      if (current is! ReactionsLoadedState || !identical(current.reactions, cached)) {
        emit(ReactionsLoadedState(reactions: cached));
      }
      return;
    }

    _isLoadingReactions = true;
    emit(ReactionsLoadingState());

    try {
      final reactions = await _reactionRepository.getAvailableReactions();

      if (reactions.isNotEmpty) {
        _availableReactions = reactions;
        _availableReactionsAt = _now();
      }

      if (reactions.isEmpty) {
        emit(const ReactionsErrorState(message: 'No reactions available'));
      } else {
        emit(ReactionsLoadedState(reactions: reactions));
      }
    } catch (e) {
      emit(
        ReactionsErrorState(
          message: _readableErrorMessage(
            e,
            fallback: 'Unable to load reactions.',
          ),
        ),
      );
    } finally {
      _isLoadingReactions = false;
    }
  }
}
