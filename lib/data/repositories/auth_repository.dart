import 'package:dio/dio.dart';
import 'dart:convert';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/api/api_client.dart';
import '../../core/api/session_cleanup.dart';
import '../../features/post/repositories/post_repository.dart';
import '../../shared/media/feed_video_controller_cache.dart';
import '../../shared/media/repositories/multimedia_repository.dart';
import '../models/auth_models.dart';

class AuthRepository {
  final ApiClient _apiClient;
  static const String _accessTokenKey = 'access_token';
  static const String _refreshTokenKey = 'refresh_token';
  static const String _capabilitiesKey = SessionCleanup.authCapabilitiesKey;

  AuthRepository({ApiClient? apiClient}) : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  Future<bool> login(String email, String password) async {
    try {
      final request = LoginRequest(email: email, password: password);
      final response = await _apiClient.post('/auth/login', data: request.toJson());

      final cookies = response.headers.map['set-cookie'];

      if (cookies != null && cookies.isNotEmpty) {
        await _saveCookies(cookies);
        return true;
      }
      if (response.data is Map && response.data.containsKey('access_token')) {
        await _saveTokensFromJson(response.data);
        return true;
      }

      return false;
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;

      if (statusCode == 401) {
        throw AuthException('Invalid credentials', statusCode: 401);
      }

      // A deactivated account whose password checked out answers 409. The 409 is
      // raised only after the password is verified, so it is safe to be specific.
      // Branch on the machine-readable `code`, never the `detail` display copy.
      if (statusCode == 409) {
        final deactivated = _asAccountDeactivated(e.response?.data);
        if (deactivated != null) {
          throw deactivated;
        }
      }

      if (statusCode != null && statusCode >= 500) {
        throw AuthException(
          'The server is temporarily unavailable. Please try again later.',
          statusCode: statusCode,
        );
      }

      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        throw AuthException('Connection timeout. Please try again.', statusCode: statusCode);
      }

      if (e.type == DioExceptionType.connectionError || e.type == DioExceptionType.unknown) {
        throw AuthException(
          'Unable to reach the server. Check your backend connection and try again.',
          statusCode: statusCode,
        );
      }

      throw AuthException(
        _extractErrorMessage(e.response?.data) ?? e.message ?? 'Login failed',
        statusCode: statusCode,
      );
    } catch (e) {
      throw AuthException(e.toString());
    }
  }

  /// Reads a login `409` body and returns an [AccountDeactivatedException] only
  /// when it is the deactivated-account contract: `code == account_deactivated`
  /// AND a usable `reactivation_token`. Anything else returns `null` so the
  /// caller falls through to ordinary error handling.
  AccountDeactivatedException? _asAccountDeactivated(dynamic data) {
    if (data is! Map) {
      return null;
    }

    if (data['code'] != 'account_deactivated') {
      return null;
    }

    final token = data['reactivation_token'];
    if (token is! String || token.trim().isEmpty) {
      return null;
    }

    return AccountDeactivatedException(
      _extractErrorMessage(data) ??
          'This account is deactivated. Reactivate it to carry on where you left off.',
      reactivationToken: token,
    );
  }

  /// Reactivates a soft-deleted account using the single-use [reactivationToken]
  /// handed back by login's `409`. Returns the same session shape as [login] and
  /// honours the `x-client-app` header the same way (it rides on the shared Dio
  /// options), so success lands the caller in a fully authenticated state via
  /// the ordinary login success path.
  ///
  /// `/auth/reactivate` is deliberately **not** gated by
  /// `AUTH_ACCOUNT_DEACTIVATION_ENABLED`, so this keeps working with the pilot
  /// flag off.
  ///
  /// The token is a credential: it is passed straight through to the request and
  /// never written to storage or logs. On an expired or already-used token the
  /// server answers `401`/`409`; this throws [AuthException] with that status so
  /// the caller can route the user back to login for a fresh one rather than
  /// leaving a dead token in a stuck dialog.
  Future<bool> reactivateAccount(String reactivationToken) async {
    try {
      final response = await _apiClient.post(
        '/auth/reactivate',
        data: {'reactivation_token': reactivationToken},
      );

      final cookies = response.headers.map['set-cookie'];
      if (cookies != null && cookies.isNotEmpty) {
        await _saveCookies(cookies);
        return true;
      }
      if (response.data is Map && response.data.containsKey('access_token')) {
        await _saveTokensFromJson(response.data);
        return true;
      }

      return false;
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;

      if (statusCode == 401 || statusCode == 409 || statusCode == 410) {
        throw AuthException(
          'This reactivation link has expired. Please sign in again to get a fresh one.',
          statusCode: statusCode,
        );
      }

      if (statusCode != null && statusCode >= 500) {
        throw AuthException(
          'The server is temporarily unavailable. Please try again later.',
          statusCode: statusCode,
        );
      }

      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        throw AuthException('Connection timeout. Please try again.', statusCode: statusCode);
      }

      if (e.type == DioExceptionType.connectionError || e.type == DioExceptionType.unknown) {
        throw AuthException(
          'Unable to reach the server. Check your connection and try again.',
          statusCode: statusCode,
        );
      }

      throw AuthException(
        _extractErrorMessage(e.response?.data) ?? e.message ?? 'Failed to reactivate account',
        statusCode: statusCode,
      );
    } catch (e) {
      throw AuthException('Failed to reactivate account: $e');
    }
  }

  String? _extractErrorMessage(dynamic data) {
    if (data is Map) {
      for (final key in const ['message', 'detail', 'error']) {
        final value = data[key];
        if (value is String && value.trim().isNotEmpty) {
          return value.trim();
        }
      }
    }

    if (data is String && data.trim().isNotEmpty) {
      return data.trim();
    }

    return null;
  }

  Future<void> _saveCookies(List<String> cookies) async {
    final prefs = await SharedPreferences.getInstance();
    String? accessToken;
    String? refreshToken;

    for (final cookie in cookies) {
      if (cookie.contains('access_token=')) {
        accessToken = _extractTokenFromCookie(cookie, 'access_token=');
      } else if (cookie.contains('refresh_token=')) {
        refreshToken = _extractTokenFromCookie(cookie, 'refresh_token=');
      }
    }

    if (accessToken != null) {
      await prefs.setString(_accessTokenKey, accessToken);
    }

    if (refreshToken != null) {
      await prefs.setString(_refreshTokenKey, refreshToken);
    }
  }

  Future<void> _saveTokensFromJson(Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();

    final accessToken = data['access_token'];
    final refreshToken = data['refresh_token'];

    if (accessToken != null) {
      await prefs.setString(_accessTokenKey, accessToken);
    }

    if (refreshToken != null) {
      await prefs.setString(_refreshTokenKey, refreshToken);
    }
  }

  Future<TokenValidationResponse?> validateStoredToken() async {
    final prefs = await SharedPreferences.getInstance();
    final accessToken = prefs.getString(_accessTokenKey)?.trim();

    if (accessToken == null || accessToken.isEmpty) {
      return null;
    }

    return validateToken(accessToken);
  }

  Future<TokenValidationResponse> validateToken(String accessToken) async {
    try {
      final response = await _apiClient.get(
        '/auth/validate-token',
        queryParameters: {'token': accessToken},
      );

      final responseData = _normalizeResponseData(response.data);
      final validationResponse = TokenValidationResponse.fromJson(responseData);

      await _saveCapabilitiesObject(validationResponse.capabilities);

      return validationResponse;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        // ApiClient removes the refresh token when the server ends the session.
        // One still stored means the refresh failed for a passing reason
        // (offline, server error), so the session is kept.
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getString(_refreshTokenKey)?.trim().isNotEmpty ?? false) {
          throw AuthException('Could not validate your session right now.');
        }
        await _clearAuthStorage();
        throw AuthException('Session expired. Please log in again.', statusCode: 401);
      }

      throw AuthException(
        _extractErrorMessage(e.response?.data) ?? e.message ?? 'Token validation failed',
        statusCode: e.response?.statusCode,
      );
    } catch (e) {
      throw AuthException('Token validation failed: $e');
    }
  }

  Map<String, dynamic> _normalizeResponseData(dynamic data) {
    if (data is Map<String, dynamic>) {
      return data;
    }

    if (data is String && data.trim().isNotEmpty) {
      final decoded = jsonDecode(data);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    }

    return <String, dynamic>{};
  }

  Future<void> _saveCapabilitiesObject(AuthCapabilities capabilities) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_capabilitiesKey, jsonEncode(capabilities.toJson()));
  }

  Future<AuthCapabilities> getStoredCapabilities() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_capabilitiesKey);
    if (raw == null || raw.trim().isEmpty) {
      return const AuthCapabilities();
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AuthCapabilities.fromJson(decoded);
      }
      if (decoded is Map) {
        return AuthCapabilities.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      final legacyValues = prefs.getStringList(_capabilitiesKey);
      if (legacyValues != null && legacyValues.isNotEmpty) {
        return const AuthCapabilities();
      }
    }

    return const AuthCapabilities();
  }

  Future<void> _clearAuthStorage() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_accessTokenKey);
    await prefs.remove(_refreshTokenKey);
    await SessionCleanup.clearStoredKeys(prefs);

    // Drop cached feed/popular/saved data so the next account to sign in on this
    // device is never served the previous user's posts (incl. private ones).
    await PostRepository.clearCache();
    FeedVideoControllerCache.clear();
    MultimediaRepository.clearPlaybackCache();
    SessionCleanup.run();
  }

  String? _extractTokenFromCookie(String cookie, String tokenPrefix) {
    final startIndex = cookie.indexOf(tokenPrefix) + tokenPrefix.length;
    if (startIndex < tokenPrefix.length) {
      return null; // Token prefix not found
    }

    final endIndex = cookie.indexOf(';', startIndex);
    if (endIndex > startIndex) {
      return cookie.substring(startIndex, endIndex);
    } else if (startIndex < cookie.length) {
      return cookie.substring(startIndex);
    }
    return null;
  }

  // For debugging purposes
  Future<Map<String, String>> getStoredTokens() async {
    final prefs = await SharedPreferences.getInstance();
    final accessToken = prefs.getString(_accessTokenKey);
    final refreshToken = prefs.getString(_refreshTokenKey);

    if (accessToken != null) {
      // Access token available
    }

    if (refreshToken != null) {
      // Refresh token available
    }

    return {
      'access_token': accessToken ?? 'No access token found',
      'refresh_token': refreshToken ?? 'No refresh token found',
    };
  }

  Future<bool> isLoggedIn() async {
    try {
      final validationResponse = await validateStoredToken();
      return validationResponse?.isValid == true;
    } on AuthException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> logout() async {
    // Optional: Call logout endpoint if your API has one
    try {
      await _apiClient.post('/auth/logout');
    } catch (e) {
      // Continue with local logout even if server logout fails
    }

    // Clear local storage
    await _clearAuthStorage();
  }

  Future<void> deleteAccount() async {
    try {
      await _apiClient.delete('/auth/delete-account');
    } on DioException catch (e) {
      throw AuthException(
        _extractErrorMessage(e.response?.data) ??
            e.message ??
            'Failed to delete account',
        statusCode: e.response?.statusCode,
      );
    } catch (e) {
      throw AuthException('Failed to delete account: $e');
    } finally {
      await _clearAuthStorage();
    }
  }

  /// Deactivates the caller's own account — the reversible soft-delete pilot.
  ///
  /// POSTs to the flag-gated `/auth/me/deactivate` with **no body and no
  /// password**: the action is reversible, so no credential is collected. On
  /// success the server has already cleared its auth cookies; clearing local
  /// session state is the caller's job via the normal logout path — this method
  /// deliberately does not touch local storage.
  ///
  /// Throws [AuthException] on failure, leaving the account untouched:
  /// - `statusCode == 404`: the pilot flag (`AUTH_ACCOUNT_DEACTIVATION_ENABLED`)
  ///   is off. The route answers `404` by a guard that runs before auth, so a
  ///   disabled route cannot be probed — read this as "not available yet", not
  ///   as a crash or a missing user.
  /// - network / timeout / 5xx: transient; the caller stays signed in.
  Future<void> deactivateAccount() async {
    try {
      await _apiClient.post('/auth/me/deactivate');
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;

      if (statusCode == 404) {
        throw AuthException(
          "Account deactivation isn't available yet. Please try again later.",
          statusCode: 404,
        );
      }

      if (statusCode != null && statusCode >= 500) {
        throw AuthException(
          'The server is temporarily unavailable. Please try again later.',
          statusCode: statusCode,
        );
      }

      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        throw AuthException('Connection timeout. Please try again.', statusCode: statusCode);
      }

      if (e.type == DioExceptionType.connectionError || e.type == DioExceptionType.unknown) {
        throw AuthException(
          'Unable to reach the server. Check your connection and try again.',
          statusCode: statusCode,
        );
      }

      throw AuthException(
        _extractErrorMessage(e.response?.data) ?? e.message ?? 'Failed to deactivate account',
        statusCode: statusCode,
      );
    } catch (e) {
      throw AuthException('Failed to deactivate account: $e');
    }
  }

  // Attempt to refresh the access token using the refresh token
  Future<bool> refreshToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final refreshToken = prefs.getString(_refreshTokenKey);

      if (refreshToken == null || refreshToken.isEmpty) {
        return false;
      }

      // Call your token refresh endpoint
      final response = await _apiClient.post(
        '/auth/refresh-token',
        data: {'refresh_token': refreshToken},
      );

      if (response.statusCode == 200) {
        // Check for token in response body
        if (response.data is Map && response.data.containsKey('access_token')) {
          await prefs.setString(_accessTokenKey, response.data['access_token']);

          // Also save new refresh token if provided
          if (response.data.containsKey('refresh_token')) {
            await prefs.setString(_refreshTokenKey, response.data['refresh_token']);
          }

          return true;
        }

        // Check for tokens in cookies
        final cookies = response.headers.map['set-cookie'];
        if (cookies != null && cookies.isNotEmpty) {
          await _saveCookies(cookies);

          return true;
        }

        return false;
      } else {
        return false;
      }
    } catch (e) {
      return false;
    }
  }

  // Check if token is about to expire and refresh it if needed
  Future<bool> ensureValidToken() async {
    // Implement token expiration check logic here if your tokens include expiration info
    // For a simple implementation, just check if token exists
    final prefs = await SharedPreferences.getInstance();
    final accessToken = prefs.getString(_accessTokenKey);

    if (accessToken == null || accessToken.isEmpty) {
      return await refreshToken();
    }

    // For a more complete implementation, you'd decode the JWT token and check its expiration
    // If it's about to expire (e.g., in less than 5 minutes), refresh it

    return true; // Token exists and is assumed valid
  }

  Future<bool> changePassword(String currentPassword, String newPassword) async {
    try {
      final response = await _apiClient.post(
        '/auth/change-password',
        data: {'current_password': currentPassword, 'new_password': newPassword},
      );

      return response.statusCode == 200;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw Exception('Current password is incorrect');
      } else if (e.response?.statusCode == 400) {
        final message = e.response?.data['message'] ?? 'Invalid password';
        throw Exception(message);
      }
      rethrow;
    } catch (e) {
      rethrow;
    }
  }
}

class AuthException implements Exception {
  final String message;
  final int? statusCode;

  AuthException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Raised by [AuthRepository.login] when correct credentials belong to a
/// deactivated account (`409`, `code == account_deactivated`). Carries the
/// single-use [reactivationToken] so the UI can offer the way back; the token is
/// held in memory for the length of the prompt only and is never persisted.
class AccountDeactivatedException extends AuthException {
  final String reactivationToken;

  AccountDeactivatedException(
    super.message, {
    required this.reactivationToken,
  }) : super(statusCode: 409);
}
