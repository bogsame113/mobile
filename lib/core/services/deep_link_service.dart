import 'package:app_links/app_links.dart';

/// Parses inbound deep links into invite tokens and exposes cold-start
/// (initial link) and warm-stream (while running) token sources backed by
/// the `app_links` plugin.
///
/// Canonical invite link shape: `https://veryfyd.com/invite/{token}`.
class DeepLinkService {
  DeepLinkService({AppLinks? appLinks}) : _appLinks = appLinks ?? AppLinks();

  final AppLinks _appLinks;

  static const String inviteHost = 'veryfyd.com';
  static const String invitePathSegment = 'invite';
  static const String appScheme = 'veryfyd';

  /// Builds the canonical shareable invite URL for [token].
  ///
  /// Single source of truth for the invite-link URL shape: it is assembled
  /// from [inviteHost]/[invitePathSegment] (the same constants
  /// [parseInviteToken] validates against) so build and parse can never drift.
  /// Pure and static so it is unit-testable and round-trips with
  /// [parseInviteToken].
  static String buildInviteUrl(String token) =>
      'https://$inviteHost/$invitePathSegment/${Uri.encodeComponent(token)}';

  /// Builds the app-owned URI encoded into invite QR codes. Unlike the HTTPS
  /// share link, this does not depend on hosted universal/app-link association
  /// files, so a scanner can hand it directly to the installed app.
  static String buildInviteAppUrl(String token) =>
      '$appScheme://$invitePathSegment/${Uri.encodeComponent(token)}';

  /// Extracts the invite token from [uri], or returns null if [uri] is not a
  /// valid invite link.
  ///
  /// Pure and static so it is fully unit-testable without constructing the
  /// `app_links` plugin. A valid link has scheme `https`, host
  /// [inviteHost] (case-insensitive), and exactly two path segments:
  /// [invitePathSegment] followed by a non-empty token. A trailing slash
  /// (e.g. `/invite/{token}/`) is tolerated by dropping the empty segment it
  /// produces. Query and fragment are ignored. The token is returned as-is;
  /// it is not decoded further.
  static String? parseInviteToken(Uri uri) {
    final isWebInvite =
        uri.scheme == 'https' && uri.host.toLowerCase() == inviteHost;
    final isAppInvite =
        uri.scheme == appScheme && uri.host == invitePathSegment;
    if (!isWebInvite && !isAppInvite) return null;

    final segments = List<String>.from(uri.pathSegments);
    if (segments.isNotEmpty && segments.last.isEmpty) {
      segments.removeLast();
    }

    final expectedSegments = isAppInvite ? 1 : 2;
    if (segments.length != expectedSegments) return null;
    if (isWebInvite && segments[0] != invitePathSegment) return null;

    final token = segments[isAppInvite ? 0 : 1];
    if (token.isEmpty) return null;

    return token;
  }

  static const String signupPathSegment = 'signup';
  static const String signupInviteParam = 'invite';

  /// Extracts the registration invitation code from a signup link
  /// (`https://veryfyd.com/signup?invite={code}`), or returns null if [uri]
  /// is not one.
  ///
  /// These links are minted by auth-service (`SIGNUP_URL_BASE`) and shown as
  /// the Invite Friends QR. Same scheme/host rules as [parseInviteToken]; the
  /// path must be exactly `/signup` (trailing slash tolerated) and the
  /// trimmed `invite` query value must be non-empty. Malformed
  /// percent-encoding (which makes the decoded getters throw) returns null.
  static String? parseSignupInviteCode(Uri uri) {
    if (uri.scheme != 'https') return null;
    if (uri.host.toLowerCase() != inviteHost) return null;

    try {
      final segments = List<String>.from(uri.pathSegments);
      if (segments.isNotEmpty && segments.last.isEmpty) {
        segments.removeLast();
      }
      if (segments.length != 1 || segments[0] != signupPathSegment) return null;

      final code = uri.queryParameters[signupInviteParam]?.trim();
      if (code == null || code.isEmpty) return null;

      return code;
    } on FormatException {
      return null;
    }
  }

  /// Emits registration invitation codes from signup links. `uriLinkStream`
  /// also delivers the link that launched the app cold (app_links >= 6), so
  /// this single stream covers cold start as well as links received while
  /// running — no separate initial-link read, which would deliver it twice.
  Stream<String> signupInviteCodeStream() {
    return _appLinks.uriLinkStream
        .map(parseSignupInviteCode)
        .where((code) => code != null)
        .cast<String>();
  }

  static const String profilePathSegment = 'profile';
  static final RegExp _userIdPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  /// Extracts the user id from a profile link (`veryfyd://profile/{userId}`),
  /// or returns null if [uri] is not one.
  ///
  /// VChat opens these when a sender's name or picture is tapped. The path
  /// must be exactly one segment (trailing slash tolerated) holding a UUID
  /// user id; anything else is rejected because the link comes from outside
  /// the app. Query and fragment are ignored.
  static String? parseProfileUserId(Uri uri) {
    if (uri.scheme != appScheme || uri.host != profilePathSegment) return null;

    final List<String> segments;
    try {
      segments = List<String>.from(uri.pathSegments);
    } on FormatException {
      // Malformed percent-encoding: any app can send this link.
      return null;
    }
    if (segments.isNotEmpty && segments.last.isEmpty) {
      segments.removeLast();
    }
    if (segments.length != 1) return null;

    final userId = segments[0];
    if (!_userIdPattern.hasMatch(userId)) return null;

    // Ids are compared with `==` (own-profile check, duplicate window), so
    // normalise to the backend's lowercase form.
    return userId.toLowerCase();
  }

  /// Emits user ids from profile links. Like [signupInviteCodeStream], the
  /// stream also carries the link that launched the app cold.
  Stream<String> profileUserIdStream() {
    return _appLinks.uriLinkStream
        .map(parseProfileUserId)
        .where((userId) => userId != null)
        .cast<String>();
  }

  /// Returns the invite token from the link that launched the app cold, or
  /// null if there was none or it was not a valid invite link.
  Future<String?> getInitialInviteToken() async {
    final uri = await _appLinks.getInitialLink();
    return uri == null ? null : parseInviteToken(uri);
  }

  /// Emits invite tokens for deep links received while the app is running.
  /// Links that are not valid invite links are filtered out.
  Stream<String> inviteTokenStream() {
    return _appLinks.uriLinkStream
        .map(parseInviteToken)
        .where((token) => token != null)
        .cast<String>();
  }
}
