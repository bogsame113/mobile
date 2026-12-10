import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/connection/blocs/connections_bloc.dart';
import 'package:veryfyd/features/post/pages/hashtag_posts_page.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/utils/hashtag_utils.dart';
import 'package:veryfyd/features/profile/pages/user_profile_view.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';

import '../models/post_model.dart';
import '../utils/mention_text_parser.dart';

/// A widget that renders text with clickable mention spans.
///
/// Mentions are styled with the primary color and navigate to the
/// mentioned user's profile when tapped.
class ClickableMentionText extends StatelessWidget {
  /// The text content to display
  final String content;

  /// List of mentioned users to match against
  final List<MentionedUser> mentionedUsers;

  /// List of tags to match hashtags against
  final List<String> tags;

  /// Callback for hashtag taps
  final ValueChanged<String>? onTagTap;

  /// Whether the current user is verified (affects navigation)
  final bool isVerified;

  /// Maximum number of lines to display (null for unlimited)
  final int? maxLines;

  /// Text overflow behavior
  final TextOverflow? overflow;

  /// Base text style for non-mention text
  final TextStyle? style;

  /// Called when navigation to a profile starts
  final VoidCallback? onNavigationStart;

  /// Called when navigation to a profile ends
  final VoidCallback? onNavigationEnd;

  /// Allows opening mentioned profiles without forcing the verify warning gate.
  final bool allowUnverifiedProfileNavigation;

  const ClickableMentionText({
    super.key,
    required this.content,
    required this.mentionedUsers,
    this.tags = const [],
    this.onTagTap,
    this.isVerified = false,
    this.maxLines,
    this.overflow,
    this.style,
    this.onNavigationStart,
    this.onNavigationEnd,
    this.allowUnverifiedProfileNavigation = false,
  });

  @override
  Widget build(BuildContext context) {
    final hasUserMentions = MentionTextParser.containsMentions(
      content,
      mentionedUsers,
    );
    final hasEveryoneMention = _containsEveryoneMention(content);
    final hasHashtags = HashtagUtils.containsHashtags(content);
    if (!hasUserMentions && !hasEveryoneMention && !hasHashtags) {
      return Text(
        content,
        maxLines: maxLines,
        overflow: overflow,
        style: style,
      );
    }

    final segments =
        hasUserMentions
            ? MentionTextParser.parse(content, mentionedUsers)
            : [MentionSegment(text: content, isMention: false)];
    final spans = <InlineSpan>[];

    for (final segment in segments) {
      if (segment.isMention && segment.mentionedUser != null) {
        spans.add(
          TextSpan(
            text: segment.text,
            style: (style ?? const TextStyle()).copyWith(
              color: AppColors.getPrimary(context),
              fontWeight: FontWeight.w600,
            ),
            recognizer:
                TapGestureRecognizer()
                  ..onTap =
                      () => _navigateToUserProfile(
                        context,
                        segment.mentionedUser!,
                      ),
          ),
        );
      } else {
        _appendInteractiveTextSpans(context, spans, segment.text);
      }
    }

    return Text.rich(
      TextSpan(children: spans),
      maxLines: maxLines,
      overflow: overflow,
    );
  }

  bool _containsEveryoneMention(String value) {
    return RegExp(r'(^|\s)@everyone\b', caseSensitive: false).hasMatch(value);
  }

  void _appendInteractiveTextSpans(
    BuildContext context,
    List<InlineSpan> spans,
    String text,
  ) {
    final pattern = RegExp(r'@everyone\b|#[A-Za-z0-9_]+', caseSensitive: false);
    final tagMap = _buildNormalizedTagMap();
    var lastMatchEnd = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > lastMatchEnd) {
        spans.add(
          TextSpan(
            text: text.substring(lastMatchEnd, match.start),
            style: style,
          ),
        );
      }
      final matchedText = text.substring(match.start, match.end);
      final normalizedHashtag = HashtagUtils.normalize(matchedText);
      if (normalizedHashtag != null) {
        final mappedTag = tagMap[normalizedHashtag.toLowerCase()];
        spans.add(
          TextSpan(
            text: matchedText,
            style: (style ?? const TextStyle()).copyWith(
              color: AppColors.getPrimary(context),
              fontWeight: FontWeight.w600,
            ),
            recognizer:
                TapGestureRecognizer()
                  ..onTap = () {
                    if (mappedTag != null && onTagTap != null) {
                      onTagTap?.call(mappedTag);
                      return;
                    }
                    _navigateToHashtagPage(context, normalizedHashtag);
                  },
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: matchedText,
            style: (style ?? const TextStyle()).copyWith(
              color: AppColors.getPrimary(context),
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      }
      lastMatchEnd = match.end;
    }

    if (lastMatchEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastMatchEnd), style: style));
    }
  }

  Map<String, String> _buildNormalizedTagMap() {
    if (tags.isEmpty) {
      return <String, String>{};
    }

    final normalized = <String, String>{};
    for (final tag in tags) {
      if (tag.isEmpty) continue;
      final trimmed = tag.startsWith('#') ? tag.substring(1) : tag;
      if (trimmed.isEmpty) continue;
      normalized[trimmed.toLowerCase()] = tag;
    }

    return normalized;
  }

  /// Viewing other profiles needs a verified email and selfie, not a
  /// verified passport. Falls back to [isVerified] when no [UserProvider] is
  /// in scope.
  bool _hasProfileViewVerification(BuildContext context) {
    try {
      return context.read<UserProvider>().user.hasBasicVerification;
    } on ProviderNotFoundException {
      return isVerified;
    }
  }

  void _navigateToUserProfile(
    BuildContext context,
    MentionedUser mentionedUser,
  ) async {
    if (!_hasProfileViewVerification(context) &&
        !allowUnverifiedProfileNavigation) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please verify your account to view other profiles.',
          ),
        ),
      );
      return;
    }

    onNavigationStart?.call();

    try {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder:
              (_) => MultiRepositoryProvider(
                providers: [
                  RepositoryProvider<PostRepository>(
                    create: (_) => PostRepository(apiClient: ApiClient.shared()),
                  ),
                  BlocProvider(
                    create:
                        (_) => ConnectionsBloc(
                          apiClient: ApiClient.shared(),
                          profileRepository: ProfileRepository(),
                        ),
                  ),
                ],
                child: UserProfileViewPage(userId: mentionedUser.id),
              ),
        ),
      );
    } finally {
      onNavigationEnd?.call();
    }
  }

  void _navigateToHashtagPage(BuildContext context, String hashtag) async {
    onNavigationStart?.call();

    try {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => HashtagPostsPage(hashtag: hashtag)),
      );
    } finally {
      onNavigationEnd?.call();
    }
  }
}
