enum CommunityRole {
  creator,
  admin,
  moderator,
  contributor,
  member;

  static CommunityRole fromString(String? value) {
    switch (value?.toLowerCase()) {
      case 'creator':
        return CommunityRole.creator;
      case 'admin':
        return CommunityRole.admin;
      case 'moderator':
        return CommunityRole.moderator;
      case 'contributor':
        return CommunityRole.contributor;
      default:
        return CommunityRole.member;
    }
  }

  String toApiString() {
    switch (this) {
      case CommunityRole.creator:
        return 'creator';
      case CommunityRole.admin:
        return 'admin';
      case CommunityRole.moderator:
        return 'moderator';
      case CommunityRole.contributor:
        return 'contributor';
      case CommunityRole.member:
        return 'member';
    }
  }

  bool get isModerator =>
      this == CommunityRole.creator ||
      this == CommunityRole.admin ||
      this == CommunityRole.moderator;

  bool get isAdmin =>
      this == CommunityRole.creator || this == CommunityRole.admin;

  String get displayLabel {
    switch (this) {
      case CommunityRole.creator:
        return 'Creator';
      case CommunityRole.admin:
        return 'Admin';
      case CommunityRole.moderator:
        return 'Moderator';
      case CommunityRole.contributor:
        return 'Contributor';
      case CommunityRole.member:
        return 'Member';
    }
  }
}
