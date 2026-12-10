import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/main.dart';
import '../config/environment.dart';
import 'request_budget.dart';
import 'session_cleanup.dart';

const String kClientAppHeaderName = 'X-Client-App';
const String kClientAppHeaderValue = 'veryfyd-mobile';

/// Error types for token refresh failures
enum RefreshErrorType {
  /// Network error (timeout, no connection) - don't logout
  networkError,

  /// Authentication error (401/403 from refresh endpoint) - logout
  authenticationError,

  /// Server-enforced inactivity logout (401 with detail session_idle_timeout) - logout
  idleTimeout,

  /// Server error (500+) - retried; the session is kept
  serverError,

  /// 200 response but no tokens found - the session is kept
  malformedResponse,

  /// No refresh token in storage - logout
  noRefreshToken,

  /// Unexpected errors - the session is kept
  unknown,
}

/// Result of a token refresh attempt
class RefreshResult {
  final bool success;
  final RefreshErrorType? errorType;
  final String? errorMessage;

  RefreshResult.success()
    : success = true,
      errorType = null,
      errorMessage = null;

  RefreshResult.failure(this.errorType, this.errorMessage) : success = false;

  @override
  String toString() {
    if (success) return 'RefreshResult.success()';
    return 'RefreshResult.failure($errorType, $errorMessage)';
  }
}

/// Classifies a refresh-endpoint auth failure. Returns null when the status
/// code is not an auth failure (401/403). Exposed for unit testing.
RefreshErrorType? classifyAuthFailure(int? statusCode, dynamic body) {
  if (statusCode == 401 || statusCode == 403) {
    final detail = (body is Map) ? body['detail']?.toString() : null;
    if (detail == 'session_idle_timeout') {
      return RefreshErrorType.idleTimeout;
    }
    return RefreshErrorType.authenticationError;
  }
  return null;
}

/// Whether a failed refresh means the session is really over. Only the server
/// refusing the session (rejected or idle for too long) or having no refresh
/// token at all does; a server error or an unreadable reply does not.
bool endsSession(RefreshErrorType? type) {
  return type == RefreshErrorType.authenticationError ||
      type == RefreshErrorType.idleTimeout ||
      type == RefreshErrorType.noRefreshToken;
}

/// Whether a 401 response should be treated as an expired session (and thus
/// trigger a logout / "Session Expired" prompt). A 401 received while NO
/// session is stored — neither an access nor a refresh token — was never an
/// authenticated session (e.g. a stray authenticated call fired while the user
/// is mid-registration/OTP), so it must not force a logout. Exposed for testing.
bool shouldForceLogoutOnUnauthorized({
  required bool hasAccessToken,
  required bool hasRefreshToken,
}) {
  return hasAccessToken || hasRefreshToken;
}

/// Callback types for decoupled user feedback
typedef ErrorMessageCallback = void Function(String message);
typedef LogoutMessageCallback =
    void Function(RefreshErrorType? errorType, String? errorMessage);
typedef SessionExpiredCallback = void Function();

class ApiClient {
  static final RegExp _apiVersionPattern = RegExp(r'^v\d+$');

  late final Dio _dio;

  // Cached SharedPreferences instance for better performance and testability
  SharedPreferences? _prefs;

  // Token refresh state management. Shared by every ApiClient (the app has one,
  // tests make several): two refreshes with the same refresh token would make
  // the server see the second as a stolen token and end the session.
  static Future<RefreshResult>? _refreshInFlight;
  static Future<void>? _sessionExpiryInFlight;
  static final math.Random _refreshJitter = math.Random();

  // Decoupled callbacks for user feedback (injectable for testability)
  final ErrorMessageCallback? onErrorMessage;
  final LogoutMessageCallback? onLogoutMessage;
  final SessionExpiredCallback? onSessionExpired;
  final String? _baseUrlOverride;

  /// The app's one client (registered in `setupDependencies`), for the code
  /// that has none handed to it. A second client would have none of its
  /// callbacks, so a session ending there showed no expiry dialog.
  static ApiClient shared() => getIt<ApiClient>();

