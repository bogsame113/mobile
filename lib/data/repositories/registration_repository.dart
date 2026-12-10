import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';
import '../../core/api/api_client.dart';
import '../models/registration_models.dart';

/// The server refused the email claim token sent with the registration.
class RegistrationClaimRejectedException implements Exception {
  const RegistrationClaimRejectedException();

  @override
  String toString() => 'RegistrationClaimRejectedException';
}

class RegistrationRepository {
  final ApiClient _apiClient;

  RegistrationRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  Future<bool> register({
    required String firstName,
    required String lastName,
    required String birthdate,
    required String gender,
    required String email,
    required String password,
    required bool termsAccepted,
    required String termsVersion,
    required String privacyVersion,
    required String inviteToken,
    required String? claimToken,
  }) async {
    try {
      final request = RegistrationRequest(
        firstName: firstName,
        lastName: lastName,
        birthdate: birthdate,
        gender: gender,
        email: email,
        password: password,
        termsAccepted: termsAccepted,
        termsVersion: termsVersion,
        privacyVersion: privacyVersion,
        inviteToken: inviteToken,
        claimToken: claimToken,
      );

      await _apiClient.post('/auth/register', data: request.toJson());
      return true;
    } on DioException catch (e) {
      final dynamic responseData = e.response?.data;
      String errorMessage = '';

      if (responseData != null) {
        // Try to extract error message
        if (responseData is Map<String, dynamic>) {
          // Case 1: Simple detail string
          if (responseData['detail'] is String) {
            errorMessage = responseData['detail'];
          }
          // Case 2: Detail is a list
          else if (responseData['detail'] is List && (responseData['detail'] as List).isNotEmpty) {
            final firstError = responseData['detail'][0];

            if (firstError is Map && firstError.containsKey('msg')) {
              errorMessage = firstError['msg'];
            }
          }
        }
        // Handle case where detail might be a string already
        else if (responseData is String) {
          try {
            // Try parsing as JSON
            Map<String, dynamic> parsed = jsonDecode(responseData);
            if (parsed.containsKey('detail')) {
              if (parsed['detail'] is String) {
                errorMessage = parsed['detail'];
              }
              // Handle nested details if needed
            }
          } catch (e) {
            // If not JSON, use as is
            errorMessage = responseData;
          }
        }
      }

      if (errorMessage.trim().toLowerCase() == 'invalid email claim token') {
        throw const RegistrationClaimRejectedException();
      }

      if (errorMessage == 'Email already registered') {
        errorMessage =
            'This email is already registered. Please sign in or use another email address.';
      }

      // If we couldn't extract a specific message, use a default
      if (errorMessage.isEmpty) {
        errorMessage = 'No Internet Connection. Please check your connection and try again.';
      }

      // Throw just the string message
      throw errorMessage;
    } catch (e) {
      // For any other errors
      throw 'An unexpected error occurred';
    }
  }
}
