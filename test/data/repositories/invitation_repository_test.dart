import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/models/invitation_models.dart';
import 'package:veryfyd/data/repositories/invitation_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  late MockApiClient api;
  late InvitationRepository repo;

  setUp(() {
    api = MockApiClient();
    repo = InvitationRepository(apiClient: api);
  });

  test('validateInviteCode parses a valid response', () async {
    when(() => api.post('/auth/invitation/validate', data: {'token': 'ABC123'}))
        .thenAnswer((_) async => Response(
              requestOptions: RequestOptions(path: '/auth/invitation/validate'),
              statusCode: 200,
              data: {'valid': true, 'inviter_first_name': 'Sam', 'has_capacity': true},
            ));

    final result = await repo.validateInviteCode('ABC123');

    expect(result.valid, true);
    expect(result.inviterFirstName, 'Sam');
    expect(result.hasCapacity, true);
  });

  test('validateInviteCode parses an invalid response', () async {
    when(() => api.post('/auth/invitation/validate', data: {'token': 'NOPE'}))
        .thenAnswer((_) async => Response(
              requestOptions: RequestOptions(path: '/auth/invitation/validate'),
              statusCode: 200,
              data: {'valid': false},
            ));

    final result = await repo.validateInviteCode('NOPE');
    expect(result.valid, false);
    expect(result.hasCapacity, isNull);
  });

  test('getMyInvitation parses counters', () async {
    when(() => api.get('/auth/me/invitation')).thenAnswer((_) async => Response(
          requestOptions: RequestOptions(path: '/auth/me/invitation'),
          statusCode: 200,
          data: {
            'token': 'VFYD7K2Q',
            'url': 'https://dev.veryfyd.com/signup?invite=VFYD7K2Q',
            'uses_count': 3,
            'invite_limit': 7,
            'remaining': 4,
          },
        ));

    final result = await repo.getMyInvitation();
    expect(result.token, 'VFYD7K2Q');
    expect(result.inviteLimit, 7);
    expect(result.remaining, 4);
  });

  test('regenerateInvitation posts once and parses the new code', () async {
    when(() => api.post('/auth/me/invitation/regenerate')).thenAnswer((_) async => Response(
          requestOptions: RequestOptions(path: '/auth/me/invitation/regenerate'),
          statusCode: 200,
          data: {
            'token': 'K8MZPL7FQ2XD',
            'url': 'https://dev.veryfyd.com/signup?invite=K8MZPL7FQ2XD',
            'uses_count': 3,
            'invite_limit': 7,
            'remaining': 4,
          },
        ));

    final result = await repo.regenerateInvitation();

    verify(() => api.post('/auth/me/invitation/regenerate')).called(1);
    expect(result.token, 'K8MZPL7FQ2XD');
    expect(result.url, 'https://dev.veryfyd.com/signup?invite=K8MZPL7FQ2XD');
    expect(result.usesCount, 3);
    expect(result.remaining, 4);
  });

  test('getInvitedUsers asks for one page of 100 and parses the items', () async {
    when(() => api.get('/auth/me/invitation/uses', queryParameters: {'page_size': 100}))
        .thenAnswer((_) async => Response(
              requestOptions: RequestOptions(path: '/auth/me/invitation/uses'),
              statusCode: 200,
              data: {
                'uses': [
                  {
                    'id': 'use-1',
                    'invitee_user_id': 'user-1',
                    'first_name': 'Maria',
                    'last_name': 'Santos',
                    'profile_pic': null,
                    'level': 1,
                    'status': 'confirmed',
                    'used_at': '2026-10-08T03:00:00+00:00',
                    'revoked_at': null,
                    'can_revoke': true,
                  },
                ],
                'page': 1,
                'page_size': 100,
                'total': 1,
              },
            ));

    final result = await repo.getInvitedUsers();

    expect(result, hasLength(1));
    expect(result.single.fullName, 'Maria Santos');
    expect(result.single.status, InviteStatus.confirmed);
    expect(result.single.canRevoke, true);
  });

  test('getInvitedUsers returns an empty list when nobody used the code', () async {
    when(() => api.get('/auth/me/invitation/uses', queryParameters: {'page_size': 100}))
        .thenAnswer((_) async => Response(
              requestOptions: RequestOptions(path: '/auth/me/invitation/uses'),
              statusCode: 200,
              data: {'uses': [], 'page': 1, 'page_size': 100, 'total': 0},
            ));

    expect(await repo.getInvitedUsers(), isEmpty);
  });

  test('revokeInvite posts to the use and returns the updated item', () async {
    when(() => api.post('/auth/me/invitation/uses/use-1/revoke')).thenAnswer((_) async => Response(
          requestOptions: RequestOptions(path: '/auth/me/invitation/uses/use-1/revoke'),
          statusCode: 200,
          data: {
            'id': 'use-1',
            'invitee_user_id': 'user-1',
            'first_name': 'Maria',
            'last_name': 'Santos',
            'level': 1,
            'status': 'revoked',
            'used_at': '2026-10-08T03:00:00+00:00',
            'revoked_at': '2026-10-10T03:00:00+00:00',
            'can_revoke': false,
          },
        ));

    final result = await repo.revokeInvite('use-1');

    expect(result.status, InviteStatus.revoked);
    expect(result.canRevoke, false);
  });

  DioException httpError(int statusCode) {
    final options = RequestOptions(path: '/auth/me/invitation/uses/use-1/revoke');
    return DioException(
      requestOptions: options,
      response: Response(requestOptions: options, statusCode: statusCode),
    );
  }

  test('revokeInvite turns a 409 into InviteNotRevocableException', () async {
    when(() => api.post('/auth/me/invitation/uses/use-1/revoke')).thenThrow(httpError(409));

    expect(repo.revokeInvite('use-1'), throwsA(isA<InviteNotRevocableException>()));
  });

  test('revokeInvite passes other failures through', () async {
    when(() => api.post('/auth/me/invitation/uses/use-1/revoke')).thenThrow(httpError(404));

    expect(repo.revokeInvite('use-1'), throwsA(isA<DioException>()));
  });
}