  /// Get cached SharedPreferences instance
  Future<SharedPreferences> _getPrefs() async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  ApiClient({
    this.onErrorMessage,
    this.onLogoutMessage,
    this.onSessionExpired,
    String? baseUrl,
  }) : _baseUrlOverride = baseUrl?.trim() {
    // A GET left in flight by the previous account must not answer the next one.
    SessionCleanup.register(_inFlightGets.clear);
    _dio = Dio(
      BaseOptions(
        baseUrl: _getBaseUrl(),
        contentType: 'application/json',
        responseType: ResponseType.json,
        receiveDataWhenStatusError: true,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 10),
        headers: {kClientAppHeaderName: kClientAppHeaderValue},
      ),
    );

    // Add retry interceptor with exponential backoff and circuit breaker
    _dio.interceptors.add(
      RetryInterceptor(
        dio: _dio,
        retries: 2,
        maxRetryTime: const Duration(seconds: 30),
      ),
    );

    // Add authentication interceptor to inject token into requests
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final prefs = await _getPrefs();
          final accessToken = prefs.getString('access_token');

          if (accessToken != null && accessToken.isNotEmpty) {
            options.headers['Cookie'] = 'access_token=$accessToken';
          }

          return handler.next(options);
        },
        onError: (DioException error, handler) async {
          if (error.response?.statusCode == 401) {
            final prefs = await _getPrefs();

            // Defense-in-depth: a 401 received with no stored session (neither
            // an access nor a refresh token) was never an authenticated session
            // — e.g. a stray authenticated call fired while the user is
            // mid-registration/OTP. Don't refresh, don't logout, don't show
            // "Session Expired"; just let the error propagate.
            final hasAccessToken =
                (prefs.getString('access_token')?.trim().isNotEmpty) ?? false;
            final hasRefreshToken =
                (prefs.getString('refresh_token')?.trim().isNotEmpty) ?? false;
            if (!shouldForceLogoutOnUnauthorized(
              hasAccessToken: hasAccessToken,
              hasRefreshToken: hasRefreshToken,
            )) {
              return _safeNext(handler, error);
            }

            // A replay gets one attempt. Refreshing its 401 again can deadlock
            // against the refresh/replay already in progress.
            if (error.requestOptions.extra['authRetried'] != true) {
              final result = await _sharedRefresh();
              if (result.success) {
                await _retryRequest(error.requestOptions, handler);
                return;
              }
              if (result.errorType == RefreshErrorType.networkError) {
                _showErrorMessage(
                  'Network error. Please check your connection and try again.',
                );
                return _safeNext(handler, error);
              }
              // Only the server saying the session is over signs the user
              // out. A server error or an unreadable reply is a problem to
              // retry later, not a reason to log out.
              if (!endsSession(result.errorType)) {
                _showErrorMessage(
                  'We could not refresh your session right now. Please try again.',
                );
                return _safeNext(handler, error);
              }
              await _expireSession(result);
            }

            // A request replayed with a freshly refreshed token that is still
            // refused does not end the session: if the session were really
            // over, the next refresh would be rejected and sign the user out.
            return _safeNext(handler, error);
          }
          return _safeNext(handler, error);
        },
      ),
    );
  }

  String _getBaseUrl() {
    return _stripTrailingApiVersion(_getConfiguredBaseUrl());
  }

  String _getConfiguredBaseUrl() {
    final overrideUrl = _baseUrlOverride;
    if (overrideUrl != null && overrideUrl.isNotEmpty) {
      return overrideUrl.replaceFirst(RegExp(r'/+$'), '');
    }

    if (Environment.isInitialized) {
      return Environment.instance.apiBaseUrl;
    }

    final configuredUrl =
        dotenv.isInitialized
            ? (dotenv.maybeGet('API_BASE_URL')?.trim() ??
                dotenv.maybeGet('API_URL')?.trim())
            : null;

    if (configuredUrl == null || configuredUrl.isEmpty) {
      throw Exception(
        'API_BASE_URL not configured. Please set API_BASE_URL or API_URL in your .env file.',
      );
    }

    return configuredUrl;
  }

  String _defaultApiVersion() {
    final configuredUrl = _getConfiguredBaseUrl();
    final uri = Uri.tryParse(configuredUrl);
    final segments = uri?.pathSegments ?? const <String>[];
    if (segments.isNotEmpty && _apiVersionPattern.hasMatch(segments.last)) {
      return segments.last;
    }
    return 'v1';
  }

  String _stripTrailingApiVersion(String baseUrl) {
    final normalized = baseUrl.replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(normalized);
    final segments = uri?.pathSegments ?? const <String>[];
    if (segments.isEmpty || !_apiVersionPattern.hasMatch(segments.last)) {
      return normalized;
    }

    final versionPrefix = '/${segments.last}';
    if (!normalized.endsWith(versionPrefix)) {
      return normalized;
    }
    return normalized.substring(0, normalized.length - versionPrefix.length);
  }

  String _withApiVersion(String path) {
    final trimmedPath = path.trim();
    final uri = Uri.tryParse(trimmedPath);
    if (uri != null && uri.hasScheme) {
      return trimmedPath;
    }

    final withoutLeadingSlash = trimmedPath.replaceFirst(RegExp(r'^/+'), '');
    final firstSegment = withoutLeadingSlash.split('/').first;
    if (_apiVersionPattern.hasMatch(firstSegment)) {
      return '/$withoutLeadingSlash';
    }

    return '/${_defaultApiVersion()}/$withoutLeadingSlash';
  }

  @visibleForTesting
  Map<String, dynamic> get baseHeaders => _dio.options.headers;

  /// A GET that is already on its way is shared by anyone who asks for the
  /// same thing at the same moment (two widgets that load the same list when a
  /// screen opens), so the server is asked once. Only plain GETs are shared;
  /// a request with its own [Options] (a stream, custom headers) never is.
  static final Map<String, Future<Response>> _inFlightGets =
      <String, Future<Response>>{};

  String _inFlightKey(String path, Map<String, dynamic>? queryParameters) {
    final query = <String>[];
    if (queryParameters != null) {
      final keys = queryParameters.keys.toList()..sort();
      for (final key in keys) {
        query.add('$key=${queryParameters[key]}');
      }
    }
    return '${_dio.options.baseUrl}|$path|${query.join('&')}';
  }

  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    RequestBudget.record(path);

    if (options != null) {
      return _dio.get(
        _withApiVersion(path),
        queryParameters: queryParameters,
        options: options,
      );
    }

    final key = _inFlightKey(path, queryParameters);
    final shared = _inFlightGets[key];
    if (shared != null) return shared;

    final request = _dio.get(
      _withApiVersion(path),
      queryParameters: queryParameters,
    );
    _inFlightGets[key] = request;
    return request.whenComplete(() {
      if (identical(_inFlightGets[key], request)) _inFlightGets.remove(key);
    });
  }

  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    RequestBudget.record(path);
    return await _dio.post(
      _withApiVersion(path),
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  Future<Response> postMultipart(
    String path, {
    required FormData data,
    ProgressCallback? onSendProgress,
    Duration? sendTimeout,
    Duration? receiveTimeout,
  }) async {
    return await _dio.post(
      _withApiVersion(path),
      data: data,
      onSendProgress: onSendProgress,
      options: Options(
        contentType: 'multipart/form-data',
        sendTimeout: sendTimeout,
        receiveTimeout: receiveTimeout,
      ),
    );
  }

  Future<Response> delete(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return await _dio.delete(
      _withApiVersion(path),
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  Future<Response> put(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return await _dio.put(
      _withApiVersion(path),
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  Future<Response> patch(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return await _dio.patch(
      _withApiVersion(path),
      data: data,
      queryParameters: queryParameters,
      options: options,
    );
  }

  /// Share only the refresh, never the replay: every request settles its own
  /// interceptor independently, including requests arriving during a replay.
  Future<RefreshResult> _sharedRefresh() async {
    final future = _refreshInFlight ??= _refreshToken();
    try {
      return await future;
    } finally {
      if (identical(_refreshInFlight, future)) _refreshInFlight = null;
    }
  }

  Future<void> _expireSession(RefreshResult result) async {
    final future = _sessionExpiryInFlight ??= _clearSession(result);
    try {
      await future;
    } finally {
      if (identical(_sessionExpiryInFlight, future)) {
        _sessionExpiryInFlight = null;
      }
    }
  }

  Future<void> _clearSession(RefreshResult result) async {
    final prefs = await _getPrefs();
    final hasSession =
        prefs.containsKey('access_token') || prefs.containsKey('refresh_token');
    await prefs.remove('access_token');
    await prefs.remove('refresh_token');
    await SessionCleanup.clearStoredKeys(prefs);
    // The lists held in memory belong to the account that just left.
    SessionCleanup.run();
    if (hasSession) {
      _handleSessionExpired();
      // After the navigation: going to /login removes every route, a dialog
      // shown before it included. Once per expiry, however many requests failed.
      _showLogoutMessage(result.errorType, result.errorMessage);
    }
  }

  /// Calls [handler.next] only if the handler has not already been completed.
  ///
  /// The [RetryInterceptor] retries by calling [_dio.fetch] which re-runs the
  /// full interceptor chain for each attempt. In rare race conditions (concurrent
  /// 401s, cancellation during session expiry, or a retry that resolves the
  /// handler before the original [onError] continuation resumes) the handler
  /// may already be completed, causing a "handler already called" [StateError].
  /// Swallowing that specific error here is safe — the error was already
  /// dispatched on the earlier call.
  void _safeNext(ErrorInterceptorHandler handler, DioException error) {
    try {
      handler.next(error);
    } on StateError catch (_) {
      // Handler was already completed by a retry, cancellation, or concurrent
      // path. The error has been dispatched; suppress to avoid unhandled crash.
    }
  }

  /// Handle session expiration - uses callback if provided, falls back to navigator
  void _handleSessionExpired() {
    if (onSessionExpired != null) {
      onSessionExpired!();
    } else {
      // Fallback to direct navigation when no callback provided
      navigatorKey.currentState?.pushNamedAndRemoveUntil(
        '/login',
        (route) => false,
      );
    }
  }

  /// Show error message - uses callback if provided, falls back to snackbar
  void _showErrorMessage(String message) {
    if (onErrorMessage != null) {
      onErrorMessage!(message);
      return;
    }

    // Fallback to direct UI access
    final context = navigatorKey.currentContext;
    if (context != null) {
      try {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 4),
          ),
        );
      } catch (_) {
        // UI unavailable - silent fail (could add logging here)
      }
    }
  }

  /// Show logout message through the callback, if provided
  void _showLogoutMessage(RefreshErrorType? errorType, String? errorMessage) {
    onLogoutMessage?.call(errorType, errorMessage);
  }

  Future<bool> _retryRequest(
    RequestOptions requestOptions,
    ErrorInterceptorHandler handler,
  ) async {
    try {
      final prefs = await _getPrefs();
      final accessToken = prefs.getString('access_token');

      if (accessToken != null && accessToken.isNotEmpty) {
        requestOptions.headers['Cookie'] = 'access_token=$accessToken';
        // Startup validation authenticates the query token, not the cookie.
        // Keep both credentials current when replaying after a refresh.
        if (requestOptions.method == 'GET' &&
            requestOptions.uri.path ==
                _withApiVersion('/auth/validate-token') &&
            requestOptions.queryParameters.containsKey('token')) {
          requestOptions.queryParameters = {
            ...requestOptions.queryParameters,
            'token': accessToken,
          };
        }
      }

      requestOptions.extra['authRetried'] = true;
      final response = await _dio.fetch(requestOptions);
      handler.resolve(response);
      return true;
    } catch (e) {
      if (e is DioException) {
        handler.next(e);
      } else {
        handler.next(DioException(requestOptions: requestOptions, error: e));
      }
      return false;
    }
  }

  /// Whether a refresh other than this one has already replaced [used]. A
  /// second Flutter engine in the same app (the app keeps links to one engine,
  /// but an older build or a leftover task may still run two) keeps its own
  /// preferences cache, so the stored tokens are re-read, and read once more
  /// shortly after in case that engine is still saving them.
  Future<bool> _refreshRotatedElsewhere(
    SharedPreferences prefs,
    String used,
  ) async {
    bool rotated() {
      final stored = prefs.getString('refresh_token');
      return stored != null && stored.isNotEmpty && stored != used;
    }

    if (rotated()) return true;
    await prefs.reload();
    if (rotated()) return true;
    await Future.delayed(const Duration(seconds: 1));
    await prefs.reload();
    return rotated();
  }

  Future<RefreshResult> _refreshToken() async {
    try {
      final prefs = await _getPrefs();
      final refreshToken = prefs.getString('refresh_token');

      if (refreshToken == null || refreshToken.isEmpty) {
        return RefreshResult.failure(
          RefreshErrorType.noRefreshToken,
          'No refresh token in storage',
        );
      }

      final refreshDio = Dio(
        BaseOptions(
          baseUrl: _getBaseUrl(),
          contentType: 'application/json',
          responseType: ResponseType.json,
          receiveDataWhenStatusError: true,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
          sendTimeout: const Duration(seconds: 10),
          headers: {kClientAppHeaderName: kClientAppHeaderValue},
        ),
      );

      Response? response;
      RefreshErrorType? lastErrorType;
      String? lastErrorMessage;

      for (int attempt = 1; attempt <= 3; attempt++) {
        try {
          response = await refreshDio.post(
            _withApiVersion('/auth/refresh-token'),
            options: Options(
              headers: {'Cookie': 'refresh_token=$refreshToken'},
            ),
          );
          break;
        } on DioException catch (e) {
          if (_isNetworkError(e)) {
            return RefreshResult.failure(
              RefreshErrorType.networkError,
              'Network error: ${e.message}',
            );
          } else if (e.response?.statusCode == 401 ||
              e.response?.statusCode == 403) {
            // Another refresh may have rotated the token while this one was
            // on its way; its new tokens are already stored, so the session
            // is fine and must not be ended.
            if (await _refreshRotatedElsewhere(prefs, refreshToken)) {
              return RefreshResult.success();
            }
            final classified = classifyAuthFailure(
              e.response?.statusCode,
              e.response?.data,
            );
            return RefreshResult.failure(
              classified ?? RefreshErrorType.authenticationError,
              'Refresh token invalid or expired (${e.response?.statusCode})',
            );
          } else if (e.response?.statusCode != null &&
              e.response!.statusCode! >= 500) {
            lastErrorType = RefreshErrorType.serverError;
            lastErrorMessage = 'Server error: ${e.response?.statusCode}';

            if (attempt < 3) {
              // 2 s, then 4 s, each spread by up to 25% either way so phones
              // that were refused together do not come back together.
              final baseMs = math.pow(2, attempt).toInt() * 1000;
              final spread = 0.75 + _refreshJitter.nextDouble() * 0.5;
              await Future.delayed(
                Duration(milliseconds: (baseMs * spread).round()),
              );
              continue;
            }
          } else {
            return RefreshResult.failure(
              RefreshErrorType.unknown,
              'Unexpected error: ${e.type} - ${e.message}',
            );
          }
        }
      }

      if (response == null) {
        return RefreshResult.failure(
          lastErrorType ?? RefreshErrorType.unknown,
          lastErrorMessage ?? 'Failed after 3 attempts',
        );
      }

      if (response.statusCode == 200) {
        if (response.data is Map && response.data.containsKey('access_token')) {
          final newAccessToken = response.data['access_token'] as String;
          await prefs.setString('access_token', newAccessToken);

          if (response.data.containsKey('refresh_token')) {
            final newRefreshToken = response.data['refresh_token'] as String;
            await prefs.setString('refresh_token', newRefreshToken);
          }

          return RefreshResult.success();
        }

        final cookies = response.headers.map['set-cookie'];
        if (cookies != null && cookies.isNotEmpty) {
          final savedTokens = await _saveCookiesFromRefresh(cookies, prefs);
          if (savedTokens) {
            return RefreshResult.success();
          }
        }

        return RefreshResult.failure(
          RefreshErrorType.malformedResponse,
          '200 response but no tokens found',
        );
      } else {
        return RefreshResult.failure(
          RefreshErrorType.unknown,
          'Unexpected status code: ${response.statusCode}',
        );
      }
    } catch (e) {
      if (e is DioException && _isNetworkError(e)) {
        return RefreshResult.failure(
          RefreshErrorType.networkError,
          'Network error: ${e.message}',
        );
      }
      return RefreshResult.failure(
        RefreshErrorType.unknown,
        'Unexpected error: $e',
      );
    }
  }

  bool _isNetworkError(DioException e) {
    return e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.connectionError ||
        (e.type == DioExceptionType.unknown && e.error != null);
  }

  Future<bool> _saveCookiesFromRefresh(
    List<String> cookies,
    SharedPreferences prefs,
  ) async {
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
      await prefs.setString('access_token', accessToken);
    }

    if (refreshToken != null) {
      await prefs.setString('refresh_token', refreshToken);
    }

    return accessToken != null;
  }

  String? _extractTokenFromCookie(String cookie, String tokenPrefix) {
    final startIndex = cookie.indexOf(tokenPrefix) + tokenPrefix.length;
    if (startIndex < tokenPrefix.length) {
      return null;
    }

    final endIndex = cookie.indexOf(';', startIndex);
    if (endIndex > startIndex) {
      return cookie.substring(startIndex, endIndex);
    } else if (startIndex < cookie.length) {
      return cookie.substring(startIndex);
    }
    return null;
  }
}

