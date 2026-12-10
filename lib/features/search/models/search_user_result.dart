import 'package:equatable/equatable.dart';

class SearchUserResult extends Equatable {
  final String id;
  final String firstName;
  final String lastName;
  final String? email;
  final String? profilePic;
  final String? userName;
  final bool isVerified;
  final bool isPrivateProfile;
  final String? headline;
  final bool isMinor;

  const SearchUserResult({
    required this.id,
    required this.firstName,
    required this.lastName,
    this.email,
    this.profilePic,
    this.userName,
    this.isVerified = false,
    this.isPrivateProfile = false,
    this.headline,
    this.isMinor = false,
  });

  String get fullName => '$firstName $lastName'.trim();

  factory SearchUserResult.fromJson(Map<String, dynamic> json) {
    final profile = json['profile'] as Map<String, dynamic>?;
    final workplaces = json['workplaces'] as List? ?? [];
    final educations = json['educationalBackgrounds'] as List? ?? [];

    // Support both unified search format (profileImageUrl at top level)
    // and user-profile-service format (profile.profilePic nested)
    final profilePic = json['profileImageUrl']?.toString() ?? profile?['profilePic']?.toString();
    final isPrivateProfile =
        json['isPrivateProfile'] as bool? ??
        profile?['isPrivateProfile'] as bool? ??
        false;

    final result = SearchUserResult(
      id: json['id']?.toString() ?? '',
      firstName: json['firstName']?.toString() ?? '',
      lastName: json['lastName']?.toString() ?? '',
      email: json['email']?.toString(),
      profilePic: profilePic,
      userName: profile?['userName']?.toString(),
      isVerified: json['isVerified'] as bool? ?? false,
      isPrivateProfile: isPrivateProfile,
      headline: _deriveHeadline(workplaces, educations),
      isMinor: json['isMinor'] as bool? ?? false,
    );

    return result;
  }

  static String? _deriveHeadline(List<dynamic> workplaces, List<dynamic> educations) {
    if (workplaces.isNotEmpty) {
      final wp = workplaces.first as Map<String, dynamic>?;
      if (wp != null) {
        final position = wp['position']?.toString();
        final company = wp['companyName']?.toString();
        if (position != null && company != null) {
          return '$position at $company';
        }
        return position ?? company;
      }
    }
    if (educations.isNotEmpty) {
      final ed = educations.first as Map<String, dynamic>?;
      if (ed != null) {
        final school = ed['schoolName']?.toString();
        final degree = ed['degree']?.toString();
        if (degree != null && school != null) {
          return '$degree at $school';
        }
        return school ?? degree;
      }
    }
    return null;
  }

  @override
  List<Object?> get props => [
    id,
    firstName,
    lastName,
    email,
    profilePic,
    userName,
    isVerified,
    isPrivateProfile,
    headline,
    isMinor,
  ];
}
