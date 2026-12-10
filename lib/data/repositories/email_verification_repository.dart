import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';

import '../../core/api/api_client.dart';
import '../models/email_verification_models.dart';

class EmailVerificationRepositoryException implements Exception {
  final String message;
  final int? statusCode;

  const EmailVerificationRepositoryException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class EmailVerificationRepository {
  final ApiClient _apiClient;

  EmailVerificationRepository({ApiClient? apiClient})
      : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  String? _extractResponseMessage(dynamic data) {
    if (data is Map<String, dynamic>) {
      for (final key in const ['message', 'detail', 'error', 'title']) {
        final value = data[key];
        if (value is String && value.trim().isNotEmpty) {
          return value.trim();
        }
      }
    }

    if (data is String && data.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map<String, dynamic>) {
          return _extractResponseMessage(decoded);
        }
      } catch (_) {
        return data.trim();
      }
    }

    return null;
  }

  Map<String, dynamic> _normalizeResponseData(dynamic data) {
    if (data is Map<String, dynamic>) {
      return data;
    }

    if (data is String && data.trim().isNotEmpty) {
      final decoded = jsonDecode(data);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    }

    return <String, dynamic>{};
  }

  Future<EmailOtpRequestResponse> requestRegistrationOtp(String emailAddress) async {
    try {
      final request = EmailOtpRequest(emailAddress: emailAddress.trim());
      final response = await _apiClient.post('/auth/email-otp/request', data: request.toJson());
      return EmailOtpRequestResponse.fromJson(_normalizeResponseData(response.data));
    } on DioException catch (e) {
      throw EmailVerificationRepositoryException(
        _extractResponseMessage(e.response?.data) ?? e.message ?? 'Failed to request email OTP',
        statusCode: e.response?.statusCode,
      );
    }
  }

  Future<EmailOtpClaimResponse> claimRegistrationOtp({
    required String emailAddress,
    required String otp,
  }) async {
    try {
      final request = EmailOtpClaimRequest(emailAddress: emailAddress.trim(), otp: otp.trim());
      final response = await _apiClient.post('/auth/email-otp/claim', data: request.toJson());
      return EmailOtpClaimResponse.fromJson(_normalizeResponseData(response.data));
    } on DioException catch (e) {
      throw EmailVerificationRepositoryException(
        _extractResponseMessage(e.response?.data) ?? e.message ?? 'Failed to claim email OTP',
        statusCode: e.response?.statusCode,
      );
    }
  }

  Future<EmailOtpRequestResponse> resendRegistrationOtp(String emailAddress) async {
    try {
      final request = EmailOtpRequest(emailAddress: emailAddress.trim());
      final response = await _apiClient.post('/auth/email-otp/resend', data: request.toJson());
      return EmailOtpRequestResponse.fromJson(_normalizeResponseData(response.data));
    } on DioException catch (e) {
      throw EmailVerificationRepositoryException(
        _extractResponseMessage(e.response?.data) ?? e.message ?? 'Failed to resend email OTP',
        statusCode: e.response?.statusCode,
      );
    }
  }
}