class RetryInterceptor extends Interceptor {
  final Dio dio;
  final int retries;
  final Duration maxRetryTime;
  final math.Random _random = math.Random();

  static final Map<String, CircuitBreakerState> _circuitBreakers = {};
  static const int _failureThreshold = 5;
  static const Duration _recoveryTimeout = Duration(minutes: 1);

  RetryInterceptor({
    required this.dio,
    this.retries = 3,
    this.maxRetryTime = const Duration(seconds: 30),
  });

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final extra = err.requestOptions.extra;
    final retryAttempt = extra['retryAttempt'] ?? 0;
    final retryStartTime = extra['retryStartTime'] ?? DateTime.now();

    if (DateTime.now().difference(retryStartTime) > maxRetryTime) {
      super.onError(err, handler);
      return;
    }

    // Include host in circuit breaker key to avoid cross-impact between unrelated endpoints.
    // Ids are replaced, so `/users/<id>` is one endpoint: with a breaker per id
    // it never opened when a whole service was failing, and the table grew with
    // every id seen.
    final circuitKey = _circuitKeyFor(err.requestOptions);
    final circuitState = _getCircuitBreakerState(circuitKey);

    if (circuitState.isOpen) {
      super.onError(err, handler);
      return;
    }

    // Guard non-repeatable requests - skip retry for streams or single-use payloads
    if (_hasNonRepeatableBody(err.requestOptions)) {
      if (_shouldRetry(err)) _recordFailure(circuitKey);
      super.onError(err, handler);
      return;
    }

