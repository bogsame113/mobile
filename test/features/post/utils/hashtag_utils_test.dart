import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/utils/hashtag_utils.dart';

void main() {
  group('matchesServerFilter', () {
    test('matches a saved tag', () {
      expect(
        HashtagUtils.matchesServerFilter(
          tags: const ['#foo'],
          content: 'hi',
          needle: '#foo',
        ),
        isTrue,
      );
    });

    test('matches the text ignoring case', () {
      expect(
        HashtagUtils.matchesServerFilter(
          tags: const [],
          content: 'Hello #Foo!',
          needle: '#foo',
        ),
        isTrue,
      );
    });

    test('matches part of a longer hashtag in the text, like the server', () {
      expect(
        HashtagUtils.matchesServerFilter(
          tags: const [],
          content: '#funny',
          needle: '#fun',
        ),
        isTrue,
      );
    });

    test('does not match a post without the hashtag', () {
      expect(
        HashtagUtils.matchesServerFilter(
          tags: const [],
          content: 'no tags',
          needle: '#foo',
        ),
        isFalse,
      );
    });

    test('does not match a saved tag without #', () {
      expect(
        HashtagUtils.matchesServerFilter(
          tags: const ['foo'],
          content: '',
          needle: '#foo',
        ),
        isFalse,
      );
    });
  });

  group('matchesCommunityFilter', () {
    test('matches a saved tag ignoring # and case', () {
      expect(
        HashtagUtils.matchesCommunityFilter(
          tags: const ['#News'],
          content: '',
          tag: 'news',
        ),
        isTrue,
      );
    });

    test('matches a hashtag in the text', () {
      expect(
        HashtagUtils.matchesCommunityFilter(
          tags: const [],
          content: '#news today',
          tag: 'news',
        ),
        isTrue,
      );
    });

    test('does not match part of a longer hashtag', () {
      expect(
        HashtagUtils.matchesCommunityFilter(
          tags: const [],
          content: '#newsroom',
          tag: 'news',
        ),
        isFalse,
      );
    });

    test('matches non-English letters', () {
      expect(
        HashtagUtils.matchesCommunityFilter(
          tags: const [],
          content: '#café',
          tag: 'café',
        ),
        isTrue,
      );
    });

    test('does not match the word without #', () {
      expect(
        HashtagUtils.matchesCommunityFilter(
          tags: const [],
          content: 'news',
          tag: 'news',
        ),
        isFalse,
      );
    });
  });
}
