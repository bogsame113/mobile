import 'package:shared_preferences/shared_preferences.dart';

/// Things that belong to one signed-in account and must be dropped when that
/// session ends (logout, expired session): in-memory lists and caches, and the
/// few keys stored on the device without a user id.
///
/// A holder registers itself once; [run] is called where the session ends.
/// A failing hook never stops the others. Stored keys are removed with
/// [clearStoredKeys], next to the tokens, because a hook cannot be awaited.
class SessionCleanup {
  const SessionCleanup._();

  /// Stored on the device without a user id, so they leave with the session.
  static const String recentSearchesKey = 'recent_searches';
  static const String recentCommunitySearchesKey = 'recent_community_searches';
  static const String pendingOutgoingRequestsKey = 'pending_outgoing_requests';
  static const String authCapabilitiesKey = 'auth_capabilities';

  static final Set<void Function()> _hooks = <void Function()>{};

  static void register(void Function() hook) => _hooks.add(hook);

  static void run() {
    for (final hook in List<void Function()>.of(_hooks)) {
      try {
        hook();
      } catch (_) {}
    }
  }

  /// Removes what the account that just left stored on the device.
  static Future<void> clearStoredKeys(SharedPreferences prefs) async {
    for (final key in const [
      recentSearchesKey,
      recentCommunitySearchesKey,
      pendingOutgoingRequestsKey,
      authCapabilitiesKey,
    ]) {
      await prefs.remove(key);
    }
  }
}
