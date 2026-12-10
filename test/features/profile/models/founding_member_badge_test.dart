import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/data/models/user_profile.dart';

void main() {
  group('UserProfile.hasBadge', () {
    test('is true only when the API says so', () {
      expect(UserProfile.fromJson({'hasBadge': true}).hasBadge, isTrue);
      expect(UserProfile.fromJson({'hasBadge': false}).hasBadge, isFalse);
    });

    test('defaults to false when the field is missing or not a bool', () {
      expect(UserProfile.fromJson(<String, dynamic>{}).hasBadge, isFalse);
      expect(UserProfile.fromJson({'hasBadge': null}).hasBadge, isFalse);
      expect(UserProfile.fromJson({'hasBadge': 'true'}).hasBadge, isFalse);
    });

    test('survives copyWith and is never sent back to the server', () {
      final profile = UserProfile(hasBadge: true);
      expect(profile.copyWith(aboutMe: 'hi').hasBadge, isTrue);
      expect(profile.copyWith(hasBadge: false).hasBadge, isFalse);
      expect(profile.toJson().containsKey('hasBadge'), isFalse);
    });
  });
}
