import 'package:veryfyd/data/models/user_full_profile.dart';

import 'profile_visibility.dart';

class ProfilePreview {
  final ProfilePreviewAudience audience;
  final ProfileVisibility effectiveVisibility;
  final UserFullProfile profile;

  const ProfilePreview({
    required this.audience,
    required this.effectiveVisibility,
    required this.profile,
  });

  factory ProfilePreview.fromJson(Map<String, dynamic> json) {
    return ProfilePreview(
      audience: ProfilePreviewAudience.fromApi(json['audience'] as String?),
      effectiveVisibility: ProfileVisibility.fromApi(
        json['effectiveVisibility'] as String?,
      ),
      profile: UserFullProfile.fromJson(
        Map<String, dynamic>.from(json['profile'] as Map),
      ),
    );
  }
}
