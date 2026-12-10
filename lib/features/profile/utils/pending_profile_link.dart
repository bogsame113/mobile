import '../../connection/services/pending_invite_service.dart';

/// Pending slot for a profile link that arrived before sign-in.
///
/// Unlike an invite, a profile link is only worth resuming shortly after it
/// was tapped: one left behind on the login screen must not pop open for
/// whoever signs in much later, so it expires after [ttl].
class PendingProfileLink extends PendingInviteService {
  PendingProfileLink({
    this.ttl = const Duration(minutes: 10),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Duration ttl;
  final DateTime Function() _now;
  DateTime? _storedAt;
  int _generation = 0;

  /// Changes on every [store] and [clear]. A check that read it before a
  /// sign-out, or before a newer link was stored, can tell it is stale.
  int get generation => _generation;

  @override
  bool get hasPending {
    final storedAt = _storedAt;
    if (storedAt == null) return false;
    if (_now().difference(storedAt) > ttl) {
      clear();
      return false;
    }
    return super.hasPending;
  }

  @override
  void store(String token) {
    _generation++;
    _storedAt = _now();
    super.store(token);
  }

  /// Expiry is decided by [hasPending] only: callers check it first, and a
  /// second clock read here could expire the link between the two calls.
  @override
  String? consume() {
    _storedAt = null;
    return super.consume();
  }

  /// Makes checks begun before now stale, when a session ends in any way
  /// (an expired session leaves AuthBloc authenticated, so [clear] does not
  /// run for it). A stored link stays: it was stored while signed out.
  void endSession() => _generation++;

  /// Drops any pending link, e.g. on sign-out.
  void clear() {
    _generation++;
    _storedAt = null;
    super.consume();
  }
}
