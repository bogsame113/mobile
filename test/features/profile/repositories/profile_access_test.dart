import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/profile/repositories/prefetched_profile_repository.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

class MockImageRepository extends Mock implements ImageRepository {}

void main() {
  const userId = '28db8e2b-11fe-4a82-aa41-d1b2293e710f';
  late MockApiClient apiClient;
  late ProfileRepository repository;

  setUp(() {
    apiClient = MockApiClient();
    repository = ProfileRepository(
      apiClient: apiClient,
      imageRepository: MockImageRepository(),
    );
  });

  // replayed: ApiClient already refreshed the token and replayed the request
  // (it marks that with extra['authRetried']), as it does for every 401.
  void respondWith(int status, {Object data = '{}', bool replayed = true}) {
    final options = RequestOptions(
      path: '/search-user-by-id',
      extra: {if (replayed) 'authRetried': true},
    );
    when(
      () => apiClient.get(
        any(),
        queryParameters: any(named: 'queryParameters'),
      ),
    ).thenAnswer((_) async {
      final response = Response<dynamic>(
        requestOptions: options,
        statusCode: status,
        data: data,
      );
      if (status >= 400) {
        throw DioException(requestOptions: options, response: response);
      }
      return response;
    });
  }

  test('200 (including private/minor profiles) is available', () async {
    respondWith(200);
    expect(
      (await repository.checkProfileAccess(userId)).access,
      ProfileAccess.available,
    );
    verify(
      () => apiClient.get(
        '/profile/current-user/search-user-by-id',
        queryParameters: {'userId': userId},
      ),
    ).called(1);
  });

  test('blocked (401) and missing (404) are unavailable', () async {
    respondWith(401);
    expect(
      (await repository.checkProfileAccess(userId)).access,
      ProfileAccess.unavailable,
    );
    respondWith(404);
    expect(
      (await repository.checkProfileAccess(userId)).access,
      ProfileAccess.unavailable,
    );
  });

  test('a 401 whose token refresh failed is not taken for blocked', () async {
    respondWith(401, replayed: false);
    expect(
      () => repository.checkProfileAccess(userId),
      throwsA(isA<DioException>()),
    );
  });

  test('403 means the account may not view other profiles', () async {
    respondWith(403);
    expect(
      (await repository.checkProfileAccess(userId)).access,
      ProfileAccess.notAllowed,
    );
  });

  test('server errors are rethrown', () async {
    respondWith(500);
    expect(
      () => repository.checkProfileAccess(userId),
      throwsA(isA<DioException>()),
    );
  });

  test('the profile read for the check is handed back', () async {
    respondWith(200, data: '{"id": "$userId", "firstName": "Ana"}');
    final result = await repository.checkProfileAccess(userId);
    expect(result.access, ProfileAccess.available);
    expect(result.profile?.id, userId);
    expect(result.profile?.firstName, 'Ana');
  });

  test('an unreadable body is still available, without a profile', () async {
    respondWith(200, data: 'not json');
    final result = await repository.checkProfileAccess(userId);
    expect(result.access, ProfileAccess.available);
    expect(result.profile, isNull);
  });

  test('the page reuses the checked profile once, then asks the server',
      () async {
    respondWith(200, data: '{"id": "$userId", "firstName": "Ana"}');
    final checked = await repository.checkProfileAccess(userId);
    final pageRepository = PrefetchedProfileRepository(
      userId: userId,
      profile: checked.profile!,
      apiClient: apiClient,
      imageRepository: MockImageRepository(),
    );

    // Opening the page: no second search-user-by-id.
    expect((await pageRepository.getUserById(userId))?.firstName, 'Ana');
    verify(
      () => apiClient.get(any(), queryParameters: any(named: 'queryParameters')),
    ).called(1);

    // A refresh goes to the server again.
    await pageRepository.getUserById(userId);
    verify(
      () => apiClient.get(any(), queryParameters: any(named: 'queryParameters')),
    ).called(1);
  });
}
