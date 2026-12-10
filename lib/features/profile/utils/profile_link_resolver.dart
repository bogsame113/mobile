import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';

/// What to do with a `veryfyd://profile/{userId}` link.
enum ProfileLinkOutcome {
  /// Open the profile page.
  open,

  /// Signed out (or the session ended) mid-check: drop the link. Whoever
  /// signs in next may be someone else, so it is not kept for them.
  signedOut,

  /// Offline, timed out or the server failed: ask the user to retry.
  failed,

  /// The account's capabilities do not allow viewing other profiles.
  notAllowed,

  /// The account's capabilities do not allow viewing its own profile.
  ownNotAllowed,

  /// The viewer has not completed basic verification.
  needsVerification,

  /// Blocked, deleted or missing.
  unavailable,
}

/// Decides whether a profile link may open, without touching the UI.
///
/// Request budget per link: one `getFullProfile` for the signed-in user (a
/// fresh read, never the cached copy), plus one `checkProfileAccess` when the
/// link is for someone else. The page reuses the profile that check read.
/// A blocked user answers 401, which ApiClient first takes for an expired
/// token: one refresh and one replay, so four requests in that case.
class ProfileLinkResolver {
  ProfileLinkResolver({
    required this.loadCurrentUser,
    required this.checkAccess,
    required this.isSignedIn,
    required this.canView,
    this.onCurrentUser,
    this.timeout = const Duration(seconds: 10),
  });

  final Future<UserFullProfile?> Function() loadCurrentUser;
  final Future<ProfileAccess> Function(String userId) checkAccess;
  final Future<bool> Function() isSignedIn;

  /// Capability check, e.g. `canViewOwnProfile` / `canViewOtherProfiles`.
  final bool Function({required bool isOwn}) canView;

  /// Called with the freshly loaded signed-in user before any gate runs.
  final void Function(UserFullProfile currentUser)? onCurrentUser;

  final Duration timeout;

  Future<ProfileLinkOutcome> resolve(String userId) async {
    UserFullProfile? currentUser;
    try {
      currentUser = await loadCurrentUser().timeout(timeout);
    } catch (_) {
      // Offline, timed out or rejected: handled below.
    }
    // Signed out (or the session expired) while fetching.
    if (!await isSignedIn()) return ProfileLinkOutcome.signedOut;
    if (currentUser == null) return ProfileLinkOutcome.failed;
    onCurrentUser?.call(currentUser);

    final currentUserId = currentUser.id?.trim().toLowerCase() ?? '';
    final isOwn = currentUserId.isNotEmpty && userId == currentUserId;
    if (!canView(isOwn: isOwn)) {
      return isOwn
          ? ProfileLinkOutcome.ownNotAllowed
          : ProfileLinkOutcome.notAllowed;
    }
    if (!currentUser.hasBasicVerification) {
      return ProfileLinkOutcome.needsVerification;
    }
    if (isOwn) return ProfileLinkOutcome.open;

    // Blocked or deleted users would otherwise open to the page's raw error
    // ("Authentication required" / "User not found"); say so plainly instead.
    ProfileAccess access;
    try {
      access = await checkAccess(userId).timeout(timeout);
    } catch (_) {
      if (await isSignedIn()) return ProfileLinkOutcome.failed;
      return ProfileLinkOutcome.signedOut;
    }
    // The session may have ended during the check (its 401 then looks like
    // "blocked"): don't report the user as unavailable.
    if (!await isSignedIn()) return ProfileLinkOutcome.signedOut;
    switch (access) {
      case ProfileAccess.available:
        return ProfileLinkOutcome.open;
      case ProfileAccess.notAllowed:
        return ProfileLinkOutcome.notAllowed;
      case ProfileAccess.unavailable:
        return ProfileLinkOutcome.unavailable;
    }
  }
}

/// Keeps profile links from piling up while one is being checked (the check
/// can take seconds with nothing on screen, so users tap again): a repeat of
/// the link in flight is ignored, and a newer link makes older ones stale.
class ProfileLinkTracker {
  String? _inFlight;
  int? _inFlightGeneration;
  int _latest = 0;

  /// A ticket for [userId], or null when that link is already being checked
  /// in the same [generation] (see `PendingProfileLink.generation`). A check
  /// begun before a sign-out does not hold back the same link afterwards.
  int? begin(String userId, int generation) {
    if (_inFlight == userId && _inFlightGeneration == generation) return null;
    _inFlight = userId;
    _inFlightGeneration = generation;
    return ++_latest;
  }

  /// Whether no newer link has begun since [ticket].
  bool isLatest(int ticket) => ticket == _latest;

  void end(int ticket) {
    if (ticket == _latest) {
      _inFlight = null;
      _inFlightGeneration = null;
    }
  }
}
