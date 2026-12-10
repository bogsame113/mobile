import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';

void main() {
  test('parses isPrivateProfile from backend payload', () {
    final profile = UserFullProfile.fromJson({
      'id': 'user-1',
      'firstName': 'Joy',
      'lastName': 'Divina',
      'email': 'joy@example.com',
      'createdAt': '2026-07-21T00:00:00.000Z',
      'updatedAt': '2026-07-21T00:00:00.000Z',
      'profile': {
        'birthdate': '2000-01-01T00:00:00.000Z',
        'gender': 1,
        'isPrivateProfile': true,
      },
      'workplaces': [],
      'educationalBackgrounds': [],
      'contactInformations': [],
      'isVerified': true,
      'isBlocked': false,
      'reported': false,
      'isPrivateProfile': true,
    });

    expect(profile.isPrivateProfile, isTrue);
  });

  test('parses effective profile visibility from the backend payload', () {
    final profile = UserFullProfile.fromJson({
      'id': 'user-1',
      'profile': {'profileVisibility': 'FriendsOnly'},
      'workplaces': [],
      'educationalBackgrounds': [],
      'contactInformations': [],
    });

    expect(profile.effectiveProfileVisibility, ProfileVisibility.friendsOnly);
    expect(profile.profile?.profileVisibility, ProfileVisibility.friendsOnly);
  });

  group('canCreatePostsByVerification', () {
    UserFullProfile parse(Map<String, dynamic> verification) {
      return UserFullProfile.fromJson({
        'id': 'user-1',
        'workplaces': [],
        'educationalBackgrounds': [],
        'contactInformations': [],
        ...verification,
      });
    }

    test('allows posting without a verified passport', () {
      final profile = parse({
        'isVerified': false,
        'isEmailVerified': 'VERIFIED',
        'isSelfieVerified': 'VERIFIED',
        'isPassportVerified': 'NOT_YET_STARTED',
      });

      expect(profile.canCreatePostsByVerification, isTrue);
    });

    test('blocks posting when email is not verified', () {
      final profile = parse({
        'isEmailVerified': 'PENDING',
        'isSelfieVerified': 'VERIFIED',
      });

      expect(profile.canCreatePostsByVerification, isFalse);
    });

    test('blocks posting when selfie is not verified', () {
      final profile = parse({
        'isEmailVerified': 'VERIFIED',
        'isSelfieVerified': 'FAILED',
      });

      expect(profile.canCreatePostsByVerification, isFalse);
    });

    test('falls back to isVerified when per-check statuses are missing', () {
      expect(parse({'isVerified': true}).canCreatePostsByVerification, isTrue);
      expect(parse({'isVerified': false}).canCreatePostsByVerification, isFalse);
    });

    test('keeps the statuses through a toJson round trip', () {
      final profile = parse({
        'isEmailVerified': 'VERIFIED',
        'isSelfieVerified': 'VERIFIED',
      });

      final restored = UserFullProfile.fromJson(profile.toJson());

      expect(restored.canCreatePostsByVerification, isTrue);
    });
  });
}
