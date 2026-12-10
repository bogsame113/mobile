import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:veryfyd/features/comment/widgets/comment_mention_text_field.dart';
import 'package:veryfyd/features/connection/services/connections_cache.dart';
import 'package:veryfyd/features/post/widgets/mention_text_field.dart';

class _MockApiClient extends Mock implements ApiClient {}

const _endpoint = '/connection/connection-requests/get-all-connections';

/// Opening a comment box must not load the user's connections: they are only
/// needed for @mention suggestions, so they are loaded at the first @.
void main() {
  late _MockApiClient apiClient;
  late MentionHighlightingController controller;
  late Completer<Response<dynamic>> pendingResponse;

  Response<dynamic> connectionsResponse() => Response(
    requestOptions: RequestOptions(path: _endpoint),
    statusCode: 200,
    data: {
      'items': [
        {
          'connectionId': 'connection-1',
          'connectedUser': {
            'id': 'user-1',
            'firstName': 'Ana',
            'lastName': 'One',
            'email': 'ana@example.com',
            'profilePic': '',
          },
          'mutualConnections': 0,
          'timeAgo': '1d ago',
          'isBlocked': false,
        },
      ],
      'currentPage': 1,
      'pageSize': 100,
      'totalCount': 1,
      'totalPages': 1,
      'hasPreviousPage': false,
      'hasNextPage': false,
    },
  );

  Future<Response<dynamic>> Function(Invocation) answerNow() =>
      (_) async => connectionsResponse();

  // mocktail's verify() uses up the calls it matched, so a second verify of the same call fails; count them instead.
  var connectionCalls = 0;

  void stubConnections(Future<Response<dynamic>> Function(Invocation) answer) {
    when(
      () => apiClient.get(
        _endpoint,
        queryParameters: {'page': 1, 'pageNumber': 1, 'pageSize': 100},
        options: any(named: 'options'),
      ),
    ).thenAnswer((invocation) {
      connectionCalls++;
      return answer(invocation);
    });
  }

  void verifyConnectionCalls(int times) => expect(connectionCalls, times);

  setUp(() {
    connectionCalls = 0;
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    apiClient = _MockApiClient();
    // The shared list is global; every test starts without one.
    ConnectionsCache.instance.clear();
    controller = MentionHighlightingController();
    pendingResponse = Completer<Response<dynamic>>();
    GetIt.instance.registerLazySingleton<ApiClient>(() => apiClient);
  });

  tearDown(() async {
    controller.dispose();
    ConnectionsCache.instance.clear();
    await GetIt.instance.reset();
  });

  Future<void> pumpField(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const SizedBox(height: 320),
              Padding(
                padding: const EdgeInsets.all(16),
                child: CommentMentionTextField(
                  controller: controller,
                  mentionedUserIds: const [],
                  onMentionedUsersChanged: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the connections are not loaded until an @ is typed, then once', (
    tester,
  ) async {
    stubConnections(answerNow());
    await pumpField(tester);

    verifyConnectionCalls(0);

    await tester.enterText(find.byType(TextField), 'just a plain comment');
    await tester.pump(const Duration(milliseconds: 350));
    verifyConnectionCalls(0);

    await tester.enterText(find.byType(TextField), 'hello @');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    verifyConnectionCalls(1);

    // More typing in the same mention, and a second mention, reuse the list.
    await tester.enterText(find.byType(TextField), 'hello @a');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'hello @Ana One @');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    verifyConnectionCalls(1);
  });

  testWidgets(
    'a name with a space typed before the load ends is still offered when it ends',
    (tester) async {
      stubConnections((_) => pendingResponse.future);
      await pumpField(tester);

      // The whole mention is typed while the list is still on its way.
      await tester.enterText(find.byType(TextField), '@Ana One');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      verifyConnectionCalls(1);
      expect(find.byType(ListView), findsNothing);

      pendingResponse.complete(connectionsResponse());
      // The load finishes in real async work (not fake time), so let real time pass, then draw the frames.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // The suggestion list is shown (the field's own text would also match
      // find.text, so the list is looked for by type).
      expect(find.byType(ListView), findsOneWidget);
      expect(find.text('No users found'), findsNothing);
      verifyConnectionCalls(1);
    },
  );

  testWidgets(
    'a search that waited for the load shows its results, not an empty list',
    (tester) async {
      stubConnections((_) => pendingResponse.future);
      await pumpField(tester);

      await tester.enterText(find.byType(TextField), '@A');
      await tester.pump();
      // The debounce fires while the load is still running.
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('No users found'), findsNothing);

      pendingResponse.complete(connectionsResponse());
      // The load finishes in real async work (not fake time), so let real time pass, then draw the frames.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.byType(ListView), findsOneWidget);
      expect(find.text('No users found'), findsNothing);
      verifyConnectionCalls(1);
    },
  );
}
