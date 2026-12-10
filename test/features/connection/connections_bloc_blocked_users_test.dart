import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/connection/blocs/connections_bloc.dart';
import 'package:veryfyd/features/connection/blocs/connections_event.dart';
import 'package:veryfyd/features/connection/blocs/connections_state.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

class MockProfileRepository extends Mock implements ProfileRepository {}

const _viewerId = 'viewer-1';

Map<String, dynamic> _blockedRow(String blockId, String userId, String name) => {
  'connectionId': blockId,
  'createdAt': '2026-09-28T10:00:00Z',
  'connectedUser': {'id': userId, 'firstName': name, 'lastName': 'Test', 'email': '$name@test.com'},
  'isBlocked': true,
  'blockedBy': {
    'id': _viewerId,
    'firstName': 'Viewer',
    'lastName': 'One',
    'email': 'viewer@test.com',
  },
};

void main() {
  late MockApiClient apiClient;
  late MockProfileRepository profileRepository;

  setUp(() {
    apiClient = MockApiClient();
    profileRepository = MockProfileRepository();
    when(() => profileRepository.getUserId()).thenAnswer((_) async => _viewerId);
  });

  blocTest<ConnectionsBloc, ConnectionsState>(
    'LoadBlockedUsersEvent reads /connection/block-users and keeps every '
    'row',
    build: () {
      when(
        () => apiClient.get(
          '/connection/block-users',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: '/connection/block-users'),
          statusCode: 200,
          data: {
            'items': [
              _blockedRow('block-1', 'user-a', 'Alex'),
              _blockedRow('block-2', 'user-b', 'Blake'),
            ],
            'currentPage': 1,
            'pageSize': 10,
            'totalCount': 2,
            'totalPages': 1,
            'hasPreviousPage': false,
            'hasNextPage': false,
          },
        ),
      );
      return ConnectionsBloc(apiClient: apiClient, profileRepository: profileRepository);
    },
    act: (bloc) => bloc.add(const LoadBlockedUsersEvent()),
    expect:
        () => [
          isA<ConnectionsLoadingState>(),
          isA<ConnectionsLoadedState>().having(
            (state) => state.connections.map((c) => c.userId).toList(),
            'userIds',
            ['user-a', 'user-b'],
          ),
        ],
    verify: (_) {
      verify(
        () => apiClient.get(
          '/connection/block-users',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).called(1);
    },
  );
}
