import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';
import '../../core/api/api_client.dart';
import '../models/invitation_models.dart';

class InvitationRepository {
  final ApiClient _apiClient;

  InvitationRepository({ApiClient? apiClient})
      : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  Future<InviteValidation> validateInviteCode(String token) async {
    final response =
        await _apiClient.post('/auth/invitation/validate', data: {'token': token});
    return InviteValidation.fromJson(Map<String, dynamic>.from(response.data as Map));
  }

  Future<MyInvitation> getMyInvitation() async {
    final response = await _apiClient.get('/auth/me/invitation');
    return MyInvitation.fromJson(Map<String, dynamic>.from(response.data as Map));
  }

  /// Replaces the current user's code; the old one stops working at once. The
  /// counters and the invited users are unchanged.
  Future<MyInvitation> regenerateInvitation() async {
    final response = await _apiClient.post('/auth/me/invitation/regenerate');
    return MyInvitation.fromJson(Map<String, dynamic>.from(response.data as Map));
  }

  /// Everyone who signed up with the current user's code, newest first. One
  /// request: the invite limit is far below the server's page-size cap.
  Future<List<InvitedUser>> getInvitedUsers() async {
    final response = await _apiClient.get(
      '/auth/me/invitation/uses',
      queryParameters: {'page_size': 100},
    );
    final uses = Map<String, dynamic>.from(response.data as Map)['uses'] as List? ?? const [];
    return [
      for (final use in uses) InvitedUser.fromJson(Map<String, dynamic>.from(use as Map)),
    ];
  }

  /// Throws [InviteNotRevocableException] when the server answers 409.
  Future<InvitedUser> revokeInvite(String useId) async {
    try {
      final response = await _apiClient.post('/auth/me/invitation/uses/$useId/revoke');
      return InvitedUser.fromJson(Map<String, dynamic>.from(response.data as Map));
    } on DioException catch (e) {
      if (e.response?.statusCode == 409) throw const InviteNotRevocableException();
      rethrow;
    }
  }
}
