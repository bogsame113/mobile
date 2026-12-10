// test/features/group/group_repository_analytics_test.dart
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

  Response<dynamic> jsonResponse(String path, int status, dynamic data) => Response(
    requestOptions: RequestOptions(path: path),
    statusCode: status,
    data: data,
  );

  DioException dioError(String path, int status) {
    final ro = RequestOptions(path: path);
    return DioException(
      requestOptions: ro,
      response: Response(requestOptions: ro, statusCode: status),
    );
  }

  group('getMemberGrowth', () {
    const path = '/connection/organizations/g1/analytics/member-growth';

    test('parses MemberGrowthAnalytics on 200', () async {
      when(
        () => apiClient.get(
          path,
          queryParameters: {'windowDays': '90', 'granularity': 'weekly'},
        ),
      ).thenAnswer(
        (_) async => jsonResponse(path, 200, {
          'organizationId': 'g1',
          'generatedAt': '2026-06-16T08:00:00Z',
          'windowDays': 90,
          'granularity': 'weekly',
          'totalMembers': 128,
          'newMembersInWindow': 34,
          'growthRatePct': 36.2,
          'series': [
            {'periodStart': '2026-03-01', 'newMembers': 5, 'cumulativeMembers': 99},
          ],
        }),
      );

      final result = await repository.getMemberGrowth(groupId: 'g1');

      expect(result, isNotNull);
      expect(result!.totalMembers, 128);
      expect(result.series.single.newMembers, 5);
    });

    test('returns null on 503', () async {
      when(
        () => apiClient.get(
          path,
          queryParameters: {'windowDays': '90', 'granularity': 'weekly'},
        ),
      ).thenThrow(dioError(path, 503));

      expect(await repository.getMemberGrowth(groupId: 'g1'), isNull);
    });

    test('throws GroupNetworkException on 500', () async {
      when(
        () => apiClient.get(
          path,
          queryParameters: {'windowDays': '90', 'granularity': 'weekly'},
        ),
      ).thenThrow(dioError(path, 500));

      expect(
        () => repository.getMemberGrowth(groupId: 'g1'),
        throwsA(isA<GroupNetworkException>()),
      );
    });
  });

  group('getGroupEngagement', () {
    const path = '/post/posts/groups/g1/analytics/engagement';

    test('parses GroupEngagementAnalytics on 200', () async {
      when(
        () => apiClient.get(path, queryParameters: {'windowDays': '90'}),
      ).thenAnswer(
        (_) async => jsonResponse(path, 200, {
          'groupId': 'g1',
          'generatedAt': '2026-06-16T08:00:00Z',
          'windowDays': 90,
          'totalPosts': 240,
          'totalReactions': 1820,
          'totalComments': 540,
          'totalViews': 30210,
          'avgEngagementPerPost': 9.8,
          'activeAuthors': 22,
          'trend': [
            {'periodStart': '2026-03-01', 'posts': 12, 'reactions': 90, 'comments': 30},
          ],
        }),
      );

      final result = await repository.getGroupEngagement(groupId: 'g1');

      expect(result, isNotNull);
      expect(result!.totalPosts, 240);
      expect(result.trend.single.reactions, 90);
    });

    test('returns null on 503', () async {
      when(
        () => apiClient.get(path, queryParameters: {'windowDays': '90'}),
      ).thenThrow(dioError(path, 503));

      expect(await repository.getGroupEngagement(groupId: 'g1'), isNull);
    });

    test('throws GroupNetworkException on 500', () async {
      when(
        () => apiClient.get(path, queryParameters: {'windowDays': '90'}),
      ).thenThrow(dioError(path, 500));

      expect(
        () => repository.getGroupEngagement(groupId: 'g1'),
        throwsA(isA<GroupNetworkException>()),
      );
    });
  });

  group('getGroupTrust', () {
    const path = '/connection/organizations/g1/analytics/trust';

    test('parses GroupTrustAnalytics on 200', () async {
      when(() => apiClient.get(path)).thenAnswer(
        (_) async => jsonResponse(path, 200, {
          'organizationId': 'g1',
          'generatedAt': '2026-06-16T08:00:00Z',
          'memberCount': 128,
          'verifiedMemberCount': 86,
          'trustScorePct': 67.2,
          'partial': false,
          'breakdown': {'emailVerified': 110, 'identityVerified': 86, 'unverified': 18},
        }),
      );

      final result = await repository.getGroupTrust(groupId: 'g1');

      expect(result, isNotNull);
      expect(result!.trustScorePct, 67.2);
      expect(result.breakdown.identityVerified, 86);
    });

    test('returns null on 503', () async {
      when(() => apiClient.get(path)).thenThrow(dioError(path, 503));

      expect(await repository.getGroupTrust(groupId: 'g1'), isNull);
    });

    test('throws GroupNetworkException on 500', () async {
      when(() => apiClient.get(path)).thenThrow(dioError(path, 500));

      expect(
        () => repository.getGroupTrust(groupId: 'g1'),
        throwsA(isA<GroupNetworkException>()),
      );
    });
  });
}
