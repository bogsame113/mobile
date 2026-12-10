import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';

void main() {
  group('PostPrivacy', () {
    group('value getter', () {
      test('public returns "Public"', () {
        expect(PostPrivacy.public.value, equals('Public'));
      });

      test('connectionsOnly returns "ConnectionsOnly"', () {
        expect(PostPrivacy.connectionsOnly.value, equals('ConnectionsOnly'));
      });

      test('onlyMe returns "OnlyMe"', () {
        expect(PostPrivacy.onlyMe.value, equals('OnlyMe'));
      });
    });

    group('fromString', () {
      test('parses "Public" to public', () {
        expect(PostPrivacy.fromString('Public'), equals(PostPrivacy.public));
      });

      test('parses "ConnectionsOnly" to connectionsOnly', () {
        expect(PostPrivacy.fromString('ConnectionsOnly'), equals(PostPrivacy.connectionsOnly));
      });

      test('parses "OnlyMe" to onlyMe', () {
        expect(PostPrivacy.fromString('OnlyMe'), equals(PostPrivacy.onlyMe));
      });

      test('returns public for null', () {
        expect(PostPrivacy.fromString(null), equals(PostPrivacy.public));
      });

      test('returns public for empty string', () {
        expect(PostPrivacy.fromString(''), equals(PostPrivacy.public));
      });

      test('returns public for invalid value', () {
        expect(PostPrivacy.fromString('invalid'), equals(PostPrivacy.public));
      });

      test('returns public for lowercase "public"', () {
        // Case-sensitive - should return default
        expect(PostPrivacy.fromString('public'), equals(PostPrivacy.public));
      });
    });

    group('toString', () {
      test('public toString returns "Public"', () {
        expect(PostPrivacy.public.toString(), equals('Public'));
      });

      test('connectionsOnly toString returns "ConnectionsOnly"', () {
        expect(PostPrivacy.connectionsOnly.toString(), equals('ConnectionsOnly'));
      });

      test('onlyMe toString returns "OnlyMe"', () {
        expect(PostPrivacy.onlyMe.toString(), equals('OnlyMe'));
      });
    });
  });
}
