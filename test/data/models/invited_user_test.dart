import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/data/models/invitation_models.dart';

void main() {
  test('parses a full item', () {
    final user = InvitedUser.fromJson({
      'id': 'use-1',
      'invitee_user_id': 'user-1',
      'first_name': 'Maria',
      'last_name': 'Santos',
      'profile_pic': 'file-123',
      'level': 2,
      'status': 'revoked',
      'used_at': '2026-10-08T03:00:00+00:00',
      'revoked_at': '2026-10-10T03:00:00+00:00',
      'can_revoke': true,
    });

    expect(user.id, 'use-1');
    expect(user.inviteeUserId, 'user-1');
    expect(user.fullName, 'Maria Santos');
    expect(user.profilePic, 'file-123');
    expect(user.level, 2);
    expect(user.status, InviteStatus.revoked);
    expect(user.usedAt.toUtc(), DateTime.utc(2026, 10, 8, 3));
    expect(user.revokedAt!.toUtc(), DateTime.utc(2026, 10, 10, 3));
    expect(user.canRevoke, true);
  });

  test('an item from an older backend is pending and not revocable', () {
    final user = InvitedUser.fromJson({
      'invitee_user_id': 'user-1',
      'used_at': '2026-10-08T03:00:00+00:00',
    });

    expect(user.status, InviteStatus.pending);
    expect(user.canRevoke, false);
    expect(user.id, '');
    expect(user.fullName, '');
    expect(user.profilePic, isNull);
    expect(user.revokedAt, isNull);
  });

  test('status values map, and an unknown one is pending', () {
    InviteStatus parse(Object? status) =>
        InvitedUser.fromJson({'status': status, 'used_at': '2026-10-08T03:00:00+00:00'}).status;

    expect(parse('pending'), InviteStatus.pending);
    expect(parse('confirmed'), InviteStatus.confirmed);
    expect(parse('revoked'), InviteStatus.revoked);
    expect(parse('something-new'), InviteStatus.pending);
    expect(parse(null), InviteStatus.pending);
  });

  test('daysSince counts whole days and never goes negative', () {
    final usedAt = DateTime(2026, 10, 8, 12);
    final user = InvitedUser(
      id: 'use-1',
      inviteeUserId: 'user-1',
      firstName: 'Maria',
      lastName: 'Santos',
      level: 1,
      status: InviteStatus.pending,
      usedAt: usedAt,
      canRevoke: true,
    );

    expect(user.daysSince(usedAt.add(const Duration(hours: 23))), 0);
    expect(user.daysSince(usedAt.add(const Duration(days: 3, hours: 1))), 3);
    expect(user.daysSince(usedAt.subtract(const Duration(days: 1))), 0);
  });
}
