import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/connection/blocked_users_store.dart';

void main() {
  final store = BlockedUsersStore.instance;

  setUp(store.reset);

  test('add and remove update the id set', () {
    store.add('a');
    store.add('b');
    expect(store.ids.value, {'a', 'b'});

    store.remove('a');
    expect(store.ids.value, {'b'});
  });

  test('ignores empty ids, duplicate adds and unknown removes', () {
    var notifications = 0;
    void listener() => notifications++;
    store.ids.addListener(listener);
    addTearDown(() => store.ids.removeListener(listener));

    store.add('');
    store.add('a');
    store.add('a');
    store.remove('missing');

    expect(store.ids.value, {'a'});
    expect(notifications, 1);
  });

  testWidgets('HideIfBlocked collapses when any listed author is blocked and returns on unblock', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: HideIfBlocked(userIds: ['author', null, 'original-author'], child: Text('post body')),
      ),
    );
    expect(find.text('post body'), findsOneWidget);

    store.add('original-author');
    await tester.pump();
    expect(find.text('post body'), findsNothing);

    store.remove('original-author');
    await tester.pump();
    expect(find.text('post body'), findsOneWidget);
  });

  testWidgets(
    'HideIfBlocked shows its replacement instead of nothing when blocked, and reverts on unblock',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: HideIfBlocked(
            userIds: ['author'],
            replacement: Text('replacement'),
            child: Text('post body'),
          ),
        ),
      );
      expect(find.text('post body'), findsOneWidget);
      expect(find.text('replacement'), findsNothing);

      store.add('author');
      await tester.pump();
      expect(find.text('post body'), findsNothing);
      expect(find.text('replacement'), findsOneWidget);

      store.remove('author');
      await tester.pump();
      expect(find.text('post body'), findsOneWidget);
      expect(find.text('replacement'), findsNothing);
    },
  );
}
