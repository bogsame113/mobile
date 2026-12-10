// test/features/group/group_repository_top_members_test.dart
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  late MockApiClient apiClient;
  late GroupRepository repository;

  setUp(() {
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    apiClient = MockApiClient();
    repository = GroupRepository(apiClient: apiClient);
  });

  Response<dynamic> jsonResponse(int status, dynamic data) => Response(
    requestOptions: RequestOptions(path: '/post/posts/groups/g1/top-members'),
    statusCode: status,
    data: data,
  );

  test('parses ranked members on 200', () async {
    when(
      () => apiClient.get('/post/posts/groups/g1/top-members', queryParameters: {'limit': '10'}),
    ).thenAnswer(
      (_) async => jsonResponse(200, {
        'groupId': 'g1',
        'generatedAt': '2026-06-11T08:00:00Z',
        'members': [
          {
            'user': {'id': 'u1', 'firstName': 'Ava', 'lastName': 'M'},
            'netScore': 128,
            'postCount': 9,
          },
        ],
      }),
    );

    final result = await repository.getGroupTopMembers(groupId: 'g1', limit: 10);

    expect(result, isNotNull);
    expect(result!.members.single.userId, 'u1');
    expect(result.members.single.netScore, 128);
  });

  test('returns null when ranking is temporarily unavailable (503)', () async {
    final ro = RequestOptions(path: '/post/posts/groups/g1/top-members');
    when(
      () => apiClient.get('/post/posts/groups/g1/top-members', queryParameters: {'limit': '10'}),
    ).thenThrow(
      DioException(requestOptions: ro, response: Response(requestOptions: ro, statusCode: 503)),
    );

    final result = await repository.getGroupTopMembers(groupId: 'g1', limit: 10);

    expect(result, isNull);
  });

  test('throws GroupNetworkException on other Dio errors', () async {
    final ro = RequestOptions(path: '/post/posts/groups/g1/top-members');
    when(
      () => apiClient.get('/post/posts/groups/g1/top-members', queryParameters: {'limit': '10'}),
    ).thenThrow(
      DioException(requestOptions: ro, response: Response(requestOptions: ro, statusCode: 500)),
    );

    expect(
      () => repository.getGroupTopMembers(groupId: 'g1', limit: 10),
      throwsA(isA<GroupNetworkException>()),
    );
  });
}
