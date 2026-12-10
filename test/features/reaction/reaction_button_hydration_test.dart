import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/features/reaction/models/reaction_model.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';
import 'package:veryfyd/features/reaction/widgets/new_animated_reaction/new_animated_reaction_button.dart';

class _Repository extends Mock implements ReactionRepository {}

Reaction _reaction(String id, String name) => Reaction(
  id: id,
  name: name,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  testWidgets(
    'a button built after the catalog was loaded shows the reaction of the user',
    (tester) async {
      final repository = _Repository();
      var catalogCalls = 0;
      when(() => repository.getAvailableReactions()).thenAnswer((_) async {
        catalogCalls++;
        return [_reaction('like-id', 'Like'), _reaction('love-id', 'Love')];
      });
      final bloc = ReactionBloc(reactionRepository: repository);
      addTearDown(bloc.close);

      // The first button (or any card) loads the catalog.
      bloc.add(const LoadNewAvailableReactionsEvent());
      await bloc.stream.firstWhere((state) => state is ReactionsLoadedState);

      // A card scrolled into view later: the bloc will not announce the
      // catalog again while it is fresh, so the button must read it itself.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider<ReactionBloc>.value(
              value: bloc,
              child: NewAnimatedReactionButton(
                contentId: 'post-1',
                contentType: 'post',
                currentReactionId: 'love-id',
                onReactionSelected: (_, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Love'), findsOneWidget);
      expect(find.text('React'), findsNothing);
      expect(catalogCalls, 1);
    },
  );
}
