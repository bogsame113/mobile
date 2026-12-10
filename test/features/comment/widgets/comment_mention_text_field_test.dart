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

class MockApiClient extends Mock implements ApiClient {}

void main() {
  late MockApiClient apiClient;
  late MentionHighlightingController controller;
  late List<String> mentionedUserIds;

  setUp(() {
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    apiClient = MockApiClient();
    // The shared list is global; every test starts without one.
    ConnectionsCache.instance.clear();
    controller = MentionHighlightingController();
    mentionedUserIds = [];

    when(
      () => apiClient.get(
        '/connection/connection-requests/get-all-connections',
        queryParameters: {'page': 1, 'pageNumber': 1, 'pageSize': 100},
      ),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(
          path: '/connection/connection-requests/get-all-connections',
        ),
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
            {
              'connectionId': 'connection-2',
              'connectedUser': {
                'id': 'user-2',
                'firstName': 'Ben',
                'lastName': 'Two',
                'email': 'ben@example.com',
                'profilePic': '',
              },
              'mutualConnections': 0,
              'timeAgo': '2d ago',
              'isBlocked': false,
            },
          ],
          'currentPage': 1,
          'pageSize': 100,
          'totalCount': 2,
          'totalPages': 1,
          'hasPreviousPage': false,
          'hasNextPage': false,
        },
      ),
    );

    final getIt = GetIt.instance;
    getIt.registerLazySingleton<ApiClient>(() => apiClient);
  });

  tearDown(() async {
    controller.dispose();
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
                  mentionedUserIds: mentionedUserIds,
                  onMentionedUsersChanged: (ids) {
                    mentionedUserIds = ids;
                  },
                  decoration: const InputDecoration(
                    hintText: 'Write a comment...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'selecting @everyone in comment mention field expands to all connection ids',
    (tester) async {
      await pumpField(tester);

      await tester.enterText(find.byType(TextField), '@e');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      expect(find.text('@everyone'), findsOneWidget);
      expect(find.text('Mention all your connections'), findsOneWidget);

      await tester.tap(find.text('Mention all your connections'));
      await tester.pump();

      expect(controller.text, '@everyone ');
      expect(mentionedUserIds, ['user-1', 'user-2']);
      expect(
        controller.highlightedUsers.any((user) => user.isEveryone),
        isTrue,
      );
    },
  );

  testWidgets(
    'removing @everyone from comment mention field clears expanded ids',
    (tester) async {
      await pumpField(tester);

      await tester.enterText(find.byType(TextField), '@');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      await tester.tap(find.text('Mention all your connections'));
      await tester.pump();

      expect(mentionedUserIds, ['user-1', 'user-2']);

      await pumpField(tester);

      await tester.enterText(find.byType(TextField), '');
      await tester.pump();

      expect(mentionedUserIds, isEmpty);
      expect(controller.highlightedUsers, isEmpty);
    },
  );
}
