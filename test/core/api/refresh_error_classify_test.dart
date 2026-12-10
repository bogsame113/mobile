import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/environment.dart';

void main() {
  group('classifyAuthFailure', () {
    test('maps session_idle_timeout detail to idleTimeout', () {
      expect(
        classifyAuthFailure(401, {'detail': 'session_idle_timeout'}),
        RefreshErrorType.idleTimeout,
      );
    });

    test('maps other 401 detail to authenticationError', () {
      expect(
        classifyAuthFailure(401, {'detail': 'session_revoked'}),
        RefreshErrorType.authenticationError,
      );
    });

    test('maps 403 to authenticationError', () {
      expect(classifyAuthFailure(403, null), RefreshErrorType.authenticationError);
    });

    test('returns null for non-auth status codes', () {
      expect(classifyAuthFailure(500, {'detail': 'boom'}), isNull);
    });
  });

  group('X-Client-App header', () {
    setUpAll(() {
      Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    });
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('is present on the base Dio options', () {
      final client = ApiClient();
      expect(client.baseHeaders[kClientAppHeaderName], kClientAppHeaderValue);
    });
  });
}
