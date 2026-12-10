class HashtagUtils {
  static final RegExp _hashtagPattern = RegExp(r'#[A-Za-z0-9_]+');
  static final RegExp _validHashtagPattern = RegExp(r'^#[A-Za-z0-9_]+$');

  static Iterable<RegExpMatch> matches(String text) {
    if (text.isEmpty) return const <RegExpMatch>[];
    return _hashtagPattern.allMatches(text);
  }

  static bool containsHashtags(String text) {
    if (text.isEmpty) return false;
    return _hashtagPattern.hasMatch(text);
  }

  static String? normalize(String? hashtag) {
    if (hashtag == null) return null;
    final trimmed = hashtag.trim();
    if (trimmed.isEmpty) return null;

    final candidate = trimmed.startsWith('#') ? trimmed : '#$trimmed';
    if (!_validHashtagPattern.hasMatch(candidate)) {
      return null;
    }
    return candidate.toLowerCase();
  }

  /// post-service's hashtag filter for the main feed: a saved tag equal to
  /// [needle] (from [normalize], e.g. "#foo"), or [needle] anywhere in the
  /// text ignoring case, so "#fun" also matches "#funny".
  static bool matchesServerFilter({
    required List<String> tags,
    required String content,
    required String needle,
  }) {
    return tags.any((tag) => tag.trim().toLowerCase() == needle) ||
        content.toLowerCase().contains(needle);
  }

  /// The hashtag filter the Recent feed applies to community posts on the
  /// phone: [tag] (no "#", lowercased) must be exactly one of the post's tags
  /// or of the hashtags in its text.
  static bool matchesCommunityFilter({
    required List<String> tags,
    required String content,
    required String tag,
  }) {
    final tokens = {
      ...tags.map(
        (value) => value.replaceFirst(RegExp(r'^#'), '').toLowerCase(),
      ),
      ...RegExp(r'#([\p{L}\p{N}_]+)', unicode: true)
          .allMatches(content)
          .map((match) => match.group(1)!.toLowerCase()),
    };
    return tokens.contains(tag);
  }

  static List<String> extract(String text, {int? limit}) {
    if (text.isEmpty) return const <String>[];

    final deduped = <String>{};
    for (final match in matches(text)) {
      final normalized = normalize(match.group(0));
      if (normalized == null) continue;
      deduped.add(normalized);
      if (limit != null && deduped.length >= limit) {
        break;
      }
    }
    return deduped.toList(growable: false);
  }
}
