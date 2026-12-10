import '../bloc/auth_state.dart';

/// Pure decision unit for inbound signup links
/// (`https://veryfyd.com/signup?invite={code}`): opens Register with the code
/// prefilled for logged-out users, ignores it for logged-in users, and defers
/// it while the auth status is still resolving (cold start).
///
/// Navigation is injected as [openRegister] so the logic is unit testable.
/// [onAuthStateChanged] is driven from the root-level `AuthBloc` listener in
/// `main.dart`, which stays mounted across the login-page re-mount.
class SignupInviteCoordinator {
  SignupInviteCoordinator({required void Function(String code) openRegister})
      : _openRegister = openRegister;

  final void Function(String code) _openRegister;
  String? _pending;

  static bool _isResolving(AuthState auth) =>
      auth is AuthInitialState || auth is AuthLoadingState;

  /// Handles a freshly received invitation [code] given the current [auth].
  ///
  /// [hasStoredSession] is whether session tokens are still stored. Session
  /// expiry (refresh failure / idle timeout) clears them and routes to /login
  /// without updating AuthBloc, so an "authenticated" state with no stored
  /// session is treated as logged out and still opens Register.
  void handleIncomingCode(
    String code,
    AuthState auth, {
    bool hasStoredSession = true,
  }) {
    if (_isResolving(auth)) {
      _pending = code; // newest link wins
    } else if (auth is! AuthAuthenticatedState || !hasStoredSession) {
      _openRegister(code);
    }
  }

  /// Resumes a deferred code once auth resolves to logged out; drops it for
  /// any other outcome (logged in, or a login attempt ending in an error or
  /// reactivation prompt, whose dialog Register would otherwise sit under).
  /// The code is cleared either way so it can only open once.
  void onAuthStateChanged(AuthState auth) {
    if (_isResolving(auth)) return;
    final code = _pending;
    _pending = null;
    if (code != null && auth is AuthUnauthenticatedState) {
      _openRegister(code);
    }
  }
}
