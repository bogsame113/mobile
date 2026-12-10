import 'package:veryfyd/features/profile/models/profile_visibility.dart';

class UserProfile {
  String? id;
  String? userName;
  bool useNickname;
  String? profilePic;
  String? aboutMe;
  int? gender;
  String? birthdate;
  String? updatedAt;
  ProfileVisibility? profileVisibility;

  /// Granted by an admin; the profile shows the badge when true. Read-only on
  /// the client, so it is never sent back in [toJson].
  bool hasBadge;

  UserProfile({
    this.id,
    this.userName,
    this.useNickname = false,
    this.profilePic,
    this.aboutMe,
    this.gender,
    this.birthdate,
    this.updatedAt,
    this.profileVisibility,
    this.hasBadge = false,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    int genderValue = 0;
    final genderField = json['gender'];

    if (genderField is String) {
      switch (genderField) {
        case 'Male':
          genderValue = 1;
          break;
        case 'Female':
          genderValue = 2;
          break;
        case 'PreferNotToSay':
          genderValue = 3;
          break;
        default:
          genderValue = 0;
      }
    } else if (genderField is int) {
      genderValue = genderField;
    }

    return UserProfile(
      id: json['id'],
      userName: json['userName'],
      useNickname: json['useNickname'] == true,
      profilePic: json['profilePic'],
      aboutMe: json['aboutMe'],
      gender: genderValue,
      birthdate: json['birthdate'],
      updatedAt: json['updatedAt'],
      profileVisibility:
          json['profileVisibility'] == null
              ? null
              : ProfileVisibility.fromApi(json['profileVisibility'] as String?),
      hasBadge: json['hasBadge'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'userName': userName,
    'useNickname': useNickname,
    'profilePic': profilePic,
    'aboutMe': aboutMe,
    'gender': gender,
    'birthdate': birthdate,
    'updatedAt': updatedAt,
    if (profileVisibility != null)
      'profileVisibility': profileVisibility!.apiValue,
  };

  UserProfile copyWith({
    String? id,
    String? userName,
    bool? useNickname,
    String? profilePic,
    String? aboutMe,
    int? gender,
    String? birthdate,
    String? updatedAt,
    ProfileVisibility? profileVisibility,
    bool? hasBadge,
  }) {
    return UserProfile(
      id: id ?? this.id,
      userName: userName ?? this.userName,
      useNickname: useNickname ?? this.useNickname,
      profilePic: profilePic ?? this.profilePic,
      aboutMe: aboutMe ?? this.aboutMe,
      gender: gender ?? this.gender,
      birthdate: birthdate ?? this.birthdate,
      updatedAt: updatedAt ?? this.updatedAt,
      profileVisibility: profileVisibility ?? this.profileVisibility,
      hasBadge: hasBadge ?? this.hasBadge,
    );
  }
}
