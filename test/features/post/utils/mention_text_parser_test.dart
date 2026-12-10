import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/utils/mention_text_parser.dart';

void main() {
  const johnDoe = MentionedUser(
    id: 'user-1',
    firstName: 'John',
    lastName: 'Doe',
  );

  group('MentionTextParser', () {
    test('parses @full name mentions', () {
      final segments = MentionTextParser.parse(
        'Hello @John Doe welcome',
        const [johnDoe],
      );

      expect(segments.length, 3);
      expect(segments[1].isMention, isTrue);
      expect(segments[1].text, '@John Doe');
      expect(segments[1].mentionedUser, johnDoe);
    });

    test('parses plain full name mentions', () {
      final segments = MentionTextParser.parse(
        'Hello John Doe welcome',
        const [johnDoe],
      );

      expect(segments.length, 3);
      expect(segments[1].isMention, isTrue);
      expect(segments[1].text, 'John Doe');
      expect(segments[1].mentionedUser, johnDoe);
    });

    test('containsMentions returns true for plain full name', () {
      expect(
        MentionTextParser.containsMentions(
          'John Doe shared this post',
          const [johnDoe],
        ),
        isTrue,
      );
    });

    test('does not match name fragments inside longer words', () {
      expect(
        MentionTextParser.containsMentions(
          'John Doeson shared this post',
          const [johnDoe],
        ),
        isFalse,
      );
    });
  });
}