    // Default safety: avoid automatic retries on non-idempotent writes
    // (POST/PATCH/DELETE) to prevent duplicate side effects like double comments.
    if (!_canAutoRetryMethod(err.requestOptions)) {
      super.onError(err, handler);
      return;
    }

    // A server that answered with an error is already struggling: one more try,
    // not a burst. A request that never got an answer (timeout, dropped
    // connection) keeps the full allowance.
    final statusCode = err.response?.statusCode;
    final allowedRetries = (statusCode != null && statusCode >= 500) ? 1 : retries;

    if (retryAttempt < allowedRetries && _shouldRetry(err)) {
      extra['retryAttempt'] = retryAttempt + 1;
      extra['retryStartTime'] = retryStartTime;

      final baseDelay = 1000;
      final exponentialDelay = baseDelay * math.pow(2, retryAttempt);
      final jitter = _random.nextInt(1000);
      final totalDelayMs = (exponentialDelay + jitter).clamp(0, 10000);

      await Future.delayed(Duration(milliseconds: totalDelayMs.toInt()));

      try {
        final response = await dio.fetch(err.requestOptions);
        _resetCircuitBreaker(circuitKey);
        handler.resolve(response);
        return;
      } catch (e) {
        _recordFailure(circuitKey);
      }
    } else if (_shouldRetry(err)) {
      // Only a failure that says the service is unwell (5xx, timeout, no
      // connection) counts. A 404 or 403 is an answer: five deleted posts must
      // not stop retries for every other post of the same endpoint.
      _recordFailure(circuitKey);
    }

