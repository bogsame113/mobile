import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/data/models/registration_models.dart';
import 'package:veryfyd/features/legal/legal_versions.dart';

void main() {
  group('RegistrationRequest.toJson', () {
    test('includes terms_accepted and attested versions', () {
      const request = RegistrationRequest(
        firstName: 'John',
        lastName: 'Doe',
        birthdate: '1990-05-15T00:00:00.000',
        gender: 'Male',
        email: 'john@example.com',
        password: 'Password123!',
        termsAccepted: true,
        termsVersion: LegalVersions.termsVersion,
        privacyVersion: LegalVersions.privacyVersion,
        inviteToken: 'ABC123',
        claimToken: 'ct-0',
      );

      final json = request.toJson();

      expect(json['terms_accepted'], isTrue);
      expect(json['email'], 'john@example.com');
      expect(json['terms_version'], LegalVersions.termsVersion);
      expect(json['privacy_version'], LegalVersions.privacyVersion);
      expect(json['invite_token'], 'ABC123');
    });

    RegistrationRequest withToken(String? claimToken) => RegistrationRequest(
      firstName: 'John',
      lastName: 'Doe',
      birthdate: '1990-05-15T00:00:00.000',
      gender: 'Male',
      email: 'john@example.com',
      password: 'Password123!',
      termsAccepted: true,
      termsVersion: LegalVersions.termsVersion,
      privacyVersion: LegalVersions.privacyVersion,
      inviteToken: 'ABC123',
      claimToken: claimToken,
    );

    test('sends the claim token under the snake_case key claim_token', () {
      final json = withToken('ct-1').toJson();

      expect(json['claim_token'], 'ct-1');
      expect(json.containsKey('claimToken'), isFalse);
    });

    test('trims the claim token it sends', () {
      expect(withToken('  ct-1 ').toJson()['claim_token'], 'ct-1');
    });

    test('leaves claim_token out when the token is null, empty or blank', () {
      for (final token in <String?>[null, '', '   ']) {
        expect(withToken(token).toJson().containsKey('claim_token'), isFalse, reason: '$token');
      }
    });

    test('requests that differ only by claim token are not equal', () {
      expect(withToken('a'), isNot(equals(withToken('b'))));
    });
  });
}
