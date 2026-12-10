enum ProfileVisibility {
  public('Public'),
  friendsOnly('FriendsOnly'),
  private('Private');

  const ProfileVisibility(this.apiValue);

  final String apiValue;

  static ProfileVisibility fromApi(String? value) {
    return ProfileVisibility.values.firstWhere(
      (item) => item.apiValue == value,
      orElse: () => ProfileVisibility.public,
    );
  }
}

enum ProfilePreviewAudience {
  public('public'),
  friend('friend');

  const ProfilePreviewAudience(this.apiValue);

  final String apiValue;

  static ProfilePreviewAudience fromApi(String? value) {
    return ProfilePreviewAudience.values.firstWhere(
      (item) => item.apiValue == value,
      orElse: () => ProfilePreviewAudience.public,
    );
  }
}
