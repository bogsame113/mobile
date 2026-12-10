/// Result of `POST /v1/auth/invitation/validate`. `hasCapacity` is null when
/// the code is not valid (the backend omits it).
class InviteValidation {
  final bool valid;
  final String? inviterFirstName;
  final bool? hasCapacity;

  const InviteValidation({
    required this.valid,
    this.inviterFirstName,
    this.hasCapacity,
  });

  factory InviteValidation.fromJson(Map<String, dynamic> json) => InviteValidation(
        valid: json['valid'] as bool? ?? false,
        inviterFirstName: json['inviter_first_name'] as String?,
        hasCapacity: json['has_capacity'] as bool?,
      );
}

/// The current user's own invitation, from `GET /v1/auth/me/invitation`.
class MyInvitation {
  final String token;
  final String url;
  final int usesCount;
  final int inviteLimit;
  final int remaining;

  const MyInvitation({
    required this.token,
    required this.url,
    required this.usesCount,
    required this.inviteLimit,
    required this.remaining,
  });

  factory MyInvitation.fromJson(Map<String, dynamic> json) => MyInvitation(
        token: json['token'] as String? ?? '',
        url: json['url'] as String? ?? '',
        usesCount: json['uses_count'] as int? ?? 0,
        inviteLimit: json['invite_limit'] as int? ?? 0,
        remaining: json['remaining'] as int? ?? 0,
      );
}

enum InviteStatus { pending, confirmed, revoked }

/// One person who signed up with the current user's code, from
/// `GET /v1/auth/me/invitation/uses`. [id] is the invitation use, not the user.
class InvitedUser {
  final String id;
  final String inviteeUserId;
  final String firstName;
  final String lastName;
  final String? profilePic;
  final int level;
  final InviteStatus status;
  final DateTime usedAt;
  final DateTime? revokedAt;
  final bool canRevoke;

  const InvitedUser({
    required this.id,
    required this.inviteeUserId,
    required this.firstName,
    required this.lastName,
    required this.level,
    required this.status,
    required this.usedAt,
    required this.canRevoke,
    this.profilePic,
    this.revokedAt,
  });

  String get fullName => '$firstName $lastName'.trim();

  /// Whole days since the code was used, never negative.
  int daysSince(DateTime now) {
    final days = now.difference(usedAt).inDays;
    return days < 0 ? 0 : days;
  }

  /// A backend older than this screen omits the new fields; those default to
  /// the safe reading: pending and not revocable.
  factory InvitedUser.fromJson(Map<String, dynamic> json) => InvitedUser(
        id: json['id'] as String? ?? '',
        inviteeUserId: json['invitee_user_id'] as String? ?? '',
        firstName: json['first_name'] as String? ?? '',
        lastName: json['last_name'] as String? ?? '',
        profilePic: json['profile_pic'] as String?,
        level: json['level'] as int? ?? 1,
        status: switch (json['status']) {
          'confirmed' => InviteStatus.confirmed,
          'revoked' => InviteStatus.revoked,
          _ => InviteStatus.pending,
        },
        usedAt: DateTime.parse(json['used_at'] as String).toLocal(),
        revokedAt: DateTime.tryParse(json['revoked_at'] as String? ?? '')?.toLocal(),
        canRevoke: json['can_revoke'] as bool? ?? false,
      );
}

/// The server refused a revoke because the invitation is already revoked or
/// the invited user has reached Level 2.
class InviteNotRevocableException implements Exception {
  const InviteNotRevocableException();
}
