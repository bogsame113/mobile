import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/profile/models/profile_preview.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';

void main() {
  group('ProfileVisibility', () {
    test('uses canonical backend values', () {
      expect(ProfileVisibility.public.apiValue, 'Public');
      expect(ProfileVisibility.friendsOnly.apiValue, 'FriendsOnly');
      expect(ProfileVisibility.private.apiValue, 'Private');
      expect(
        ProfileVisibility.fromApi('FriendsOnly'),
        ProfileVisibility.friendsOnly,
      );
    });

    test('defaults missing and unknown backend values to public', () {
      expect(ProfileVisibility.fromApi(null), ProfileVisibility.public);
      expect(ProfileVisibility.fromApi('Unknown'), ProfileVisibility.public);
    });
  });

  test('profile preview parses the typed backend envelope', () {
    final preview = ProfilePreview.fromJson({
      'audience': 'friend',
      'effectiveVisibility': 'Private',
      'profile': {
        'id': 'user-1',
        'firstName': 'Joy',
        'lastName': 'Divina',
        'email': 'joy@example.com',
        'createdAt': '2026-08-11T00:00:00.000Z',
        'updatedAt': '2026-08-11T00:00:00.000Z',
        'profile': {'userName': 'joy', 'profileVisibility': 'Private'},
        'profileVisibility': 'Private',
        'workplaces': [],
        'educationalBackgrounds': [],
        'contactInformations': [],
        'isPrivateProfile': false,
      },
    });

    expect(preview.audience, ProfilePreviewAudience.friend);
    expect(preview.effectiveVisibility, ProfileVisibility.private);
    expect(preview.profile.id, 'user-1');
    expect(
      preview.profile.effectiveProfileVisibility,
      ProfileVisibility.private,
    );
  });
}
