import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/session_activity_service.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  late MockApiClient api;

  Response okResponse() =>
      Response(requestOptions: RequestOptions(path: '/auth/activity'), statusCode: 204);

  setUp(() {
    api = MockApiClient();
    when(() => api.post(any())).thenAnswer((_) async => okResponse());
    SharedPreferences.setMockInitialValues({'access_token': 'tok'});
  });

  test('posts to /auth/activity on first interaction', () async {
    final service = SessionActivityService(apiClient: api);
    await service.recordInteraction();
    verify(() => api.post('/auth/activity')).called(1);
  });

  test('throttles a second interaction within the window', () async {
    var t = DateTime(2026, 7, 3, 12, 0, 0);
    final service = SessionActivityService(
      apiClient: api,
      now: () => t,
      throttle: const Duration(seconds: 60),
    );
    await service.recordInteraction();
    t = t.add(const Duration(seconds: 30));
    await service.recordInteraction();
    verify(() => api.post('/auth/activity')).called(1);
  });

  test('allows again after the throttle window', () async {
    var t = DateTime(2026, 7, 3, 12, 0, 0);
    final service = SessionActivityService(
      apiClient: api,
      now: () => t,
      throttle: const Duration(seconds: 60),
    );
    await service.recordInteraction();
    t = t.add(const Duration(seconds: 61));
    await service.recordInteraction();
    verify(() => api.post('/auth/activity')).called(2);
  });

  test('skips when unauthenticated', () async {
    SharedPreferences.setMockInitialValues({});
    final service = SessionActivityService(apiClient: api);
    await service.recordInteraction();
    verifyNever(() => api.post(any()));
  });

  test('skips on an auth route', () async {
    final service = SessionActivityService(apiClient: api, isAuthRoute: () => true);
    await service.recordInteraction();
    verifyNever(() => api.post(any()));
  });

  test('swallows API errors', () async {
    when(
      () => api.post(any()),
    ).thenThrow(DioException(requestOptions: RequestOptions(path: '/auth/activity')));
    final service = SessionActivityService(apiClient: api);
    await service.recordInteraction(); // must not throw
    verify(() => api.post('/auth/activity')).called(1);
  });
}
