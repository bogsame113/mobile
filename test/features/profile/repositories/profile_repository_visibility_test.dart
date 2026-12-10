import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

class MockImageRepository extends Mock implements ImageRepository {}

void main() {
  late MockApiClient apiClient;
  late ProfileRepository repository;

  setUp(() {
    apiClient = MockApiClient();
    repository = ProfileRepository(
      apiClient: apiClient,
      imageRepository: MockImageRepository(),
    );
  });

  test('requests public preview from the exact legacy route', () async {
    when(
      () => apiClient.get(
        '/profile/current-user/view-profile-as',
        queryParameters: {'audience': 'public'},
      ),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(
          path: '/profile/current-user/view-profile-as',
        ),
        statusCode: 200,
        data: {
          'audience': 'public',
          'effectiveVisibility': 'FriendsOnly',
          'profile': {
            'id': 'user-1',
            'workplaces': [],
            'educationalBackgrounds': [],
            'contactInformations': [],
            'isPrivateProfile': true,
          },
        },
      ),
    );

    final preview = await repository.getProfilePreview(
      ProfilePreviewAudience.public,
    );

    expect(preview.audience, ProfilePreviewAudience.public);
    expect(preview.effectiveVisibility, ProfileVisibility.friendsOnly);
    expect(preview.profile.isPrivateProfile, isTrue);
    verify(
      () => apiClient.get(
        '/profile/current-user/view-profile-as',
        queryParameters: {'audience': 'public'},
      ),
    ).called(1);
  });

  test('sends the canonical visibility when updating a profile', () async {
    when(
      () => apiClient.put(
        '/profile/current-user/update-current-user-profile',
        data: any(named: 'data'),
      ),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(
          path: '/profile/current-user/update-current-user-profile',
        ),
        statusCode: 200,
      ),
    );

    await repository.updateProfile(
      UserProfile(profileVisibility: ProfileVisibility.friendsOnly),
    );

    final captured =
        verify(
              () => apiClient.put(
                '/profile/current-user/update-current-user-profile',
                data: captureAny(named: 'data'),
              ),
            ).captured.single
            as String;
    expect(jsonDecode(captured)['profileVisibility'], 'FriendsOnly');
  });

  test('omits visibility when updating a profile without one', () async {
    when(
      () => apiClient.put(
        '/profile/current-user/update-current-user-profile',
        data: any(named: 'data'),
      ),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(
          path: '/profile/current-user/update-current-user-profile',
        ),
        statusCode: 200,
      ),
    );

    await repository.updateProfile(UserProfile(userName: 'joy'));

    final captured =
        verify(
              () => apiClient.put(
                '/profile/current-user/update-current-user-profile',
                data: captureAny(named: 'data'),
              ),
            ).captured.single
            as String;
    expect(jsonDecode(captured), isNot(contains('profileVisibility')));
  });
}
