import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../features/profile/pages/verification_documents_page.dart';
import '../api/api_client.dart';
import '../config/environment.dart';

/// Optional Firebase Cloud Messaging integration for user device tokens.
///
/// Firebase is enabled only when platform app configuration is supplied.
/// Initialization and network failures are deliberately best-effort so a
/// checkout without a Firebase project remains a usable app.
class DevicePushService {
  DevicePushService({
    required ApiClient apiClient,
    required GlobalKey<NavigatorState> navigatorKey,
  }) : _apiClient = apiClient,
       _navigatorKey = navigatorKey,
       _serviceBaseUrl = Environment.instance.notificationServiceUrl;

  static const _supportedDocumentTypes = <String>{
    'passport',
    'identification_card_1',
    'identification_card_2',
    'video_selfie',
  };

  final ApiClient _apiClient;
  final GlobalKey<NavigatorState> _navigatorKey;
  final String _serviceBaseUrl;

  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<String>? _tokenSubscription;
  RemoteMessage? _pendingTap;
  String? _registeredToken;
  bool _initialized = false;
  bool _enabled = false;
  bool _isAuthenticated = false;
  bool _permissionRequested = false;
  bool _pushPermissionGranted = false;
  bool _routeRetryScheduled = false;
  Future<void>? _registeringToken;

  bool get isReady => _enabled;

  /// Initialize Firebase and install FCM listeners once the widget tree exists.
  /// A missing native app config or unavailable plugin disables this feature
  /// without affecting startup.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;

    try {
      if (Firebase.apps.isEmpty) {
        // No native config in this build: fall back to the dart-define options
        // developers use locally. Without those either, push stays off.
        final options = _configuredFirebaseOptions();
        if (options == null) return;
        await Firebase.initializeApp(options: options);
      }
      _enabled = true;

      // The persisted notification inbox/SSE stream is the foreground source.
      // Suppress an additional OS banner for the same rejection event.
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
            alert: false,
            badge: false,
            sound: false,
          );

      _foregroundSubscription = FirebaseMessaging.onMessage.listen((_) {
        // Notifications are already delivered to the app's SSE/inbox path.
      });
      _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
        _queueTap,
      );
      _tokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((
        token,
      ) {
        if (_isAuthenticated && _pushPermissionGranted) {
          unawaited(_registerToken(token));
        }
      });

      // Called after the navigator's first frame from VeryfydApp.initState.
      final initialMessage =
          await FirebaseMessaging.instance.getInitialMessage();
      if (initialMessage != null) _queueTap(initialMessage);
      if (_isAuthenticated) await onAuthenticated();
    } catch (_) {
      // No Firebase project identifiers are checked into this checkout.
      // Keep push disabled and leave normal auth/navigation untouched.
      _enabled = false;
    }
  }

  FirebaseOptions? _configuredFirebaseOptions() {
    const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
    const senderId = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
    const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
    const androidAppId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
    const iosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');
    final appId = Platform.isIOS ? iosAppId : androidAppId;
    if (apiKey.isEmpty ||
        senderId.isEmpty ||
        projectId.isEmpty ||
        appId.isEmpty) {
      return null;
    }

    return FirebaseOptions(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: senderId,
      projectId: projectId,
      iosBundleId: Platform.isIOS ? 'com.veryfyd.veryfyd' : null,
    );
  }

  /// Called from the root AuthBloc listener for both restored and new sessions.
  Future<void> onAuthenticated() async {
    _isAuthenticated = true;
    // Opening a notification is independent of whether this device currently
    // has push permission or can reach the token-registration API.
    _routePendingTap();
    if (!_enabled) return;
    try {
      if (!_permissionRequested) {
        _permissionRequested = true;
        final permission = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
          provisional: true,
        );
        _pushPermissionGranted =
            permission.authorizationStatus == AuthorizationStatus.authorized ||
            permission.authorizationStatus == AuthorizationStatus.provisional;
      }
      if (!_pushPermissionGranted) return;
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) await _registerToken(token);
    } catch (_) {
      // Push registration is optional and must not block sign-in.
    }
  }

  void onUnauthenticated() {
    _isAuthenticated = false;
  }

  /// Best-effort deactivation, invoked by AuthBloc before it removes local
  /// access/refresh tokens. Failure never blocks logout.
  Future<void> unregisterBeforeLogout() async {
    _isAuthenticated = false;
    if (!_enabled) return;
    try {
      await _registeringToken?.timeout(const Duration(seconds: 1));
    } catch (_) {
      // Continue bounded cleanup even if an in-flight registration is stuck.
    }
    String? token = _registeredToken;
    try {
      token ??= await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) return;
      await _apiClient
          .delete(
            '$_serviceBaseUrl/device-tokens',
            data: {'token': token},
            options: Options(
              sendTimeout: const Duration(seconds: 2),
              receiveTimeout: const Duration(seconds: 2),
            ),
          )
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // The service may be offline or not deployed locally.
    } finally {
      _registeredToken = null;
    }
  }

  Future<void> _registerToken(String token) async {
    final ongoing = _registeringToken;
    if (ongoing != null) {
      await ongoing;
      if (token != _registeredToken) await _registerToken(token);
      return;
    }
    final operation = _registerTokenOnce(token);
    _registeringToken = operation;
    try {
      await operation;
    } finally {
      if (identical(_registeringToken, operation)) _registeringToken = null;
    }
  }

  Future<void> _registerTokenOnce(String token) async {
    if (!_isAuthenticated || !_enabled) return;
    final platform = Platform.isIOS ? 'ios' : 'android';
    try {
      await _apiClient.post(
        '$_serviceBaseUrl/device-tokens',
        data: {'token': token, 'platform': platform},
        options: Options(
          sendTimeout: const Duration(seconds: 3),
          receiveTimeout: const Duration(seconds: 3),
        ),
      );
      final previous = _registeredToken;
      _registeredToken = token;
      if (previous != null && previous != token) {
        // Register first to avoid a no-token gap if the old-token cleanup fails.
        try {
          await _apiClient.delete(
            '$_serviceBaseUrl/device-tokens',
            data: {'token': previous},
          );
        } catch (_) {
          // A stale token is eventually invalidated by the push worker.
        }
      }
    } catch (_) {
      // Registration retries on the next auth transition or token refresh.
    }
  }

  void _queueTap(RemoteMessage message) {
    _pendingTap = message;
    _routePendingTap();
  }

  void _routePendingTap() {
    if (!_isAuthenticated || _pendingTap == null) return;
    final navigator = _navigatorKey.currentState;
    if (navigator == null) {
      if (!_routeRetryScheduled) {
        _routeRetryScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _routeRetryScheduled = false;
          _routePendingTap();
        });
      }
      return;
    }

    final message = _pendingTap!;
    _pendingTap = null;
    final data = message.data;
    final route = data['route']?.toString();
    final documentType = data['documentType']?.toString();
    if (route == 'verification_documents' &&
        documentType != null &&
        _supportedDocumentTypes.contains(documentType)) {
      navigator.push(
        MaterialPageRoute<void>(
          builder:
              (_) =>
                  VerificationDocumentsPage(initialDocumentType: documentType),
        ),
      );
      return;
    }
    navigator.pushNamed('/notifications');
  }

  Future<void> dispose() async {
    await _openedSubscription?.cancel();
    await _foregroundSubscription?.cancel();
    await _tokenSubscription?.cancel();
  }
}
