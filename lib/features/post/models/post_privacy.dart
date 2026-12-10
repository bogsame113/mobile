/// Enum representing the privacy levels for a post.
///
/// The backend expects exact string values: "Public", "ConnectionsOnly", "OnlyMe"
enum PostPrivacy {
  /// Post is visible to everyone
  public('Public'),

  /// Post is visible only to connected users
  connectionsOnly('ConnectionsOnly'),

  /// Post is visible only to the author
  onlyMe('OnlyMe');

  /// The string value sent to/received from the backend API
  final String value;

  const PostPrivacy(this.value);

  /// Parses a string value from the backend into a PostPrivacy enum.
  ///
  /// Returns [PostPrivacy.public] as a safe default for invalid or unknown values.
  static PostPrivacy fromString(String? value) {
    if (value == null) return PostPrivacy.public;

    switch (value) {
      case 'Public':
        return PostPrivacy.public;
      case 'ConnectionsOnly':
        return PostPrivacy.connectionsOnly;
      case 'OnlyMe':
        return PostPrivacy.onlyMe;
      default:
        return PostPrivacy.public; // Safe default
    }
  }

  @override
  String toString() => value;
}
