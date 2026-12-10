import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';
import 'package:veryfyd/data/models/user_contact_information.dart';
import 'package:veryfyd/data/models/user_education_background.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/models/user_workplace.dart';
import 'package:veryfyd/features/profile/models/profile_preview.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/session_cleanup.dart';

class ProfileRepository {
  final ApiClient _apiClient;
  final ImageRepository _imageRepository;
  String _url(String endpoint) => '/profile/current-user/$endpoint';

  ProfileRepository({ApiClient? apiClient, ImageRepository? imageRepository})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>(),
      _imageRepository = imageRepository ?? GetIt.instance<ImageRepository>() {
    // A static method is one function however many repositories register it.
    SessionCleanup.register(invalidateCurrentProfile);
  }

  /// The signed-in user's own profile, read a moment ago. The user id, the
  /// name and the picture are each asked for from this one endpoint, by every
  /// comment box and comment that opens, one call after the other; so a copy
  /// younger than [currentProfileTtl] answers them. It is kept per client (a
  /// test with its own client has its own copy), dropped when the user edits
  /// their profile and when the session ends.
  static const Duration currentProfileTtl = Duration(seconds: 30);
  static final Expando<_CurrentProfileCopy> _currentProfileCopies =
      Expando<_CurrentProfileCopy>('currentProfile');
  static int _currentProfileEpoch = 0;

  static void invalidateCurrentProfile() => _currentProfileEpoch++;

  /// An edit drops the copy when it starts and again when it ends: a read that
  /// began while the edit was on its way would otherwise be kept with the old
  /// values for the whole [currentProfileTtl].
  Future<T> _editing<T>(Future<T> Function() edit) async {
    invalidateCurrentProfile();
    try {
      return await edit();
    } finally {
      invalidateCurrentProfile();
    }
  }

  Future<Map<String, dynamic>> getCurrentUserProfile() async {
    final copy = _currentProfileCopies[_apiClient];
    if (copy != null &&
        copy.epoch == _currentProfileEpoch &&
        DateTime.now().difference(copy.at) < currentProfileTtl) {
      return copy.data;
    }

    try {
      final epoch = _currentProfileEpoch;
      final response = await _apiClient.get(
        '/profile/current-user/get-full-profile',
      );

      if (response.statusCode == 200) {
        final data = response.data;
        if (data is Map<String, dynamic>) {
          _currentProfileCopies[_apiClient] = _CurrentProfileCopy(
            data,
            DateTime.now(),
            epoch,
          );
        }
        return data;
      } else {
        throw Exception('Failed to load profile: ${response.statusCode}');
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw Exception('Authentication required. Please log in again.');
      }
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error processing profile data: $e');
    }
  }

  Future<String?> getUserProfilePicture() async {
    try {
      final userData = await getCurrentUserProfile();

      // Check for profile picture in the profile object
      if (userData['profile'] != null && userData['profile'] is Map) {
        final profile = userData['profile'] as Map<String, dynamic>;

        if (profile.containsKey('profilePic') &&
            (profile['profilePic'] != null &&
                (profile['profilePic'] as String).isNotEmpty)) {
          final fileId = profile['profilePic'] as String;
          final imageModel = await _imageRepository.getImageFileUrl(
            'user',
            fileId,
          );
          return imageModel.imageUrl;
        }
      }

      // Fallback to top-level profilePic if available
      if (userData.containsKey('profilePic') &&
          (userData['profilePic'] != null &&
              (userData['profilePic'] as String).isNotEmpty)) {
        final fileId = userData['profilePic'] as String;
        final imageModel = await _imageRepository.getImageFileUrl(
          'user',
          fileId,
        );
        return imageModel.imageUrl;
      }

      return null;
    } catch (e) {
      return null;
    }
  }

  // Get the full name of the current user
  Future<String> getUserFullName() async {
    try {
      final userData = await getCurrentUserProfile();
      final firstName = userData['firstName'] as String? ?? '';
      final lastName = userData['lastName'] as String? ?? '';

      return '$firstName $lastName'.trim();
    } catch (e) {
      return '';
    }
  }

  // Get username if available
  Future<String?> getUserName() async {
    try {
      final userData = await getCurrentUserProfile();

      if (userData['profile'] != null && userData['profile'] is Map) {
        final profile = userData['profile'] as Map<String, dynamic>;
        return profile['userName'] as String?;
      }

      return null;
    } catch (e) {
      return null;
    }
  }

