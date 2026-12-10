import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';
import '../../../core/api/api_client.dart';
import '../../group/repositories/group_repository.dart' show CommunityListCache;
import '../models/invite_link_models.dart';

/// Data access for the connection-service invite-link token endpoints.
///
/// "Organization" is the backend's term for what the client calls a
/// "Community" — these endpoints are org-scoped invite links.
class InviteLinkRepository {
  final ApiClient _apiClient;

  InviteLinkRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  /// `GET /connection/invite-links/{token}` — fetches the preview shown before
  /// a user decides whether to redeem the link.
  Future<InviteLinkPreview> getPreview(String token) async {
    try {
      final response = await _apiClient.get(
        '/connection/invite-links/${Uri.encodeComponent(token)}',
      );
      return InviteLinkPreview.fromJson(_normalizeResponseData(response));
    } on DioException catch (e) {
      throw InviteLinkException.fromDioException(e);
    }
  }

  /// `POST /connection/invite-links/{token}/redeem` — redeems the link.
  ///
  /// Redeeming a link the caller already used is idempotent: the backend
  /// answers with an ordinary 2xx `RedeemResult`, not an error, so no special
  /// handling is needed here beyond the normal success path.
  Future<RedeemResult> redeem(String token) async {
    try {
      final response = await _apiClient.post(
        '/connection/invite-links/${Uri.encodeComponent(token)}/redeem',
      );
      final result = RedeemResult.fromJson(_normalizeResponseData(response));
      // Joining a community changes the list the Recent feed reads.
      CommunityListCache.instance.invalidate();
      return result;
    } on DioException catch (e) {
      throw InviteLinkException.fromDioException(e);
    }
  }

  /// `POST /connection/organizations/{orgId}/invite-links` — mints a new
  /// invite link for the organization (community).
  ///
  /// [expiresAt] `null` means "never expires"; [maxUses] `null` means
  /// "unlimited" — both are sent as JSON `null` per the backend contract.
  Future<InviteLinkMinted> mintInviteLink(
    String orgId, {
    DateTime? expiresAt,
    int? maxUses,
  }) async {
    try {
      final response = await _apiClient.post(
        '/connection/organizations/${Uri.encodeComponent(orgId)}/invite-links',
        data: {
          'expiresAt': expiresAt?.toUtc().toIso8601String(),
          'maxUses': maxUses,
        },
      );
      return InviteLinkMinted.fromJson(_normalizeResponseData(response));
    } on DioException catch (e) {
      throw InviteLinkException.fromDioException(e);
    }
  }

  /// `GET /connection/organizations/{orgId}/invite-links` — lists the
  /// organization's invite links for the manage screen. A list item may carry
  /// a token when supported by the connection-service response contract.
  Future<List<InviteLinkListItem>> listInviteLinks(String orgId) async {
    try {
      final response = await _apiClient.get(
        '/connection/organizations/${Uri.encodeComponent(orgId)}/invite-links',
      );
      return _normalizeResponseList(
        response,
      ).map((item) => InviteLinkListItem.fromJson(item)).toList();
    } on DioException catch (e) {
      throw InviteLinkException.fromDioException(e);
    }
  }

  /// `DELETE /connection/organizations/{orgId}/invite-links/{linkId}` —
  /// revokes (turns off) an invite link.
  ///
  /// The backend revoke is idempotent, so a 404 (link already gone) is treated
  /// as success rather than surfaced as an error.
  Future<void> revokeInviteLink(String orgId, String linkId) async {
    try {
      await _apiClient.delete(
        '/connection/organizations/${Uri.encodeComponent(orgId)}/invite-links/${Uri.encodeComponent(linkId)}',
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return; // Already revoked/absent — idempotent success.
      }
      throw InviteLinkException.fromDioException(e);
    }
  }

  /// Normalizes a success response's body into a `List<Map<String, dynamic>>`,
  /// mirroring [_normalizeResponseData]. `.data` can be a `List`, a `String`
  /// (unparsed JSON body), or `null` (empty 2xx body); anything that isn't a
  /// JSON array surfaces as a typed [InviteLinkException] instead of a raw
  /// `TypeError` on the success path.
  List<Map<String, dynamic>> _normalizeResponseList(Response response) {
    var data = response.data;

    if (data is String && data.trim().isNotEmpty) {
      try {
        data = jsonDecode(data);
      } catch (_) {
        // Not valid JSON — fall through to the exception below.
      }
    }

    if (data is List) {
      return data
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    throw InviteLinkException(
      'unknown',
      'Received an unexpected response from the server.',
      statusCode: response.statusCode,
    );
  }

  /// Normalizes a success response's body into a `Map<String, dynamic>`,
  /// mirroring `AuthRepository._normalizeResponseData`. `.data` can be a
  /// `String` (unparsed JSON body), a `List`, or `null` (empty 2xx body) — any
  /// of those would otherwise throw a raw `TypeError` on the success path,
  /// bypassing [InviteLinkException]. A `String` body is JSON-decoded; any
  /// other non-`Map` shape (including a `String` that isn't valid JSON)
  /// surfaces as a typed [InviteLinkException] instead.
  Map<String, dynamic> _normalizeResponseData(Response response) {
    final data = response.data;

    if (data is Map<String, dynamic>) {
      return data;
    }
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }

    if (data is String && data.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        // Not valid JSON — fall through to the exception below.
      }
    }

    throw InviteLinkException(
      'unknown',
      'Received an unexpected response from the server.',
      statusCode: response.statusCode,
    );
  }
}
