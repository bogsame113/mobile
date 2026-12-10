import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/api/api_client.dart';

void main() {
  group('shouldForceLogoutOnUnauthorized', () {
    test('does NOT force logout when no session is stored (neither token)', () {
      // A 401 received while the user was never authenticated — e.g. a stray
      // authenticated call fired while the user is mid-registration/OTP — is
      // not an expired session and must not trigger logout / "Session Expired".
      expect(
        shouldForceLogoutOnUnauthorized(hasAccessToken: false, hasRefreshToken: false),
        isFalse,
      );
    });

    test('forces logout when an access token is present', () {
      expect(shouldForceLogoutOnUnauthorized(hasAccessToken: true, hasRefreshToken: false), isTrue);
    });

    test('forces logout when a refresh token is present', () {
      expect(shouldForceLogoutOnUnauthorized(hasAccessToken: false, hasRefreshToken: true), isTrue);
    });

    test('forces logout when both tokens are present', () {
      expect(shouldForceLogoutOnUnauthorized(hasAccessToken: true, hasRefreshToken: true), isTrue);
    });
  });
}
