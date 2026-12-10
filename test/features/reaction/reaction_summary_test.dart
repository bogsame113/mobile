import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';
import 'package:veryfyd/features/reaction/widgets/reaction_summary/reaction_summary.dart';

class _ApiClient extends Mock implements ApiClient {}

void main() {
  late _ApiClient api;

  setUp(() {
    ReactionRepository.clearSummaryCache();
    api = _ApiClient();
    GetIt.instance.registerSingleton<ApiClient>(api);
    when(
      () => api.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer((call) async {
      final query =
          call.namedArguments[#queryParameters] as Map<String, dynamic>;
      return Response<dynamic>(
        requestOptions: RequestOptions(path: '/v2/reactions/summary'),
        statusCode: 200,
        data:
            query['include_users'] == true
                ? {
                  'reactions': [
                    for (final enabled in [true, false])
                      {
                        'user': {
                          'id': enabled ? 'nick-user' : 'real-user',
                          'firstName': enabled ? 'Nick' : 'Real',
                          'lastName': 'User',
                          'profile': {
                            'userName': enabled ? 'nickname' : 'unused',
                            'useNickname': enabled,
                          },
                        },
                        'reaction': {'emoji': '👍'},
                      },
                  ],
                  'pagination': {'hasNextPage': false},
                }
                : [
                  {'reaction_id': 'like', 'emoji': '👍', 'count': 2},
                ],
      );
    });
  });

  tearDown(() async => GetIt.instance.reset());

  testWidgets(
    'reactors use nickname preference and toggle names without requests',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ReactionSummary(type: ReactionType.post, id: 'post-id'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('@nickname'), findsOneWidget);
      expect(find.text('Nick User'), findsNothing);
      expect(find.text('Real User'), findsOneWidget);
      expect(find.text('@unused'), findsNothing);

      await tester.tap(find.byTooltip('Show real name'));
      await tester.pumpAndSettle();
      expect(find.text('Nick User'), findsOneWidget);
      expect(find.text('@nickname'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);

      await tester.tap(find.byTooltip('Show nickname'));
      await tester.pumpAndSettle();
      expect(find.text('@nickname'), findsOneWidget);
      verify(
        () => api.get(any(), queryParameters: any(named: 'queryParameters')),
      ).called(2);
    },
  );
}
