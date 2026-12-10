import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/data/models/email_verification_models.dart';

void main() {
  group('EmailOtpRequest', () {
    test('serializes registration request payload', () {
      const request = EmailOtpRequest(
        emailAddress: 'new.user@example.com',
        purpose: EmailOtpPurpose.registration,
      );

      expect(request.toJson(), {
        'email_address': 'new.user@example.com',
        'purpose': 'registration',
      });
    });
  });

  group('EmailOtpRequestResponse', () {
    test('parses request response json', () {
      final response = EmailOtpRequestResponse.fromJson({
        'email_address': 'new.user@example.com',
        'purpose': 'registration',
        'claim_status': 'PENDING',
        'expires_at': '2026-06-30T12:34:56.000Z',
        'attempt_count': 0,
        'resend_count': 1,
        'message': 'OTP sent successfully',
      });

      expect(response.emailAddress, 'new.user@example.com');
      expect(response.purpose, 'registration');
      expect(response.claimStatus, 'PENDING');
      expect(response.expiresAt, DateTime.parse('2026-06-30T12:34:56.000Z'));
      expect(response.attemptCount, 0);
      expect(response.resendCount, 1);
      expect(response.message, 'OTP sent successfully');
    });
  });

  group('EmailOtpClaimRequest', () {
    test('serializes claim request payload', () {
      const request = EmailOtpClaimRequest(
        emailAddress: 'new.user@example.com',
        otp: '123456',
        purpose: EmailOtpPurpose.registration,
      );

      expect(request.toJson(), {
        'email_address': 'new.user@example.com',
        'otp': '123456',
        'purpose': 'registration',
      });
    });
  });

  group('EmailOtpClaimResponse', () {
    test('parses claim response json', () {
      final response = EmailOtpClaimResponse.fromJson({
        'email_address': 'new.user@example.com',
        'purpose': 'registration',
        'claim_status': 'CLAIMED',
        'claim_token': 'claim-token-123',
        'expires_at': '2026-06-30T12:34:56.000Z',
        'message': 'OTP claimed successfully',
      });

      expect(response.emailAddress, 'new.user@example.com');
      expect(response.claimToken, 'claim-token-123');
      expect(response.claimStatus, 'CLAIMED');
      expect(response.expiresAt, DateTime.parse('2026-06-30T12:34:56.000Z'));
      expect(response.message, 'OTP claimed successfully');
    });
  });
}
