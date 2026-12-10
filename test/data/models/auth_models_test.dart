import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/data/models/auth_models.dart';

void main() {
  group('AuthCapabilities.fromJson', () {
    test('does not grant access when capability fields are missing', () {
      final capabilities = AuthCapabilities.fromJson(const {});

      expect(capabilities.canCreatePosts, isFalse);
      expect(capabilities.canViewNetworksAndGroups, isFalse);
      expect(capabilities.canViewPostsVideosPhotos, isFalse);
      expect(capabilities.canAddMinor, isFalse);
      expect(capabilities.hasFullUnlimitedSystemAccess, isFalse);
    });

    test('does not grant access when capability values are malformed', () {
      final capabilities = AuthCapabilities.fromJson(const {
        'can_create_posts': 'true',
        'can_view_networks_and_groups': 1,
        'can_view_posts_videos_photos': null,
        'can_add_minor': 'true',
        'has_full_unlimited_system_access': 'yes',
      });

      expect(capabilities.canCreatePosts, isFalse);
      expect(capabilities.canViewNetworksAndGroups, isFalse);
      expect(capabilities.canViewPostsVideosPhotos, isFalse);
      expect(capabilities.canAddMinor, isFalse);
      expect(capabilities.hasFullUnlimitedSystemAccess, isFalse);
    });

    test('keeps valid boolean can_add_minor values', () {
      final capabilities = AuthCapabilities.fromJson(const {
        'can_add_minor': true,
      });

      expect(capabilities.canAddMinor, isTrue);
    });

    test('parses and serializes the profile edit capability', () {
      final capabilities = AuthCapabilities.fromJson(const {
        'can_edit_public_profile': true,
      });

      expect(capabilities.canEditPublicProfile, isTrue);
      expect(capabilities.toJson()['can_edit_public_profile'], isTrue);
    });

    test('includes the profile edit capability in equality', () {
      expect(
        const AuthCapabilities(canEditPublicProfile: true),
        isNot(const AuthCapabilities(canEditPublicProfile: false)),
      );
    });
  });

  group('TokenValidationResponse.fromJson', () {
    test('does not validate malformed token validation responses', () {
      final response = TokenValidationResponse.fromJson(const {
        'isValid': 'true',
        'capabilities': 'not-a-map',
      });

      expect(response.isValid, isFalse);
      expect(response.capabilities.hasFullUnlimitedSystemAccess, isFalse);
    });

    test('supports top-level capability fields only when they are present', () {
      final response = TokenValidationResponse.fromJson(const {
        'isValid': true,
        'can_create_posts': true,
      });

      expect(response.isValid, isTrue);
      expect(response.capabilities.canCreatePosts, isTrue);
      expect(response.capabilities.canCreateGroups, isFalse);
    });

    test('recognizes a top-level profile edit capability', () {
      final response = TokenValidationResponse.fromJson(const {
        'isValid': true,
        'can_edit_public_profile': true,
      });

      expect(response.capabilities.canEditPublicProfile, isTrue);
    });

    test('derives profile edit access from level 4 when the capability is stale', () {
      final response = TokenValidationResponse.fromJson(const {
        'isValid': true,
        'user_level': 4,
        'capabilities': {
          'can_edit_public_profile': false,
        },
      });

      expect(response.capabilities.canEditPublicProfile, isTrue);
    });

    test('keeps levels 0 and 1 locked even when the capability payload is stale', () {
      final response = TokenValidationResponse.fromJson(const {
        'isValid': true,
        'user_level': 1,
        'capabilities': {
          'can_edit_public_profile': true,
        },
      });

      expect(response.capabilities.canEditPublicProfile, isFalse);
    });

    test(
      'treats a successful auth-service payload without an isValid field as valid',
      () {
        // GET /auth/validate-token returns raw JWT claims (sub, user_id, exp,
        // capabilities, ...) and NO isValid/valid field. A 200 carrying those
        // claims means the token is valid, so the app must not treat it as
        // logged-out on cold start.
        final response = TokenValidationResponse.fromJson(const {
          'sub': 'user@example.com',
          'user_id': '11111111-1111-1111-1111-111111111111',
          'user_level': 3,
          'title': 'Verified',
          'exp': 9999999999,
          'can_create_posts': true,
        });

        expect(response.isValid, isTrue);
        expect(response.capabilities.canCreatePosts, isTrue);
      },
    );

    test(
      'respects an explicit isValid: false even when claims are present',
      () {
        final response = TokenValidationResponse.fromJson(const {
          'sub': 'user@example.com',
          'user_id': '123',
          'exp': 9999999999,
          'isValid': false,
        });

        expect(response.isValid, isFalse);
      },
    );

    test('does not infer validity from a payload without session claims', () {
      final response = TokenValidationResponse.fromJson(const {'foo': 'bar'});

      expect(response.isValid, isFalse);
    });
  });
}
