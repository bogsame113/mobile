import 'pending_invite_service.dart';

/// Pure decision unit for inbound invite links: decides whether to open the
/// Preview screen immediately or defer the token through authentication.
///
/// It has no Flutter widget dependencies — navigation is injected as the
/// [openPreview] callback — so the defer-then-resume logic is fully unit
/// testable without a real navigator. The re-mount-safe wiring (driving
/// [resumeAfterAuth] from the root-level `AuthBloc` listener) lives in
/// `main.dart`; this class only encodes the decision.
class InviteLinkCoordinator {
  InviteLinkCoordinator({
    required PendingInviteService pending,
    required void Function(String token) openPreview,
    DateTime Function()? now,
    this.duplicateWindow = const Duration(seconds: 2),
  }) : _pending = pending,
       _openPreview = openPreview,
       _now = now ?? DateTime.now;

  final PendingInviteService _pending;
  final void Function(String token) _openPreview;
  final DateTime Function() _now;
  final Duration duplicateWindow;
  final Map<String, DateTime> _openedAt = <String, DateTime>{};

  /// Handles a freshly received invite [token]. If the user is already
  /// authenticated the Preview opens immediately; otherwise the token is
  /// stored and [resumeAfterAuth] will open it once authentication completes.
  void handleIncomingToken(String token, {required bool isAuthenticated}) {
    if (_isRecentDuplicate(token)) return;
    if (isAuthenticated) {
      _openOnce(token);
    } else {
      _pending.store(token);
    }
  }

  /// Opens the Preview for a previously deferred token, if any. A no-op when
  /// nothing is pending. [PendingInviteService.consume] clears the token, so
  /// repeated auth transitions cannot re-open the Preview.
  void resumeAfterAuth() {
    if (_pending.hasPending) {
      _openOnce(_pending.consume()!);
    }
  }

  void _openOnce(String token) {
    if (_isRecentDuplicate(token)) return;
    _openedAt[token] = _now();
    _openPreview(token);
  }

  bool _isRecentDuplicate(String token) {
    final openedAt = _openedAt[token];
    return openedAt != null && _now().difference(openedAt) <= duplicateWindow;
  }
}
