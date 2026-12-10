import 'package:flutter/foundation.dart';

import '../../../core/api/session_cleanup.dart';

/// Saved, pinned, comment-count and reaction values a PostCard shows after the
/// user acted on it, kept per post id so they survive the card scrolling out of
/// the list and back in.
///
/// The feed does not keep scrolled-away cards alive, so these values are the
/// only per-post state a card carries across a re-mount. An entry is dropped
/// when the session ends (logout and an expired session both run
/// [SessionCleanup]), when it was last written more than [maxAge] (10 minutes)
/// ago, and when the map grows past [maxEntries] (the entry written longest ago
/// first).
///
/// The post model can overrule a value, except the reaction. When a new model
/// of the same post says something else than the saved, pinned or comment-count
/// value stored here, PostCard.didUpdateWidget clears that value. The reaction
/// is never cleared by the model: the model does not carry the viewer's
/// reaction reliably (it is loaded once, and some lists leave it out), so the
/// stored reaction stands until the viewer reacts again or it ages out.
///
/// A write that waits for a request must not land in the next account's map if
/// the session ended meanwhile: see [generation].
class PostCardOverrides {
  PostCardOverrides._();

  static const int maxEntries = 500;

  /// How long an entry is trusted after it was last written. A post the user
  /// acted on is on screen for minutes at most; after that the value is more
  /// likely out of date (changed on another device, or by someone else) than
  /// useful, and the post model or the server is the better source.
  static const Duration maxAge = Duration(minutes: 10);

  /// Clock for the age of entries; tests replace it.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  static final _Session _session = _Session();

  /// Counts the sessions that ended. A write that comes after an await reads it
  /// before the await and passes it to the setter ([setSaved], [setPinned],
  /// [setCommentsCount], [setReaction]) as `generation:`; the setter ignores the
  /// write when a session ended in between, because the answer belongs to the
  /// account that left and must not be shown to the next one.
  static int get generation => _session.generation;

  /// Entries held. One past [maxAge] still counts until a read or a write
  /// notices it.
  static int get length => _session.entries.length;

  static bool? isSaved(String postId) => _live(postId)?.isSaved;
  static bool? isPinned(String postId) => _live(postId)?.isPinned;
  static int? commentsCount(String postId) => _live(postId)?.commentsCount;

  /// Whether the viewer changed or removed their reaction on the post, which
  /// [reaction] then returns (null once removed). False means the post model's
  /// currentUserReaction stands.
  static bool hasReaction(String postId) => _live(postId)?.reactionSet ?? false;
  static String? reaction(String postId) => _live(postId)?.reaction;

  /// Null means "show the post model's value again". A write after an await
  /// passes the [generation] it read before the await.
  static void setSaved(String postId, bool? value, {int? generation}) =>
      _update(postId, (entry) => entry.isSaved = value, generation: generation);

  static void setPinned(String postId, bool? value, {int? generation}) =>
      _update(postId, (entry) => entry.isPinned = value, generation: generation);

  /// The count is the one the server holds, comments the viewer hid included:
  /// whoever shows it takes the viewer's hidden comments off it.
  static void setCommentsCount(String postId, int? value, {int? generation}) =>
      _update(postId, (entry) => entry.commentsCount = value, generation: generation);

  /// Unlike the setters above, null is a value here: "the viewer removed their
  /// reaction", which must not fall back to the post model's older reaction.
  static void setReaction(String postId, String? reactionId, {int? generation}) =>
      _update(postId, (entry) {
        entry.reactionSet = true;
        entry.reaction = reactionId;
      }, generation: generation);

  /// The end of a session: forgets everything, and every write that waits for a
  /// request stops counting (see [generation]).
  static void clear() {
    _session.entries.clear();
    _session.generation++;
  }

  /// The entry of [postId], or null when there is none or it is older than
  /// [maxAge] (a clock moved backwards counts as too old). An old one is dropped.
  static _Entry? _live(String postId) {
    final entries = _session.entries;
    final entry = entries[postId];
    if (entry == null) return null;
    final age = now().difference(entry.at);
    if (age >= Duration.zero && age <= maxAge) return entry;
    entries.remove(postId);
    return null;
  }

  static void _update(String postId, void Function(_Entry entry) change, {int? generation}) {
    // The session this write belongs to ended while it waited: not for the next account.
    if (generation != null && generation != _session.generation) return;
    final entries = _session.entries;
    // An entry past its age is gone: a write must not bring its values back.
    final entry = _live(postId) ?? _Entry();
    // Remove and re-insert so a touched entry moves to the newest end.
    entries.remove(postId);
    change(entry);
    if (entry.isEmpty) return;
    entry.at = now();
    entries[postId] = entry;
    while (entries.length > maxEntries) {
      entries.remove(entries.keys.first);
    }
  }
}

/// What belongs to the signed-in session, made on first use. Making it also
/// registers the end of the session, so neither the entries nor [generation]
/// can be used before that is in place.
class _Session {
  _Session() {
    // One account's overrides are never shown to the next.
    SessionCleanup.register(PostCardOverrides.clear);
  }

  // A map literal iterates in insertion order, so keys.first is the oldest entry.
  final Map<String, _Entry> entries = <String, _Entry>{};
  int generation = 0;
}

class _Entry {
  /// When the entry was last written; set when it is stored.
  late DateTime at;
  bool? isSaved;
  bool? isPinned;
  int? commentsCount;
  bool reactionSet = false;
  String? reaction;

  bool get isEmpty => isSaved == null && isPinned == null && commentsCount == null && !reactionSet;
}
