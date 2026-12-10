import 'package:flutter/material.dart';
import 'package:safe_text/safe_text.dart';

/// A [TextEditingController] that highlights profane words in red as the user
/// types. Uses [buildTextSpan] to render flagged tokens with a red foreground
/// and a subtle red background tint, while the cursor and selection behaviour
/// remain identical to a normal [TextEditingController].
class ProfanityHighlightController extends TextEditingController {
  ProfanityHighlightController({super.text});

  // Matches AppColors.errorColor — hardcoded here to avoid a BuildContext dep.
  static const Color _flagColor = Color(0xFFE53935);
  static final RegExp _wordPattern = RegExp(r'[A-Za-z0-9_@!+$|#(]+');
  static final RegExp _tokenPattern = RegExp(
    r'([A-Za-z0-9_@!+$|#(]+)|([^A-Za-z0-9_@!+$|#(]+)',
  );
  static final RegExp _letterPattern = RegExp(r'[A-Za-z]');
  static const Map<String, String> _leetMap = {
    '0': 'o',
    '2': 'z',
    '3': 'e',
    '4': 'a',
    '5': 's',
    '6': 'g',
    '7': 't',
    '8': 'b',
    '9': 'g',
    '@': 'a',
    r'$': 's',
    '!': 'i',
    '|': 'i',
    '+': 't',
    '#': 'h',
    '(': 'c',
  };

  bool _isDisposed = false;

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  /// Silently ignore listener registration after disposal.
  ///
  /// [showModalBottomSheet] completes its Future the moment Navigator.pop() is
  /// called, so the calling code disposes controllers while the sheet's exit
  /// animation is still running. During those final frames Flutter may attempt
  /// to re-attach animated-widget listeners to the controller. Returning early
  /// prevents the ChangeNotifier debug assertion from firing.
  @override
  void addListener(VoidCallback listener) {
    if (_isDisposed) return;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    if (_isDisposed) return;
    super.removeListener(listener);
  }

  /// Profanity checking disabled.
  static bool containsProfanity(String text) => false;

  static bool _shouldCheckToken(String token) {
    return _letterPattern.hasMatch(token);
  }

  static bool _isProfaneToken(String token) {
    for (final candidate in _profanityCandidates(token)) {
      // A single letter is incomplete input, not a profane word. The upstream
      // list contains one-character entries such as `f` and `b`, which would
      // otherwise highlight as soon as the user starts typing.
      if (candidate.runes.length == 1) continue;
      // The upstream word list treats `fa` as profane. Since `4` normalizes
      // to `a`, that entry makes incomplete input such as `f4` look profane.
      // Exclude only this false positive so other short blocked terms remain
      // enforced at submission time.
      if (SafeTextFilter.normalizeText(candidate) == 'fa') continue;
      final filtered = SafeTextFilter.filterText(
        text: candidate,
        strategy: const MaskStrategy.full(),
      );
      if (filtered != candidate) return true;
    }
    return false;
  }

  /// Builds spans for [text], highlighting every profane token in red.
  ///
  /// This lets other rich-text controllers compose profanity highlighting
  /// with their own styles, such as validated mentions. Pass
  /// [flagProfanity] as false to keep only the IME composing underline.
  static TextSpan buildHighlightedSpan({
    required String text,
    TextStyle? style,
    TextRange? composingRange,
    int textOffset = 0,
    bool flagProfanity = true,
  }) {
    if (text.isEmpty) {
      return TextSpan(text: text, style: style);
    }
    if ((!flagProfanity || !containsProfanity(text)) &&
        composingRange == null) {
      return TextSpan(text: text, style: style);
    }

    final flagStyle = (style ?? const TextStyle()).copyWith(
      color: _flagColor,
      backgroundColor: _flagColor.withValues(alpha: 0.12),
    );
    final spans = <TextSpan>[];
    for (final match in _tokenPattern.allMatches(text)) {
      final token = match.group(0)!;
      final isProfane =
          flagProfanity &&
          match.group(1) != null &&
          _shouldCheckToken(token) &&
          _isProfaneToken(token);
      _addStyledSpan(
        spans: spans,
        text: token,
        style: isProfane ? flagStyle : style,
        startOffset: textOffset + match.start,
        composingRange: composingRange,
      );
    }
    return TextSpan(children: spans, style: style);
  }

