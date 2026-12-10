import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/connection/blocked_users_store.dart';
import 'package:veryfyd/features/connection/widgets/block_user_flow.dart';

void main() {
  late List<String> requests;
  late bool failNextRequest;
  bool? result;

  setUp(() {
    BlockedUsersStore.instance.reset();
    requests = <String>[];
    failNextRequest = false;
    result = null;
  });

  Future<void> startFlow(WidgetTester tester, {String displayName = 'Alex Morgan'}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      result = await showBlockUserFlow(
                        context,
                        userId: 'user-1',
                        displayName: displayName,
                        blockRequest: (id) async {
                          requests.add(id);
                          if (failNextRequest) {
                            failNextRequest = false;
                            throw Exception('network down');
                          }
                        },
                      );
                    },
                    child: const Text('start'),
                  ),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
  }

  testWidgets('first confirmation names the user; Cancel sends nothing', (tester) async {
    await startFlow(tester);

    expect(find.text('Block Alex Morgan?'), findsOneWidget);
    expect(
      find.text(
        'Alex Morgan will be removed from your connections. They will no longer be able to interact with you through your connection.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(requests, isEmpty);
  });

  testWidgets('Block opens the second confirmation; Cancel there sends nothing', (tester) async {
    await startFlow(tester);
    await tester.tap(find.text('Block'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Blocking Alex Morgan will hide their posts and comments from your view. You will no longer see their content while they remain blocked.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Their existing posts and comments will be immediately removed from your feed.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(requests, isEmpty);
    expect(BlockedUsersStore.instance.ids.value, isEmpty);
  });

  testWidgets('Proceed with Blocking blocks, hides the user, and confirms', (tester) async {
    await startFlow(tester);
    await tester.tap(find.text('Block'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proceed with Blocking'));
    await tester.pumpAndSettle();

    expect(requests, ['user-1']);
    expect(BlockedUsersStore.instance.ids.value, {'user-1'});
    expect(find.text('Alex Morgan Blocked'), findsOneWidget);
    expect(
      find.text(
        'Alex Morgan has been blocked and their content has been removed from your view. You can manage blocked users in Connections → Blocked.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('a failed request hides nothing and Try Again retries', (tester) async {
    failNextRequest = true;
    await startFlow(tester);
    await tester.tap(find.text('Block'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proceed with Blocking'));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't block Alex Morgan"), findsOneWidget);
    expect(BlockedUsersStore.instance.ids.value, isEmpty);

    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();

    expect(requests, ['user-1', 'user-1']);
    expect(find.text('Alex Morgan Blocked'), findsOneWidget);
  });

  testWidgets('Cancel on the failure dialog gives up without hiding', (tester) async {
    failNextRequest = true;
    await startFlow(tester);
    await tester.tap(find.text('Block'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proceed with Blocking'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(BlockedUsersStore.instance.ids.value, isEmpty);
  });

  testWidgets('an empty name falls back to "this user"', (tester) async {
    await startFlow(tester, displayName: '  ');

    expect(find.text('Block this user?'), findsOneWidget);
  });
}
