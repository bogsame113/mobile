import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';
import 'package:veryfyd/features/post/widgets/post_card_overrides.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';

class _MockReactionRepository extends Mock implements ReactionRepository {}

// What POST /reactions/toggle answers (react-service reaction_controller.toggle_reaction).
Map<String, dynamic> _added(String reactionId) => {
  'action': 'added',
  'message': 'Reaction added',
  'reaction': {'id': 'row-1', 'reaction_id': reactionId},
};

Map<String, dynamic> _updated(String reactionId) => {
  'action': 'updated',
  'message': 'Reaction updated',
  'reaction': {'id': 'row-1', 'reaction_id': reactionId},
};

const Map<String, dynamic> _removed = {
  'action': 'removed',
  'message': 'Reaction removed',
  'reaction': null,
};

void main() {
  late _MockReactionRepository repository;

  setUp(() {
    PostCardOverrides.clear();
    repository = _MockReactionRepository();
  });

  tearDown(PostCardOverrides.clear);

  void answer(Map<String, dynamic> result) {
    when(() => repository.toggleReaction(any(), any(), any())).thenAnswer((_) async => result);
  }

  // The card that asked may be gone when the server answers, so the bloc itself records what the
  // viewer's reaction on a post is now.
  group('a toggle on a post records the viewer reaction for the next card', () {
    blocTest<ReactionBloc, ReactionState>(
      'added',
      setUp: () => answer(_added('love')),
      build: () => ReactionBloc(reactionRepository: repository),
      act:
          (bloc) => bloc.add(
            const NewToggleReactionEvent(contentType: 'post', contentId: 'p1', reactionId: 'love'),
          ),
      expect: () => [isA<NewReactionTogglingState>(), isA<NewReactionToggledState>()],
      verify: (_) {
        expect(PostCardOverrides.hasReaction('p1'), isTrue);
        expect(PostCardOverrides.reaction('p1'), 'love');
      },
    );

    blocTest<ReactionBloc, ReactionState>(
      'updated replaces the reaction recorded before',
      setUp: () {
        PostCardOverrides.setReaction('p1', 'like');
        answer(_updated('love'));
      },
      build: () => ReactionBloc(reactionRepository: repository),
      act:
          (bloc) => bloc.add(
            const NewToggleReactionEvent(contentType: 'post', contentId: 'p1', reactionId: 'love'),
          ),
      expect: () => [isA<NewReactionTogglingState>(), isA<NewReactionToggledState>()],
      verify: (_) => expect(PostCardOverrides.reaction('p1'), 'love'),
    );

    blocTest<ReactionBloc, ReactionState>(
      'removed is recorded as removed, which is not the same as nothing recorded',
      setUp: () {
        PostCardOverrides.setReaction('p1', 'like');
        answer(_removed);
      },
      build: () => ReactionBloc(reactionRepository: repository),
      act:
          (bloc) => bloc.add(
            const NewToggleReactionEvent(contentType: 'post', contentId: 'p1', reactionId: 'like'),
          ),
      expect: () => [isA<NewReactionTogglingState>(), isA<NewReactionToggledState>()],
      verify: (_) {
        expect(PostCardOverrides.hasReaction('p1'), isTrue);
        expect(PostCardOverrides.reaction('p1'), isNull);
      },
    );

    test('it is recorded before the answer reaches the cards that listen', () async {
      answer(_updated('love'));
      final bloc = ReactionBloc(reactionRepository: repository);
      addTearDown(bloc.close);
      final seenByListeners = <String?>[];
      bloc.stream.listen((state) {
        if (state is NewReactionToggledState) {
          seenByListeners.add(PostCardOverrides.reaction('p1'));
        }
      });

      bloc.add(
        const NewToggleReactionEvent(contentType: 'post', contentId: 'p1', reactionId: 'love'),
      );
      await bloc.stream.firstWhere((state) => state is NewReactionToggledState);

      expect(seenByListeners, ['love']);
    });
  });

  group('nothing is recorded', () {
    // A toggle that outlived the session belongs to the account that left: it is neither recorded
    // nor announced, since the cards of the next account listen to the same bloc.
    Future<List<ReactionState>> toggleAcrossTheEndOfASession(
      void Function(Completer<Map<String, dynamic>> answer) finish,
    ) async {
      final answer = Completer<Map<String, dynamic>>();
      when(() => repository.toggleReaction(any(), any(), any())).thenAnswer((_) => answer.future);
      final bloc = ReactionBloc(reactionRepository: repository);
      addTearDown(bloc.close);
      final states = <ReactionState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      bloc.add(
        const NewToggleReactionEvent(contentType: 'post', contentId: 'p1', reactionId: 'love'),
      );
      await pumpEventQueue();
      expect(states, [isA<NewReactionTogglingState>()], reason: 'the toggle is on its way');
      SessionCleanup.run(); // logout, or the 401 that ends the session, while the request runs
      finish(answer);
      await pumpEventQueue();
      return states;
    }

    test('when the server answers after the session ended', () async {
      final states = await toggleAcrossTheEndOfASession(
        (answer) => answer.complete(_added('love')),
      );

      expect(states, [isA<NewReactionTogglingState>()], reason: 'nothing is announced after it');
      expect(PostCardOverrides.hasReaction('p1'), isFalse);
      expect(PostCardOverrides.length, 0);
    });

    test('when the toggle fails after the session ended', () async {
      final states = await toggleAcrossTheEndOfASession(
        (answer) => answer.completeError(Exception('401')),
      );

      expect(states, [isA<NewReactionTogglingState>()], reason: 'no error for the next account');
      expect(PostCardOverrides.length, 0);
    });

    blocTest<ReactionBloc, ReactionState>(
      'for a comment',
      setUp: () => answer(_added('love')),
      build: () => ReactionBloc(reactionRepository: repository),
      act:
          (bloc) => bloc.add(
            const NewToggleReactionEvent(
              contentType: 'comment',
              contentId: 'c1',
              reactionId: 'love',
            ),
          ),
      expect: () => [isA<NewReactionTogglingState>(), isA<NewReactionToggledState>()],
      verify: (_) {
        expect(PostCardOverrides.hasReaction('c1'), isFalse);
        expect(PostCardOverrides.length, 0);
      },
    );

    blocTest<ReactionBloc, ReactionState>(
      'when the toggle fails',
      setUp:
          () => when(
            () => repository.toggleReaction(any(), any(), any()),
          ).thenThrow(Exception('offline')),
      build: () => ReactionBloc(reactionRepository: repository),
      act:
          (bloc) => bloc.add(
            const NewToggleReactionEvent(contentType: 'post', contentId: 'p1', reactionId: 'love'),
          ),
      expect: () => [isA<NewReactionTogglingState>(), isA<NewReactionToggleErrorState>()],
      verify: (_) => expect(PostCardOverrides.hasReaction('p1'), isFalse),
    );

    blocTest<ReactionBloc, ReactionState>(
      'when the answer does not say what the reaction is now',
      setUp: () => answer(const {'message': 'ok'}),
      build: () => ReactionBloc(reactionRepository: repository),
      act:
          (bloc) => bloc.add(
            const NewToggleReactionEvent(contentType: 'post', contentId: 'p1', reactionId: 'love'),
          ),
      expect: () => [isA<NewReactionTogglingState>(), isA<NewReactionToggledState>()],
      verify: (_) => expect(PostCardOverrides.hasReaction('p1'), isFalse),
    );
  });

  group('NewReactionToggledState.viewerReaction reads the answer', () {
    NewReactionToggledState state(Map<String, dynamic> result) =>
        NewReactionToggledState(contentId: 'p1', result: result);

    test('added and updated: the id of the reaction', () {
      expect(state(_added('love')).viewerReaction, (id: 'love'));
      expect(state(_updated('like')).viewerReaction, (id: 'like'));
    });

    test('removed: no reaction', () {
      expect(state(_removed).viewerReaction, (id: null));
    });

    test('a bare reaction_id still counts, null meaning removed', () {
      expect(state(const {'reaction_id': 'love'}).viewerReaction, (id: 'love'));
      expect(state(const {'reaction_id': null}).viewerReaction, (id: null));
    });

    test('an answer that says nothing about it', () {
      expect(state(const {}).viewerReaction, isNull);
      expect(state(const {'action': 'added', 'reaction': 'not a map'}).viewerReaction, isNull);
    });
  });
}
