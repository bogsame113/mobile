import 'user_profile.dart';
import 'user_workplace.dart';
import 'user_education_background.dart';
import 'user_contact_information.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';

class UserFullProfile {
  String? id;
  String? firstName;
  String? lastName;
  String? email;
  String? createdAt;
  String? updatedAt;
  UserProfile? profile;
  List<UserWorkplace> workplaces;
  List<UserEducationBackground> educationalBackgrounds;
  List<UserContactInformation> contactInformations;
  bool isVerified;
  String? emailVerificationStatus;
  String? selfieVerificationStatus;
  bool isBlocked;
  bool isReported;
  bool isPrivateProfile;
  ProfileVisibility effectiveProfileVisibility;

  UserFullProfile({
    this.id,
    this.firstName,
    this.lastName,
    this.email,
    this.createdAt,
    this.updatedAt,
    this.profile,
    required this.workplaces,
    required this.educationalBackgrounds,
    required this.contactInformations,
    this.isVerified = false,
    this.emailVerificationStatus,
    this.selfieVerificationStatus,
    this.isBlocked = false,
    this.isReported = false,
    this.isPrivateProfile = false,
    this.effectiveProfileVisibility = ProfileVisibility.public,
  });

  factory UserFullProfile.fromJson(Map<String, dynamic> json) {
    final profileJson = json['profile'];
    final profile =
        profileJson is Map
            ? UserProfile.fromJson(Map<String, dynamic>.from(profileJson))
            : null;
    final effectiveVisibility =
        json['profileVisibility'] as String? ??
        profile?.profileVisibility?.apiValue;

    return UserFullProfile(
      id: json['id'],
      firstName: json['firstName'],
      lastName: json['lastName'],
      email: json['email'],
      createdAt: json['createdAt'],
      updatedAt: json['updatedAt'],
      profile: profile,
      workplaces:
          (json['workplaces'] as List)
              .map((e) => UserWorkplace.fromJson(e))
              .toList(),
      educationalBackgrounds:
          (json['educationalBackgrounds'] as List)
              .map((e) => UserEducationBackground.fromJson(e))
              .toList(),
      contactInformations:
          (json['contactInformations'] as List)
              .map((e) => UserContactInformation.fromJson(e))
              .toList(),
      isVerified: json['isVerified'] ?? false,
      emailVerificationStatus: json['isEmailVerified']?.toString(),
      selfieVerificationStatus: json['isSelfieVerified']?.toString(),
      isBlocked: json['isBlocked'] ?? false,
      isReported: json['reported'] ?? false,
      isPrivateProfile: json['isPrivateProfile'] ?? false,
      effectiveProfileVisibility: ProfileVisibility.fromApi(
        effectiveVisibility,
      ),
    );
  }

  /// Posting needs a verified email and selfie but not a verified passport,
  /// so Level 2 accounts can post before passport review. Falls back to
  /// [isVerified] when the backend omits the per-check statuses.
  bool get canCreatePostsByVerification {
    final email = emailVerificationStatus;
    final selfie = selfieVerificationStatus;
    if (email == null || selfie == null) return isVerified;
    return _isVerifiedStatus(email) && _isVerifiedStatus(selfie);
  }

  /// Keeps the existing basic-verification name for profile and post gates.
  bool get hasBasicVerification => canCreatePostsByVerification;

  static bool _isVerifiedStatus(String status) =>
      status.trim().toUpperCase() == 'VERIFIED';

  Map<String, dynamic> toJson() => {
    'id': id,
    'firstName': firstName,
    'lastName': lastName,
    'email': email,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'profile': profile?.toJson(),
    'workplaces': workplaces.map((e) => e.toJson()).toList(),
    'educationalBackgrounds':
        educationalBackgrounds.map((e) => e.toJson()).toList(),
    'contactInformations': contactInformations.map((e) => e.toJson()).toList(),
    'isVerified': isVerified,
    'isEmailVerified': emailVerificationStatus,
    'isSelfieVerified': selfieVerificationStatus,
    'isBlocked': isBlocked,
    'reported': isReported,
    'isPrivateProfile': isPrivateProfile,
    'profileVisibility': effectiveProfileVisibility.apiValue,
  };
}
