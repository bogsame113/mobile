import 'package:flutter/foundation.dart';

@immutable
class MissingEnvironmentVariablesException implements Exception {
  final List<String> missingKeys;

  const MissingEnvironmentVariablesException(this.missingKeys);

  @override
  String toString() => 'Missing environment variables: ${missingKeys.join(', ')}';
}

class Environment {
  Environment._({required String apiBaseUrl, required String notificationServiceUrl})
    : apiBaseUrl = apiBaseUrl.replaceFirst(RegExp(r'/+$'), ''),
      notificationServiceUrl =
          (notificationServiceUrl.trim().isNotEmpty
                  ? notificationServiceUrl
                  : '${apiBaseUrl.replaceFirst(RegExp(r'/+$'), '')}/notify')
              .replaceFirst(RegExp(r'/+$'), '');

  static Environment? _instance;

  static bool get isInitialized => _instance != null;

  static Environment get instance {
    final value = _instance;
    if (value == null) {
      throw StateError('Environment not initialized. Call Environment.initialize() first.');
    }
    return value;
  }

  static void initialize({required String apiBaseUrl, String notificationServiceUrl = ''}) {
    if (apiBaseUrl.isEmpty) {
      throw const MissingEnvironmentVariablesException(['API_BASE_URL']);
    }
    _instance = Environment._(
      apiBaseUrl: apiBaseUrl,
      notificationServiceUrl: notificationServiceUrl,
    );
  }

  final String apiBaseUrl;
  final String notificationServiceUrl;

  String get imageServiceBaseUrl => '$apiBaseUrl/multimedia';
  String get adminServiceUrl => '$apiBaseUrl/admin';
}
