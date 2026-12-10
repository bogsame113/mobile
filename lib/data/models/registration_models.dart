import 'package:equatable/equatable.dart';

class RegistrationRequest extends Equatable {
  final String firstName;
  final String lastName;
  final String birthdate;
  final String gender;
  final String email;
  final String password;
  final bool termsAccepted;
  final String termsVersion;
  final String privacyVersion;
  final String inviteToken;
  final String? claimToken;

  const RegistrationRequest({
    required this.firstName,
    required this.lastName,
    required this.birthdate,
    required this.gender,
    required this.email,
    required this.password,
    required this.termsAccepted,
    required this.termsVersion,
    required this.privacyVersion,
    required this.inviteToken,
    this.claimToken,
  });

  Map<String, dynamic> toJson() => {
    'first_name': firstName,
    'last_name': lastName,
    'birthdate': birthdate,
    'gender': gender,
    'email': email,
    'password': password,
    'terms_accepted': termsAccepted,
    'terms_version': termsVersion,
    'privacy_version': privacyVersion,
    'invite_token': inviteToken,
    if (claimToken?.trim() case final token? when token.isNotEmpty) 'claim_token': token,
  };

  @override
  List<Object?> get props => [
    firstName,
    lastName,
    birthdate,
    gender,
    email,
    password,
    termsAccepted,
    termsVersion,
    privacyVersion,
    inviteToken,
    claimToken,
  ];
}

class RegistrationResponse extends Equatable {
  final String accessToken;
  final String refreshToken;
  final String tokenType;

  const RegistrationResponse({
    required this.accessToken,
    required this.refreshToken,
    required this.tokenType,
  });

  factory RegistrationResponse.fromJson(Map<String, dynamic> json) {
    return RegistrationResponse(
      accessToken: json['access_token'] ?? '',
      refreshToken: json['refresh_token'] ?? '',
      tokenType: json['token_type'] ?? 'bearer',
    );
  }

  @override
  List<Object?> get props => [accessToken, refreshToken, tokenType];
}