  // Get the userId of the current user
  Future<String?> getUserId() async {
    try {
      final userData = await getCurrentUserProfile();

      if (userData.containsKey('id') && userData['id'] != null) {
        return userData['id'] as String;
      }

      return null;
    } catch (e) {
      return null;
    }
  }

  Future<UserFullProfile?> getFullProfile() async {
    final response = await _apiClient.get(_url('get-full-profile'));
    if (response.statusCode == 200) {
      return UserFullProfile.fromJson(response.data);
    }
    return null;
  }

  Future<UserProfile?> getUserProfile() async {
    final response = await _apiClient.get(_url('get-user-profile'));
    if (response.statusCode == 200) {
      return UserProfile.fromJson(response.data);
    }
    return null;
  }

  Future<ProfilePreview> getProfilePreview(
    ProfilePreviewAudience audience,
  ) async {
    final response = await _apiClient.get(
      _url('view-profile-as'),
      queryParameters: {'audience': audience.apiValue},
    );
    return ProfilePreview.fromJson(
      Map<String, dynamic>.from(response.data as Map),
    );
  }

  Future<List<UserContactInformation>> getContactInformation() async {
    final response = await _apiClient.get(_url('get-contact-information'));
    return (response.data as List)
        .map((e) => UserContactInformation.fromJson(e))
        .toList();
  }

  Future<List<UserEducationBackground>> getEducationalBackground() async {
    final response = await _apiClient.get(_url('get-educational-background'));
    return (response.data as List)
        .map((e) => UserEducationBackground.fromJson(e))
        .toList();
  }

  Future<List<UserWorkplace>> getWorkplace() async {
    final response = await _apiClient.get(_url('get-workplace'));
    return (response.data as List)
        .map((e) => UserWorkplace.fromJson(e))
        .toList();
  }

  Future<bool> updateProfile(UserProfile profile) => _editing(() async {
    final response = await _apiClient.put(
      _url('update-current-user-profile'),
      data: jsonEncode(profile.toJson()),
    );
    return response.statusCode == 200;
  });

  Future<bool> updateNicknamePreference(bool useNickname) => _editing(() async {
    final response = await _apiClient.put(
      _url('use-nickname'),
      data: {'useNickname': useNickname},
    );
    return response.statusCode == 200;
  });

  Future<bool> updateContact(UserContactInformation contact) => _editing(() async {
    final response = await _apiClient.put(
      _url('update-current-user-contact'),
      data: jsonEncode(contact.toJson()),
    );
    return response.statusCode == 200;
  });

  Future<UserEducationBackground?> updateEducation(
    UserEducationBackground education,
  ) => _editing(() async {
    final response = await _apiClient.put(
      _url('update-current-user-education'),
      data: jsonEncode(education.toJson()),
    );
    final data =
        response.data is String ? jsonDecode(response.data) : response.data;
    if (response.statusCode == 200 && data is Map) {
      return UserEducationBackground.fromJson(Map<String, dynamic>.from(data));
    }
    return null;
  });

  Future<UserWorkplace?> updateWorkplace(UserWorkplace workplace) => _editing(() async {
    try {
      final workplaceJson = workplace.toJson();

      // Remove null date fields to avoid conversion issues
      if (workplaceJson['TimeTo'] == null) {
        workplaceJson.remove('TimeTo');
      }
      if (workplaceJson['TimeFrom'] == null) {
        workplaceJson.remove('TimeFrom');
      }

      final response = await _apiClient.put(
        _url('update-current-user-workplace'),
        data: jsonEncode(workplaceJson),
      );

      final data =
          response.data is String ? jsonDecode(response.data) : response.data;
      if (response.statusCode == 200 && data is Map) {
        return UserWorkplace.fromJson(Map<String, dynamic>.from(data));
      }
      return null;
    } catch (e) {
      rethrow;
    }
  });

