/// Holds a single inbound invite token that arrived while the user was not yet
/// authenticated, so it can be resumed once authentication completes.
///
/// Deliberately tiny and stateful: [store] overwrites any previously pending
/// token (the newest inbound link wins), and [consume] returns the token and
/// clears it so a token is never redeemed twice.
class PendingInviteService {
  String? _token;

  /// Whether a token is currently waiting to be resumed.
  bool get hasPending => _token != null;

  /// Remembers [token] as the deferred invite to resume after auth.
  void store(String token) {
    _token = token;
  }

  /// Returns the pending token and clears it, or null if none is pending.
  String? consume() {
    final token = _token;
    _token = null;
    return token;
  }
}
