// test/features/profile/verification_repository_bulk_test.dart
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:veryfyd/features/profile/repositories/verification_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  late MockApiClient apiClient;
  late VerificationRepository repository;

  setUp(() {
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    apiClient = MockApiClient();
    repository = VerificationRepository(apiClient: apiClient);
  });

  test('maps users to fully-verified booleans; unknown/partial => false', () async {
    when(() => apiClient.post('/verify/bulk', data: any(named: 'data'))).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(path: '/verify/bulk'),
        statusCode: 200,
        data: {
          'items': [
            {
              'user_id': 'u1',
              'is_passport_verified': 'VERIFIED',
              'is_selfie_verified': 'VERIFIED',
              'is_email_verified': 'VERIFIED',
            },
            {
              'user_id': 'u2',
              'is_passport_verified': 'VERIFIED',
              'is_selfie_verified': 'PENDING',
              'is_email_verified': 'VERIFIED',
            },
          ],
          'not_found_user_ids': ['u3'],
        },
      ),
    );

    final map = await repository.getBulkVerification(['u1', 'u2', 'u3']);

    expect(map['u1'], isTrue);
    expect(map['u2'], isFalse);
    expect(map['u3'] ?? false, isFalse);
  });

  test('chunks more than 100 ids into multiple calls', () async {
    when(() => apiClient.post('/verify/bulk', data: any(named: 'data'))).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(path: '/verify/bulk'),
        statusCode: 200,
        data: {'items': [], 'not_found_user_ids': []},
      ),
    );

    final ids = List.generate(150, (i) => 'u$i');
    await repository.getBulkVerification(ids);

    verify(() => apiClient.post('/verify/bulk', data: any(named: 'data'))).called(2);
  });

  test('returns empty map on failure (never throws)', () async {
    when(
      () => apiClient.post('/verify/bulk', data: any(named: 'data')),
    ).thenThrow(DioException(requestOptions: RequestOptions(path: '/verify/bulk')));

    final map = await repository.getBulkVerification(['u1']);

    expect(map, isEmpty);
  });

  test('empty input short-circuits with no network call', () async {
    final map = await repository.getBulkVerification([]);
    expect(map, isEmpty);
    verifyNever(() => apiClient.post(any(), data: any(named: 'data')));
  });
}