  Future<List<dynamic>> searchByName(
    String searchTerm, {
    int pageNumber = 1,
    int pageSize = 10,
    bool verifiedUsersOnly = false,
  }) async {
    final uri = _url('search-user-by-name');
    Map<String, dynamic>? queryParams = {
      'searchTerm': searchTerm,
      'pageNumber': pageNumber.toString(),
      'pageSize': pageSize.toString(),
      if (verifiedUsersOnly) 'verifiedUsersOnly': 'true',
    };
    final response = await _apiClient.get(uri, queryParameters: queryParams);
    // Handle both String and already-decoded response
    final data =
        response.data is String ? jsonDecode(response.data) : response.data;
    // API returns paginated response with 'items' array
    if (data is Map<String, dynamic> && data['items'] is List) {
      return data['items'] as List;
    }
    return data is List ? data : [];
  }

  Future<dynamic> searchById(String userId) async {
    final uri = _url('search-user-by-id');
    Map<String, dynamic>? queryParams = {'userId': userId};
    final response = await _apiClient.get(uri, queryParameters: queryParams);
    return jsonDecode(response.data);
  }

  /// Whether the signed-in user can open [userId]'s profile. Private/minor
  /// profiles still count as [ProfileAccess.available]: the page shows the
  /// locked card for them. Other failures (offline, 5xx) are rethrown.
  ///
  /// The profile read for the check comes back too, so the page can show it
  /// without asking `search-user-by-id` a second time.
  Future<({ProfileAccess access, UserFullProfile? profile})> checkProfileAccess(
    String userId,
  ) async {
    final Response<dynamic> response;
    try {
      response = await _apiClient.get(
        _url('search-user-by-id'),
        queryParameters: {'userId': userId},
      );
    } on DioException catch (e) {
      switch (e.response?.statusCode) {
        // ApiClient first treats a 401 as an expired token: it refreshes and
        // replays once. Only a 401 on that replay means blocked; one without
        // a replay is a refresh that failed, so the answer is unknown.
        case 401 when e.requestOptions.extra['authRetried'] == true:
        case 404:
          return (access: ProfileAccess.unavailable, profile: null);
        case 403:
          return (access: ProfileAccess.notAllowed, profile: null);
        default:
          rethrow;
      }
    }
    UserFullProfile? profile;
    try {
      final data =
          response.data is String ? jsonDecode(response.data) : response.data;
      if (data is Map) {
        profile = UserFullProfile.fromJson(Map<String, dynamic>.from(data));
      }
    } catch (_) {
      // Unreadable body: still allowed; the page fetches the profile itself.
    }
    return (access: ProfileAccess.available, profile: profile);
  }

  Future<UserFullProfile?> getUserById(String userId) async {
    try {
      final uri = _url('search-user-by-id');
      Map<String, dynamic>? queryParams = {'userId': userId};
      final response = await _apiClient.get(uri, queryParameters: queryParams);

      if (response.statusCode == 200) {
        final responseData =
            response.data is String ? jsonDecode(response.data) : response.data;
        return UserFullProfile.fromJson(responseData);
      } else {
        throw Exception('Failed to load user profile: ${response.statusCode}');
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw Exception('Authentication required. Please log in again.');
      } else if (e.response?.statusCode == 404) {
        throw Exception('User not found.');
      }
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error processing user profile data: $e');
    }
  }

  Future<void> blockUser(String userId) async {
    try {
      await _apiClient.post(
        '/connection/block-users/block',
        data: {'blockedUserId': userId},
      );
    } on DioException catch (e) {
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error blocking user: $e');
    }
  }

  Future<void> reportUser(String userId, {String? reason}) async {
    try {
      final payload = <String, dynamic>{};
      final trimmedReason = reason?.trim();
      if (trimmedReason != null && trimmedReason.isNotEmpty) {
        payload['reason'] = trimmedReason;
      }

      final response = await _apiClient.post(
        '/profile/users/$userId/report',
        data: payload.isEmpty ? null : payload,
      );

      if (response.statusCode != 200 && response.statusCode != 201) {
        throw Exception('Failed to report user: ${response.statusCode}');
      }
    } on DioException catch (e) {
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error reporting user: $e');
    }
  }
}

class _CurrentProfileCopy {
  _CurrentProfileCopy(this.data, this.at, this.epoch);

  final Map<String, dynamic> data;
  final DateTime at;
  final int epoch;
}

/// Result of [ProfileRepository.checkProfileAccess].
enum ProfileAccess {
  available,

  /// Blocked (401) or gone (404).
  unavailable,

  /// The viewer's account may not view other profiles (403).
  notAllowed,
}