  static void _addStyledSpan({
    required List<TextSpan> spans,
    required String text,
    required TextStyle? style,
    required int startOffset,
    required TextRange? composingRange,
  }) {
    if (composingRange == null || !composingRange.isValid) {
      spans.add(TextSpan(text: text, style: style));
      return;
    }

    final endOffset = startOffset + text.length;
    final composingStart =
        composingRange.start > startOffset ? composingRange.start : startOffset;
    final composingEnd =
        composingRange.end < endOffset ? composingRange.end : endOffset;
    if (composingStart >= composingEnd) {
      spans.add(TextSpan(text: text, style: style));
      return;
    }

    final localStart = composingStart - startOffset;
    final localEnd = composingEnd - startOffset;
    if (localStart > 0) {
      spans.add(TextSpan(text: text.substring(0, localStart), style: style));
    }
    spans.add(
      TextSpan(
        text: text.substring(localStart, localEnd),
        style: (style ?? const TextStyle()).copyWith(
          decoration: TextDecoration.combine([
            if (style?.decoration != null) style!.decoration!,
            TextDecoration.underline,
          ]),
        ),
      ),
    );
    if (localEnd < text.length) {
      spans.add(TextSpan(text: text.substring(localEnd), style: style));
    }
  }

  static Set<String> _profanityCandidates(String token) {
    final lowerToken = token.toLowerCase();
    final candidates = <String>{token, lowerToken};
    candidates.add(_normalizeLeetspeak(lowerToken, oneReplacement: 'i'));

    // '#' and '(' can be leetspeak within a word or ordinary punctuation at
    // a word boundary. Check both interpretations so forms such as `s#it`
    // and `#shit` are detected consistently.
    candidates.addAll(
      lowerToken.split(RegExp(r'[#(]+')).where((part) => part.isNotEmpty),
    );

    if (lowerToken.contains('1')) {
      candidates.add(_normalizeLeetspeak(lowerToken, oneReplacement: 'l'));
    }

    return candidates;
  }

  static String _normalizeLeetspeak(
    String token, {
    required String oneReplacement,
  }) {
    final buffer = StringBuffer();
    for (final codeUnit in token.codeUnits) {
      final char = String.fromCharCode(codeUnit);
      if (char == '1') {
        buffer.write(oneReplacement);
      } else {
        buffer.write(_leetMap[char] ?? char);
      }
    }
    return buffer.toString();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    // Guard: the sheet's exit animation may still render after dispose() is
    // called (showModalBottomSheet completes before the animation finishes).
    if (_isDisposed) return TextSpan(style: style);

    if (withComposing && value.composing.isValid) {
      return buildHighlightedSpan(
        text: value.text,
        style: style,
        composingRange: value.composing,
      );
    }

    final src = value.text;
    if (src.isEmpty) return TextSpan(text: src, style: style);

    // Fast path: per-token check (handles words with surrounding special chars).
    // Do NOT call super.buildTextSpan: the default implementation registers
    // InheritedWidget dependencies (e.g. DefaultTextStyle) that can cause
    // '_dependents.isEmpty' assertion failures when the widget is disposed.
    if (!containsProfanity(src)) {
      return TextSpan(text: src, style: style);
    }

    // Per-token scan so we know exactly which words to highlight.
    final flagStyle = (style ?? const TextStyle()).copyWith(
      color: _flagColor,
      backgroundColor: _flagColor.withValues(alpha: 0.12),
    );

    final spans = <TextSpan>[];
    for (final match in _tokenPattern.allMatches(src)) {
      final token = match.group(0)!;
      if (match.group(1) != null && _shouldCheckToken(token)) {
        // Word token — check individually.
        spans.add(
          TextSpan(
            text: token,
            style: _isProfaneToken(token) ? flagStyle : style,
          ),
        );
      } else {
        // Separator (spaces, punctuation) — always normal style.
        spans.add(TextSpan(text: token, style: style));
      }
    }

    return TextSpan(children: spans, style: style);
  }
}
