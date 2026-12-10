import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:veryfyd/features/post/widgets/share_to_feed_sheet.dart';

class _MockApiClient extends Mock implements ApiClient {}

void main() {
  late _MockApiClient apiClient;

  setUp(() {
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    apiClient = _MockApiClient();
    when(
      () => apiClient.get(
        '/connection/connection-requests/get-all-connections',
        queryParameters: {'page': 1, 'pageSize': 100},
      ),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(path: '/connections'),
        statusCode: 200,
        data: {
          'items': <Object>[],
          'currentPage': 1,
          'pageSize': 100,
          'totalCount': 0,
          'totalPages': 0,
          'hasPreviousPage': false,
          'hasNextPage': false,
        },
      ),
    );
    GetIt.instance.registerSingleton<ApiClient>(apiClient);
  });

  tearDown(() => GetIt.instance.reset());

  testWidgets('accepts share captions containing profanity', (
    tester,
  ) async {
    ShareToFeedDraft? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showModalBottomSheet<ShareToFeedDraft>(
                    context: context,
                    builder:
                        (_) => const ShareToFeedSheet(
                          authorName: 'Test User',
                          authorProfilePicFileId: '',
                          postContent: 'Original post',
                        ),
                  );
                },
                child: const Text('Open'),
              ),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'sh1t caption');
    await tester.ensureVisible(find.text('Share'));
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();

    expect(find.byType(ShareToFeedSheet), findsNothing);
    expect(result?.caption, 'sh1t caption');
  });
}
