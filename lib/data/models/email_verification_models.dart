class EmailOtpPurpose {
  static const String registration = 'registration';
  static const String changeEmail = 'change_email';
}

class EmailOtpRequest {
  final String emailAddress;
  final String purpose;

  const EmailOtpRequest({
    required this.emailAddress,
    this.purpose = EmailOtpPurpose.registration,
  });

  Map<String, dynamic> toJson() => {
        'email_address': emailAddress,
        'purpose': purpose,
      };
}

class EmailOtpRequestResponse {
  final String emailAddress;
  final String purpose;
  final String claimStatus;
  final DateTime expiresAt;
  final int attemptCount;
  final int resendCount;
  final String message;

  const EmailOtpRequestResponse({
    required this.emailAddress,
    required this.purpose,
    required this.claimStatus,
    required this.expiresAt,
    required this.attemptCount,
    required this.resendCount,
    required this.message,
  });

  factory EmailOtpRequestResponse.fromJson(Map<String, dynamic> json) {
    return EmailOtpRequestResponse(
      emailAddress: (json['email_address'] ?? '').toString(),
      purpose: (json['purpose'] ?? EmailOtpPurpose.registration).toString(),
      claimStatus: (json['claim_status'] ?? '').toString(),
      expiresAt: DateTime.parse((json['expires_at'] ?? DateTime.now().toIso8601String()).toString()),
      attemptCount: (json['attempt_count'] as num?)?.toInt() ?? 0,
      resendCount: (json['resend_count'] as num?)?.toInt() ?? 0,
      message: (json['message'] ?? '').toString(),
    );
  }
}

class EmailOtpClaimRequest {
  final String emailAddress;
  final String otp;
  final String purpose;

  const EmailOtpClaimRequest({
    required this.emailAddress,
    required this.otp,
    this.purpose = EmailOtpPurpose.registration,
  });

  Map<String, dynamic> toJson() => {
        'email_address': emailAddress,
        'otp': otp,
        'purpose': purpose,
      };
}

class EmailOtpClaimResponse {
  final String emailAddress;
  final String purpose;
  final String claimStatus;
  final String claimToken;
  final DateTime expiresAt;
  final String message;

  const EmailOtpClaimResponse({
    required this.emailAddress,
    required this.purpose,
    required this.claimStatus,
    required this.claimToken,
    required this.expiresAt,
    required this.message,
  });

  factory EmailOtpClaimResponse.fromJson(Map<String, dynamic> json) {
    return EmailOtpClaimResponse(
      emailAddress: (json['email_address'] ?? '').toString(),
      purpose: (json['purpose'] ?? EmailOtpPurpose.registration).toString(),
      claimStatus: (json['claim_status'] ?? '').toString(),
      claimToken: (json['claim_token'] ?? '').toString(),
      expiresAt: DateTime.parse((json['expires_at'] ?? DateTime.now().toIso8601String()).toString()),
      message: (json['message'] ?? '').toString(),
    );
  }
}
