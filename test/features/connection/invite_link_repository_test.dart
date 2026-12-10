import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/connection/models/invite_link_models.dart';
import 'package:veryfyd/features/connection/repositories/invite_link_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

DioException _dioError({
  required String path,
  int? statusCode,
  DioExceptionType type = DioExceptionType.badResponse,
  dynamic data,
}) {
  final requestOptions = RequestOptions(path: path);
  return DioException(
    requestOptions: requestOptions,
    type: type,
    response:
        statusCode == null
            ? null
            : Response(
              requestOptions: requestOptions,
              statusCode: statusCode,
              data: data,
            ),
  );
}

void main() {
  late MockApiClient apiClient;
  late InviteLinkRepository repository;

  const token = 'tok_abc123';
  const previewPath = '/connection/invite-links/$token';
  const redeemPath = '/connection/invite-links/$token/redeem';

  setUp(() {
    apiClient = MockApiClient();
    repository = InviteLinkRepository(apiClient: apiClient);
  });

  group('getPreview', () {
    test('parses a full preview payload on success', () async {
      when(() => apiClient.get(previewPath)).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: previewPath),
          statusCode: 200,
          data: {
            'organizationId': 'org-1',
            'organizationName': 'Acme Co',
            'description': 'Join us',
            'coverPhotoUrl': 'https://example.com/cover.jpg',
            'accessType': 'public',
            'invitedByName': 'Creator User',
            'invitedByProfilePic': 'creator-avatar-file-id',
            'status': 'usable',
            'expiresAt': '2026-12-01T00:00:00.000Z',
            'maxUses': 10,
            'useCount': 3,
            'revokedAt': null,
          },
        ),
      );

      final preview = await repository.getPreview(token);

      expect(preview.organizationId, 'org-1');
      expect(preview.organizationName, 'Acme Co');
      expect(preview.description, 'Join us');
      expect(preview.coverPhotoUrl, 'https://example.com/cover.jpg');
      expect(preview.accessType, 'public');
      expect(preview.invitedByName, 'Creator User');
      expect(preview.invitedByProfilePic, 'creator-avatar-file-id');
      expect(preview.status, InviteLinkStatus.usable);
      expect(preview.expiresAt, DateTime.parse('2026-12-01T00:00:00.000Z'));
      expect(preview.maxUses, 10);
      expect(preview.useCount, 3);
      expect(preview.revokedAt, isNull);
      verify(() => apiClient.get(previewPath)).called(1);
    });

    test('parses a minimal preview payload with nulls', () async {
      when(() => apiClient.get(previewPath)).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: previewPath),
          statusCode: 200,
          data: {
            'organizationId': 'org-2',
            'organizationName': 'Beta Org',
            'accessType': 'private',
            'status': 'exhausted',
          },
        ),
      );

      final preview = await repository.getPreview(token);

      expect(preview.description, isNull);
      expect(preview.coverPhotoUrl, isNull);
      expect(preview.status, InviteLinkStatus.exhausted);
      expect(preview.expiresAt, isNull);
      expect(preview.maxUses, isNull);
      expect(preview.useCount, 0);
    });

    for (final entry
        in {
          'valid': InviteLinkStatus.usable,
          'usable': InviteLinkStatus.usable,
          'expired': InviteLinkStatus.expired,
          'revoked': InviteLinkStatus.revoked,
          'exhausted': InviteLinkStatus.exhausted,
          'not_found': InviteLinkStatus.notFound,
          'garbage': InviteLinkStatus.unknown,
        }.entries) {
      test('maps status "${entry.key}" to ${entry.value}', () async {
        when(() => apiClient.get(previewPath)).thenAnswer(
          (_) async => Response(
            requestOptions: RequestOptions(path: previewPath),
            statusCode: 200,
            data: {
              'organizationId': 'org-1',
              'organizationName': 'Acme Co',
              'accessType': 'public',
              'status': entry.key,
            },
          ),
        );

        final preview = await repository.getPreview(token);

        expect(preview.status, entry.value);
      });
    }

    test('maps a 404 to InviteLinkException(code: link_not_found)', () async {
      when(() => apiClient.get(previewPath)).thenThrow(
        _dioError(
          path: previewPath,
          statusCode: 404,
          data: {'code': 'link_not_found'},
        ),
      );

      await expectLater(
        repository.getPreview(token),
        throwsA(
          isA<InviteLinkException>().having(
            (e) => e.code,
            'code',
            'link_not_found',
          ),
        ),
      );
    });

    test(
      'maps a network error to InviteLinkException(code: network)',
      () async {
        when(() => apiClient.get(previewPath)).thenThrow(
          _dioError(path: previewPath, type: DioExceptionType.connectionError),
        );

        await expectLater(
          repository.getPreview(token),
          throwsA(
            isA<InviteLinkException>().having((e) => e.code, 'code', 'network'),
          ),
        );
      },
    );

    test('maps a timeout to InviteLinkException(code: network)', () async {
      when(() => apiClient.get(previewPath)).thenThrow(
        _dioError(path: previewPath, type: DioExceptionType.receiveTimeout),
      );

      await expectLater(
        repository.getPreview(token),
        throwsA(
          isA<InviteLinkException>().having((e) => e.code, 'code', 'network'),
        ),
      );
    });

    test(
      'surfaces a non-JSON String body as InviteLinkException, not a TypeError',
      () async {
        when(() => apiClient.get(previewPath)).thenAnswer(
          (_) async => Response(
            requestOptions: RequestOptions(path: previewPath),
            statusCode: 200,
            data: 'not json',
          ),
        );

        await expectLater(
          repository.getPreview(token),
          throwsA(
            isA<InviteLinkException>().having((e) => e.code, 'code', 'unknown'),
          ),
        );
      },
    );

    test(
      'surfaces a null body as InviteLinkException, not a TypeError',
      () async {
        when(() => apiClient.get(previewPath)).thenAnswer(
          (_) async => Response(
            requestOptions: RequestOptions(path: previewPath),
            statusCode: 200,
            data: null,
          ),
        );

        await expectLater(
          repository.getPreview(token),
          throwsA(
            isA<InviteLinkException>().having((e) => e.code, 'code', 'unknown'),
          ),
        );
      },
    );

    test(
      'surfaces a List body as InviteLinkException, not a TypeError',
      () async {
        when(() => apiClient.get(previewPath)).thenAnswer(
          (_) async => Response(
            requestOptions: RequestOptions(path: previewPath),
            statusCode: 200,
            data: <dynamic>[1, 2, 3],
          ),
        );

        await expectLater(
          repository.getPreview(token),
          throwsA(
            isA<InviteLinkException>().having((e) => e.code, 'code', 'unknown'),
          ),
        );
      },
    );

    test('decodes a valid JSON-encoded String body', () async {
      when(() => apiClient.get(previewPath)).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: previewPath),
          statusCode: 200,
          data: jsonEncode({
            'organizationId': 'org-3',
            'organizationName': 'Gamma Org',
            'accessType': 'public',
            'status': 'usable',
          }),
        ),
      );

      final preview = await repository.getPreview(token);

      expect(preview.organizationId, 'org-3');
      expect(preview.organizationName, 'Gamma Org');
      expect(preview.status, InviteLinkStatus.usable);
    });

    test('URL-encodes the token when building the request path', () async {
      const rawToken = 'tok with spaces/slash';
      final encodedPath =
          '/connection/invite-links/${Uri.encodeComponent(rawToken)}';

      when(() => apiClient.get(encodedPath)).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: encodedPath),
          statusCode: 200,
          data: {
            'organizationId': 'org-1',
            'organizationName': 'Acme Co',
            'accessType': 'public',
            'status': 'usable',
          },
        ),
      );

      await repository.getPreview(rawToken);

      verify(() => apiClient.get(encodedPath)).called(1);
    });
  });

  group('redeem', () {
    test('parses a happy-path redeem result', () async {
      when(() => apiClient.post(redeemPath)).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: redeemPath),
          statusCode: 200,
          data: {
            'outcome': 'joined',
            'organizationId': 'org-1',
            'memberId': 'member-1',
            'isJoined': true,
          },
        ),
      );

      final result = await repository.redeem(token);

      expect(result.outcome, 'joined');
      expect(result.organizationId, 'org-1');
      expect(result.memberId, 'member-1');
      expect(result.isJoined, isTrue);
      verify(() => apiClient.post(redeemPath)).called(1);
    });

    test('treats an already-a-member 2xx as idempotent success', () async {
      when(() => apiClient.post(redeemPath)).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: redeemPath),
          statusCode: 200,
          data: {
            'outcome': 'already_member',
            'organizationId': 'org-1',
            'isJoined': true,
          },
        ),
      );

      final result = await repository.redeem(token);

      expect(result.outcome, 'already_member');
      expect(result.isJoined, isTrue);
      expect(result.memberId, isNull);
    });

    test('maps a 404 to InviteLinkException(code: link_not_found)', () async {
      when(() => apiClient.post(redeemPath)).thenThrow(
        _dioError(
          path: redeemPath,
          statusCode: 404,
          data: {'code': 'link_not_found'},
        ),
      );

      await expectLater(
        repository.redeem(token),
        throwsA(
          isA<InviteLinkException>().having(
            (e) => e.code,
            'code',
            'link_not_found',
          ),
        ),
      );
    });

    for (final code in ['link_revoked', 'link_expired', 'link_exhausted']) {
      test(
        'maps a 409 with code "$code" to InviteLinkException(code: $code)',
        () async {
          when(() => apiClient.post(redeemPath)).thenThrow(
            _dioError(path: redeemPath, statusCode: 409, data: {'code': code}),
          );

          await expectLater(
            repository.redeem(token),
            throwsA(
              isA<InviteLinkException>().having((e) => e.code, 'code', code),
            ),
          );
        },
      );
    }

    test(
      'falls back to "unknown" for a 409 with no machine-readable code',
      () async {
        when(() => apiClient.post(redeemPath)).thenThrow(
          _dioError(
            path: redeemPath,
            statusCode: 409,
            data: {'detail': 'Conflict'},
          ),
        );

        await expectLater(
          repository.redeem(token),
          throwsA(
            isA<InviteLinkException>().having((e) => e.code, 'code', 'unknown'),
          ),
        );
      },
    );

    test(
      'maps a network/timeout DioException to InviteLinkException(code: network)',
      () async {
        when(() => apiClient.post(redeemPath)).thenThrow(
          _dioError(path: redeemPath, type: DioExceptionType.connectionTimeout),
        );

        await expectLater(
          repository.redeem(token),
          throwsA(
            isA<InviteLinkException>().having((e) => e.code, 'code', 'network'),
          ),
        );
      },
    );

    test(
      'surfaces a non-JSON String body as InviteLinkException, not a TypeError',
      () async {
        when(() => apiClient.post(redeemPath)).thenAnswer(
          (_) async => Response(
            requestOptions: RequestOptions(path: redeemPath),
            statusCode: 200,
            data: 'not json',
          ),
        );

        await expectLater(
          repository.redeem(token),
          throwsA(
            isA<InviteLinkException>().having((e) => e.code, 'code', 'unknown'),
          ),
        );
      },
    );

    test(
      'surfaces a null body as InviteLinkException, not a TypeError',
      () async {
        when(() => apiClient.post(redeemPath)).thenAnswer(
          (_) async => Response(
            requestOptions: RequestOptions(path: redeemPath),
            statusCode: 200,
            data: null,
          ),
        );

        await expectLater(
          repository.redeem(token),
          throwsA(
            isA<InviteLinkException>().having((e) => e.code, 'code', 'unknown'),
          ),
        );
      },
    );

    test('decodes a valid JSON-encoded String body', () async {
      when(() => apiClient.post(redeemPath)).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: redeemPath),
          statusCode: 200,
          data: jsonEncode({
            'outcome': 'joined',
            'organizationId': 'org-1',
            'memberId': 'member-1',
            'isJoined': true,
          }),
        ),
      );

      final result = await repository.redeem(token);

      expect(result.outcome, 'joined');
      expect(result.isJoined, isTrue);
    });
  });

  group('mintInviteLink', () {
    const orgId = 'org-1';
    const mintPath = '/connection/organizations/$orgId/invite-links';

    test('posts to the org path and parses the minted token', () async {
      when(() => apiClient.post(mintPath, data: any(named: 'data'))).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: mintPath),
          statusCode: 201,
          data: {
            'id': 'link-1',
            'organizationId': orgId,
            'token': 'tok_secret',
            'createdByUserId': 'user-1',
            'expiresAt': '2026-12-01T00:00:00.000Z',
            'maxUses': 5,
            'useCount': 0,
            'revokedAt': null,
            'createdAt': '2026-09-11T00:00:00.000Z',
          },
        ),
      );

      final minted = await repository.mintInviteLink(
        orgId,
        expiresAt: DateTime.parse('2026-12-01T00:00:00.000Z'),
        maxUses: 5,
      );

      expect(minted.id, 'link-1');
      expect(minted.token, 'tok_secret');
      expect(minted.maxUses, 5);
      expect(minted.useCount, 0);
      expect(minted.expiresAt, DateTime.parse('2026-12-01T00:00:00.000Z'));

      final captured =
          verify(
                () => apiClient.post(mintPath, data: captureAny(named: 'data')),
              ).captured.single
              as Map;
      expect(captured['maxUses'], 5);
      expect(captured['expiresAt'], '2026-12-01T00:00:00.000Z');
    });

    test('sends null expiresAt/maxUses for Never + Unlimited', () async {
      when(() => apiClient.post(mintPath, data: any(named: 'data'))).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: mintPath),
          statusCode: 201,
          data: {
            'id': 'link-2',
            'token': 'tok_2',
            'useCount': 0,
            'createdAt': '2026-09-11T00:00:00.000Z',
          },
        ),
      );

      final minted = await repository.mintInviteLink(orgId);

      expect(minted.maxUses, isNull);
      expect(minted.expiresAt, isNull);

      final captured =
          verify(
                () => apiClient.post(mintPath, data: captureAny(named: 'data')),
              ).captured.single
              as Map;
      expect(captured['maxUses'], isNull);
      expect(captured['expiresAt'], isNull);
    });

    test('maps a 403 to InviteLinkException(code: forbidden)', () async {
      when(() => apiClient.post(mintPath, data: any(named: 'data'))).thenThrow(
        _dioError(path: mintPath, statusCode: 403, data: {'code': 'forbidden'}),
      );

      await expectLater(
        repository.mintInviteLink(orgId),
        throwsA(
          isA<InviteLinkException>().having((e) => e.code, 'code', 'forbidden'),
        ),
      );
    });

    test(
      'maps a 404 to InviteLinkException(code: organization_not_found)',
      () async {
        when(
          () => apiClient.post(mintPath, data: any(named: 'data')),
        ).thenThrow(
          _dioError(
            path: mintPath,
            statusCode: 404,
            data: {'code': 'organization_not_found'},
          ),
        );

        await expectLater(
          repository.mintInviteLink(orgId),
          throwsA(
            isA<InviteLinkException>().having(
              (e) => e.code,
              'code',
              'organization_not_found',
            ),
          ),
        );
      },
    );
  });

  group('listInviteLinks', () {
    const orgId = 'org-1';
    const listPath = '/connection/organizations/$orgId/invite-links';

    Future<List<InviteLinkListItem>> listWith(List<dynamic> data) async {
      when(() => apiClient.get(listPath)).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: listPath),
          statusCode: 200,
          data: data,
        ),
      );
      return repository.listInviteLinks(orgId);
    }

    test('parses an array of list items', () async {
      final items = await listWith([
        {
          'id': 'l1',
          'token': 'tok_active',
          'useCount': 2,
          'maxUses': 10,
          'expiresAt': null,
          'revokedAt': null,
          'createdByUserId': 'u1',
          'createdAt': '2026-09-01T00:00:00.000Z',
        },
      ]);

      expect(items, hasLength(1));
      expect(items.first.id, 'l1');
      expect(items.first.token, 'tok_active');
      expect(items.first.useCount, 2);
      expect(items.first.maxUses, 10);
      expect(items.first.createdByUserId, 'u1');
    });

    test('parses an empty array', () async {
      final items = await listWith(const []);
      expect(items, isEmpty);
    });

    test('derives Active status', () async {
      final items = await listWith([
        {'id': 'l', 'useCount': 1, 'maxUses': 10, 'createdByUserId': 'u'},
      ]);
      expect(
        items.first.statusAt(DateTime.parse('2026-09-11T00:00:00.000Z')),
        InviteLinkListStatus.active,
      );
    });

    test('derives Expired status', () async {
      final items = await listWith([
        {
          'id': 'l',
          'useCount': 0,
          'expiresAt': '2026-01-01T00:00:00.000Z',
          'createdByUserId': 'u',
        },
      ]);
      expect(
        items.first.statusAt(DateTime.parse('2026-09-11T00:00:00.000Z')),
        InviteLinkListStatus.expired,
      );
    });

    test('derives Exhausted status', () async {
      final items = await listWith([
        {'id': 'l', 'useCount': 5, 'maxUses': 5, 'createdByUserId': 'u'},
      ]);
      expect(
        items.first.statusAt(DateTime.parse('2026-09-11T00:00:00.000Z')),
        InviteLinkListStatus.exhausted,
      );
    });

    test(
      'derives Revoked status, with revoked taking precedence over expired',
      () async {
        // Also expired and exhausted, but revoked wins.
        final items = await listWith([
          {
            'id': 'l',
            'useCount': 9,
            'maxUses': 5,
            'expiresAt': '2026-01-01T00:00:00.000Z',
            'revokedAt': '2026-02-01T00:00:00.000Z',
            'createdByUserId': 'u',
          },
        ]);
        expect(
          items.first.statusAt(DateTime.parse('2026-09-11T00:00:00.000Z')),
          InviteLinkListStatus.revoked,
        );
      },
    );

    test('maps a 403 to InviteLinkException(code: forbidden)', () async {
      when(() => apiClient.get(listPath)).thenThrow(
        _dioError(path: listPath, statusCode: 403, data: {'code': 'forbidden'}),
      );

      await expectLater(
        repository.listInviteLinks(orgId),
        throwsA(
          isA<InviteLinkException>().having((e) => e.code, 'code', 'forbidden'),
        ),
      );
    });

    test(
      'surfaces a non-list body as InviteLinkException, not a TypeError',
      () async {
        when(() => apiClient.get(listPath)).thenAnswer(
          (_) async => Response(
            requestOptions: RequestOptions(path: listPath),
            statusCode: 200,
            data: {'not': 'a list'},
          ),
        );

        await expectLater(
          repository.listInviteLinks(orgId),
          throwsA(
            isA<InviteLinkException>().having((e) => e.code, 'code', 'unknown'),
          ),
        );
      },
    );
  });

  group('revokeInviteLink', () {
    const orgId = 'org-1';
    const linkId = 'link-9';
    const revokePath = '/connection/organizations/$orgId/invite-links/$linkId';

    test('issues a DELETE to the link path', () async {
      when(() => apiClient.delete(revokePath)).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: revokePath),
          statusCode: 204,
        ),
      );

      await repository.revokeInviteLink(orgId, linkId);

      verify(() => apiClient.delete(revokePath)).called(1);
    });

    test('swallows a 404 as idempotent success', () async {
      when(() => apiClient.delete(revokePath)).thenThrow(
        _dioError(
          path: revokePath,
          statusCode: 404,
          data: {'code': 'link_not_found'},
        ),
      );

      await repository.revokeInviteLink(orgId, linkId); // does not throw
      verify(() => apiClient.delete(revokePath)).called(1);
    });

    test('maps a 403 to InviteLinkException(code: forbidden)', () async {
      when(() => apiClient.delete(revokePath)).thenThrow(
        _dioError(
          path: revokePath,
          statusCode: 403,
          data: {'code': 'forbidden'},
        ),
      );

      await expectLater(
        repository.revokeInviteLink(orgId, linkId),
        throwsA(
          isA<InviteLinkException>().having((e) => e.code, 'code', 'forbidden'),
        ),
      );
    });
  });
}