    super.onError(err, handler);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    // An answer from the service: its failures so far no longer count.
    final options = response.requestOptions;
    _resetCircuitBreaker(_circuitKeyFor(options));
    super.onResponse(response, handler);
  }

  String _circuitKeyFor(RequestOptions options) =>
      '${options.uri.host}_${options.method}_${RequestBudget.normalize(options.path)}';

  bool _canAutoRetryMethod(RequestOptions options) {
    final method = options.method.toUpperCase();
    const idempotentMethods = <String>{'GET', 'HEAD', 'OPTIONS'};
    if (idempotentMethods.contains(method)) return true;

    // Allow explicit opt-in for write retries when endpoint behavior is idempotent.
    return options.extra['allowRetryOnWrite'] == true;
  }

  bool _shouldRetry(DioException err) {
    if (err.response?.statusCode != null) {
      final statusCode = err.response!.statusCode!;
      if (statusCode >= 400 && statusCode < 500) {
        // 429 is the server asking for less traffic: do not answer with more.
        return statusCode == 408;
      }
    }

    return err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.receiveTimeout ||
        err.type == DioExceptionType.sendTimeout ||
        err.type == DioExceptionType.unknown ||
        (err.response?.statusCode != null && err.response!.statusCode! >= 500);
  }

  /// Check if request has a non-repeatable body (streams, single-use payloads)
  bool _hasNonRepeatableBody(RequestOptions options) {
    final data = options.data;
    if (data == null) return false;

    // Stream bodies cannot be re-read
    if (data is Stream) return true;

    // FormData with files may contain streams
    if (data is FormData) {
      for (final file in data.files) {
        if (file.value.isFinalized) return true;
      }
    }

    return false;
  }

  CircuitBreakerState _getCircuitBreakerState(String key) {
    final now = DateTime.now();
    final state = _circuitBreakers[key];

    if (state == null) {
      _circuitBreakers[key] = CircuitBreakerState();
      return _circuitBreakers[key]!;
    }

    if (state.isOpen &&
        now.difference(state.lastFailureTime!) > _recoveryTimeout) {
      state.state = CircuitState.halfOpen;
    }

    return state;
  }

  void _recordFailure(String key) {
    final state = _circuitBreakers[key] ??= CircuitBreakerState();
    state.failureCount++;
    state.lastFailureTime = DateTime.now();

    if (state.failureCount >= _failureThreshold && !state.isOpen) {
      state.state = CircuitState.open;
    }
  }

  void _resetCircuitBreaker(String key) {
    final state = _circuitBreakers[key];
    if (state != null) {
      state.failureCount = 0;
      state.state = CircuitState.closed;
      state.lastFailureTime = null;
    }
  }
}

enum CircuitState { closed, open, halfOpen }

class CircuitBreakerState {
  int failureCount = 0;
  CircuitState state = CircuitState.closed;
  DateTime? lastFailureTime;

  bool get isOpen => state == CircuitState.open;
  bool get isClosed => state == CircuitState.closed;
  bool get isHalfOpen => state == CircuitState.halfOpen;
}
