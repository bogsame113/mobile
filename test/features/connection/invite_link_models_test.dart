import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/connection/models/invite_link_models.dart';

void main() {
  group('InviteLinkStatus.fromApi', () {
    test('maps each known snake_case value to its enum', () {
      expect(InviteLinkStatus.fromApi('usable'), InviteLinkStatus.usable);
      expect(InviteLinkStatus.fromApi('expired'), InviteLinkStatus.expired);
      expect(InviteLinkStatus.fromApi('revoked'), InviteLinkStatus.revoked);
      expect(InviteLinkStatus.fromApi('exhausted'), InviteLinkStatus.exhausted);
      expect(InviteLinkStatus.fromApi('not_found'), InviteLinkStatus.notFound);
    });

    test('maps unrecognized or null values to unknown', () {
      expect(InviteLinkStatus.fromApi('something_else'), InviteLinkStatus.unknown);
      expect(InviteLinkStatus.fromApi(null), InviteLinkStatus.unknown);
    });
  });

  group('InviteLinkPreview.fromJson', () {
    test('parses a full payload', () {
      final preview = InviteLinkPreview.fromJson({
        'organizationId': 'org-1',
        'organizationName': 'Acme Co',
        'description': 'Join us',
        'coverPhotoUrl': 'https://example.com/cover.jpg',
        'accessType': 'public',
        'status': 'usable',
        'expiresAt': '2026-12-01T00:00:00.000Z',
        'maxUses': 10,
        'useCount': 3,
        'revokedAt': null,
      });

      expect(preview.organizationId, 'org-1');
      expect(preview.organizationName, 'Acme Co');
      expect(preview.description, 'Join us');
      expect(preview.coverPhotoUrl, 'https://example.com/cover.jpg');
      expect(preview.accessType, 'public');
      expect(preview.status, InviteLinkStatus.usable);
      expect(preview.expiresAt, DateTime.parse('2026-12-01T00:00:00.000Z'));
      expect(preview.maxUses, 10);
      expect(preview.useCount, 3);
      expect(preview.revokedAt, isNull);
    });

    test('tolerates a minimal payload with missing optional keys', () {
      final preview = InviteLinkPreview.fromJson({
        'organizationId': 'org-2',
        'organizationName': 'Beta Org',
        'accessType': 'private',
        'status': 'revoked',
      });

      expect(preview.organizationId, 'org-2');
      expect(preview.description, isNull);
      expect(preview.coverPhotoUrl, isNull);
      expect(preview.status, InviteLinkStatus.revoked);
      expect(preview.expiresAt, isNull);
      expect(preview.maxUses, isNull);
      expect(preview.useCount, 0);
      expect(preview.revokedAt, isNull);
    });

    test('parses dates defensively, tolerating malformed strings', () {
      final preview = InviteLinkPreview.fromJson({
        'organizationId': 'org-3',
        'organizationName': 'Gamma Org',
        'accessType': 'public',
        'status': 'expired',
        'expiresAt': 'not-a-date',
        'revokedAt': 12345,
      });

      expect(preview.expiresAt, isNull);
      expect(preview.revokedAt, isNull);
    });
  });

  group('RedeemResult.fromJson', () {
    test('parses a full payload', () {
      final result = RedeemResult.fromJson({
        'outcome': 'joined',
        'organizationId': 'org-1',
        'memberId': 'member-1',
        'isJoined': true,
      });

      expect(result.outcome, 'joined');
      expect(result.organizationId, 'org-1');
      expect(result.memberId, 'member-1');
      expect(result.isJoined, isTrue);
    });

    test('tolerates a minimal payload with missing memberId', () {
      final result = RedeemResult.fromJson({
        'outcome': 'already_member',
        'organizationId': 'org-2',
        'isJoined': true,
      });

      expect(result.memberId, isNull);
      expect(result.isJoined, isTrue);
    });
  });
}
