enum CommunityAccessType {
  public,
  private,
  inviteOnly;

  static CommunityAccessType fromString(String? value) {
    switch (value?.toLowerCase()) {
      case 'invite_only':
        return CommunityAccessType.inviteOnly;
      case 'private':
        return CommunityAccessType.private;
      default:
        return CommunityAccessType.public;
    }
  }

  String toApiString() {
    switch (this) {
      case CommunityAccessType.inviteOnly:
        return 'invite_only';
      case CommunityAccessType.private:
        return 'private';
      case CommunityAccessType.public:
        return 'public';
    }
  }

  bool get isPublic => this == CommunityAccessType.public;
}
