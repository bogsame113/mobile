import '../models/post_model.dart';

/// Represents a segment of text that may or may not be a mention
class MentionSegment {
  final String text;
  final bool isMention;
  final MentionedUser? mentionedUser;

  const MentionSegment({
    required this.text,
    required this.isMention,
    this.mentionedUser,
  });
}

/// Utility class for parsing post content and identifying mentioned user names.
/// 
/// This parser matches `@FirstName LastName` patterns in the content against
/// the provided list of mentioned users. Only patterns that match a user in
/// the `mentionedUsers` list are treated as mentions - other `@` symbols
/// remain as plain text.
class MentionTextParser {
  /// Parses the given content and returns a list of [MentionSegment]s.
  /// 
  /// Each segment is either:
  /// - A mention (isMention=true) with the associated [MentionedUser]
  /// - Plain text (isMention=false)
  /// 
  /// The parser only identifies mentions that match users in [mentionedUsers].
  /// Non-matching `@` patterns are treated as plain text.
  static List<MentionSegment> parse(
    String content,
    List<MentionedUser> mentionedUsers,
  ) {
    if (content.isEmpty || mentionedUsers.isEmpty) {
      return [MentionSegment(text: content, isMention: false)];
    }

    final segments = <MentionSegment>[];
    var remainingContent = content;

    while (remainingContent.isNotEmpty) {
      int earliestIndex = -1;
      MentionedUser? matchedUser;
      String? matchedPattern;

      for (final user in mentionedUsers) {
        final match = _findMentionMatch(remainingContent, user);
        if (match == null) continue;

        if (earliestIndex == -1 || match.index < earliestIndex) {
          earliestIndex = match.index;
          matchedUser = match.user;
          matchedPattern = match.pattern;
        }
      }

      if (earliestIndex == -1 || matchedUser == null || matchedPattern == null) {
        // No more mentions found - add remaining content as plain text
        if (remainingContent.isNotEmpty) {
          segments.add(MentionSegment(text: remainingContent, isMention: false));
        }
        break;
      }

      // Add text before the mention as plain text
      if (earliestIndex > 0) {
        segments.add(
          MentionSegment(
            text: remainingContent.substring(0, earliestIndex),
            isMention: false,
          ),
        );
      }

      // Add the mention segment
      segments.add(
        MentionSegment(
          text: matchedPattern,
          isMention: true,
          mentionedUser: matchedUser,
        ),
      );

      // Move past the matched pattern
      remainingContent = remainingContent.substring(
        earliestIndex + matchedPattern.length,
      );
    }

    return segments;
  }

  /// Checks if the given content contains any mentions from the provided list.
  static bool containsMentions(
    String content,
    List<MentionedUser> mentionedUsers,
  ) {
    if (content.isEmpty || mentionedUsers.isEmpty) {
      return false;
    }

    for (final user in mentionedUsers) {
      if (_findMentionMatch(content, user) != null) {
        return true;
      }
    }

    return false;
  }

  static _MentionMatch? _findMentionMatch(String content, MentionedUser user) {
    final fullName = user.fullName.trim();
    if (content.isEmpty || fullName.isEmpty) return null;

    final atPattern = '@$fullName';
    final atIndex = _findPatternIndex(
      content,
      atPattern,
      allowAtPrefix: true,
    );
    final plainIndex = _findPatternIndex(
      content,
      fullName,
      allowAtPrefix: false,
    );

    if (atIndex == -1 && plainIndex == -1) {
      return null;
    }

    if (atIndex != -1 && (plainIndex == -1 || atIndex <= plainIndex)) {
      return _MentionMatch(index: atIndex, pattern: atPattern, user: user);
    }

    return _MentionMatch(index: plainIndex, pattern: fullName, user: user);
  }

  static int _findPatternIndex(
    String content,
    String pattern, {
    required bool allowAtPrefix,
  }) {
    var searchStart = 0;

    while (searchStart < content.length) {
      final index = content.indexOf(pattern, searchStart);
      if (index == -1) return -1;

      final end = index + pattern.length;
      final hasValidLeadingBoundary =
          index == 0 || _isBoundaryCharacter(content[index - 1]);
      final hasValidTrailingBoundary =
          end == content.length || _isBoundaryCharacter(content[end]);
      final hasInvalidAtPrefix =
          !allowAtPrefix && index > 0 && content[index - 1] == '@';

      if (hasValidLeadingBoundary &&
          hasValidTrailingBoundary &&
          !hasInvalidAtPrefix) {
        return index;
      }

      searchStart = index + 1;
    }

    return -1;
  }

  static bool _isBoundaryCharacter(String character) {
    return !RegExp(r'[A-Za-z0-9_]').hasMatch(character);
  }
}

class _MentionMatch {
  const _MentionMatch({
    required this.index,
    required this.pattern,
    required this.user,
  });

  final int index;
  final String pattern;
  final MentionedUser user;
}
