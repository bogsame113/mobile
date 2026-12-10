import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/features/reaction/models/reaction_model.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';

class _Repository extends Mock implements ReactionRepository {}

void main() {
  late _Repository repository;
  late DateTime now;
  late ReactionBloc bloc;
  late int catalogCalls;

  final like = Reaction(
    id: 'like',
    name: 'Like',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  setUp(() {
    repository = _Repository();
    now = DateTime(2026, 10, 26, 10);
    catalogCalls = 0;
    when(() => repository.getAvailableReactions()).thenAnswer((_) async {
      catalogCalls++;
      return [like];
    });
    bloc = ReactionBloc(reactionRepository: repository, now: () => now);
  });

  tearDown(() => bloc.close());

  test('many cards asking for the catalog reach the server once', () async {
    for (var i = 0; i < 20; i++) {
      bloc.add(const LoadNewAvailableReactionsEvent());
      await settle();
    }

    expect(catalogCalls, 1);
    expect(bloc.state, isA<ReactionsLoadedState>());
    expect((bloc.state as ReactionsLoadedState).reactions, [like]);
  });

  test('a copy older than the ttl is loaded again', () async {
    bloc.add(const LoadNewAvailableReactionsEvent());
    await settle();
    now = now.add(ReactionBloc.availableReactionsTtl);
    bloc.add(const LoadNewAvailableReactionsEvent());
    await settle();

    expect(catalogCalls, 2);
  });

  test('a state that replaced the catalog gets it back without the server', () async {
    bloc.add(const LoadNewAvailableReactionsEvent());
    await settle();
    final legacy = ReactionsLoadedState(reactions: [like, like]);
    bloc.emit(legacy);

    bloc.add(const LoadNewAvailableReactionsEvent());
    await settle();

    expect(catalogCalls, 1);
    expect((bloc.state as ReactionsLoadedState).reactions, [like]);
  });

  test('a failed load is not kept: the next ask tries again', () async {
    var fail = true;
    when(() => repository.getAvailableReactions()).thenAnswer((_) async {
      catalogCalls++;
      if (fail) throw Exception('down');
      return [like];
    });

    bloc.add(const LoadNewAvailableReactionsEvent());
    await settle();
    expect(bloc.state, isA<ReactionsErrorState>());

    fail = false;
    bloc.add(const LoadNewAvailableReactionsEvent());
    await settle();

    expect(catalogCalls, 2);
    expect(bloc.state, isA<ReactionsLoadedState>());
  });
}
