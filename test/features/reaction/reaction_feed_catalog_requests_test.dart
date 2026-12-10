import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/features/reaction/models/reaction_model.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';

class _Repository extends Mock implements ReactionRepository {}

/// The feed no longer asks for the legacy catalog on open (home_page used to
/// dispatch LoadAvailableReactionsEvent): the cards' own cached
/// LoadNewAvailableReactionsEvent is the only catalog request, and it is
/// enough for every reaction button to get the catalog.
void main() {
  late _Repository repository;
  late ReactionBloc bloc;

  final like = Reaction(
    id: 'like',
    name: 'Like',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  setUp(() {
    repository = _Repository();
    when(() => repository.getAvailableReactions()).thenAnswer((_) async => [like]);
    when(() => repository.getAllAvailableReactions()).thenAnswer((_) async => [like]);
    bloc = ReactionBloc(reactionRepository: repository);
  });

  tearDown(() => bloc.close());

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  test('twenty cards on the feed make one catalog request and no legacy one', () async {
    for (var i = 0; i < 20; i++) {
      bloc.add(const LoadNewAvailableReactionsEvent());
    }
    await settle();

    verify(() => repository.getAvailableReactions()).called(1);
    verifyNever(() => repository.getAllAvailableReactions());
    expect(bloc.state, isA<ReactionsLoadedState>());
    expect((bloc.state as ReactionsLoadedState).reactions, [like]);
  });

  test('a card built after the catalog loaded gets it from the bloc state', () async {
    bloc.add(const LoadNewAvailableReactionsEvent());
    await settle();

    // What NewAnimatedReactionButton reads when it is built.
    final state = bloc.state;
    expect(state, isA<ReactionsLoadedState>());
    expect((state as ReactionsLoadedState).reactions.map((r) => r.id), ['like']);
    verifyNever(() => repository.getAllAvailableReactions());
  });
}
