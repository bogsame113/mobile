import 'package:dio/dio.dart';

/// Lifecycle status of an invite link, as reported by the preview endpoint.
///
/// The backend sends a snake_case `status` string (e.g. `not_found`); use
/// [fromApi] to map it defensively — an unrecognized or missing value maps to
/// [unknown] rather than throwing.
enum InviteLinkStatus {
  usable,
  expired,
  revoked,
  exhausted,
  notFound,
  unknown;

  static InviteLinkStatus fromApi(String? value) {
    switch (value) {
      case 'valid':
      case 'usable':
        return InviteLinkStatus.usable;
      case 'expired':
        return InviteLinkStatus.expired;
      case 'revoked':
        return InviteLinkStatus.revoked;
      case 'exhausted':
        return InviteLinkStatus.exhausted;
      case 'not_found':
        return InviteLinkStatus.notFound;
      default:
        return InviteLinkStatus.unknown;
    }
  }
}

/// Response body of `GET /connection/invite-links/{token}`.
///
/// "Organization" here is the backend's term for what the client calls a
/// "Community" — these are org-scoped invite links.
class InviteLinkPreview {
  final String organizationId;
  final String organizationName;
  final String? description;
  final String? coverPhotoUrl;
  final String accessType;
  final String? invitedByName;
  final String? invitedByProfilePic;
  final InviteLinkStatus status;
  final DateTime? expiresAt;
  final int? maxUses;
  final int useCount;
  final DateTime? revokedAt;

  InviteLinkPreview({
    required this.organizationId,
    required this.organizationName,
    this.description,
    this.coverPhotoUrl,
    required this.accessType,
    this.invitedByName,
    this.invitedByProfilePic,
    required this.status,
    this.expiresAt,
    this.maxUses,
    required this.useCount,
    this.revokedAt,
  });

  factory InviteLinkPreview.fromJson(Map<String, dynamic> json) {
    return InviteLinkPreview(
      organizationId: json['organizationId']?.toString() ?? '',
      organizationName: json['organizationName']?.toString() ?? '',
      description: _asString(json['description']),
      coverPhotoUrl: _asString(json['coverPhotoUrl']),
      accessType: json['accessType']?.toString() ?? '',
      invitedByName: _asString(json['invitedByName']),
      invitedByProfilePic: _asString(json['invitedByProfilePic']),
      status: InviteLinkStatus.fromApi(_asString(json['status'])),
      expiresAt: _tryParseDate(json['expiresAt']),
      maxUses:
          json['maxUses'] == null
              ? null
              : int.tryParse(json['maxUses'].toString()),
      useCount:
          json['useCount'] == null
              ? 0
              : (int.tryParse(json['useCount'].toString()) ?? 0),
      revokedAt: _tryParseDate(json['revokedAt']),
    );
  }
}

/// Response body of `POST /connection/invite-links/{token}/redeem`.
class RedeemResult {
  final String outcome;
  final String organizationId;
  final String? memberId;
  final bool isJoined;

  RedeemResult({
    required this.outcome,
    required this.organizationId,
    this.memberId,
    required this.isJoined,
  });

  factory RedeemResult.fromJson(Map<String, dynamic> json) {
    return RedeemResult(
      outcome: json['outcome']?.toString() ?? '',
      organizationId: json['organizationId']?.toString() ?? '',
      memberId: _asString(json['memberId']),
      isJoined: json['isJoined'] == true,
    );
  }
}

/// Response body of `POST /connection/organizations/{orgId}/invite-links`
/// (`InviteLinkResponseDto`) — the freshly minted link.
///
/// The client needs [token] to build the shareable URL. Some service versions
/// also return it from the manage-list endpoint so an active link can be
/// shared again later.
class InviteLinkMinted {
  final String id;
  final String token;
  final DateTime? expiresAt;
  final int? maxUses;
  final int useCount;
  final DateTime createdAt;

  InviteLinkMinted({
    required this.id,
    required this.token,
    this.expiresAt,
    this.maxUses,
    required this.useCount,
    required this.createdAt,
  });

  factory InviteLinkMinted.fromJson(Map<String, dynamic> json) {
    return InviteLinkMinted(
      id: json['id']?.toString() ?? '',
      token: json['token']?.toString() ?? '',
      expiresAt: _tryParseDate(json['expiresAt']),
      maxUses:
          json['maxUses'] == null
              ? null
              : int.tryParse(json['maxUses'].toString()),
      useCount:
          json['useCount'] == null
              ? 0
              : (int.tryParse(json['useCount'].toString()) ?? 0),
      createdAt:
          _tryParseDate(json['createdAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// Client-derived lifecycle status of a link in the manage list.
///
/// The list DTO carries no `status` field, so the client derives it from the
/// timestamps/counters with a fixed precedence:
/// **revoked > expired > exhausted > active** (see [InviteLinkListItem.status]).
enum InviteLinkListStatus { active, expired, exhausted, revoked }

/// One item of `GET /connection/organizations/{orgId}/invite-links`
/// (`InviteLinkListItemDto`).
///
/// [token] is optional because older connection-service deployments withhold
/// it. When present, the manage screen can reopen the link's sharing actions.
class InviteLinkListItem {
  final String id;
  final String? token;
  final int useCount;
  final int? maxUses;
  final DateTime? expiresAt;
  final DateTime? revokedAt;
  final String createdByUserId;
  final DateTime? createdAt;

  InviteLinkListItem({
    required this.id,
    this.token,
    required this.useCount,
    this.maxUses,
    this.expiresAt,
    this.revokedAt,
    required this.createdByUserId,
    this.createdAt,
  });

  factory InviteLinkListItem.fromJson(Map<String, dynamic> json) {
    return InviteLinkListItem(
      id: json['id']?.toString() ?? '',
      token: _asString(json['token']),
      useCount:
          json['useCount'] == null
              ? 0
              : (int.tryParse(json['useCount'].toString()) ?? 0),
      maxUses:
          json['maxUses'] == null
              ? null
              : int.tryParse(json['maxUses'].toString()),
      expiresAt: _tryParseDate(json['expiresAt']),
      revokedAt: _tryParseDate(json['revokedAt']),
      createdByUserId: json['createdByUserId']?.toString() ?? '',
      createdAt: _tryParseDate(json['createdAt']),
    );
  }

  /// Derives the display status from the raw fields. Precedence is
  /// **revoked > expired > exhausted > active**: a revoked link reads as
  /// revoked even if it also happens to be expired or exhausted.
  ///
  /// [now] defaults to the current UTC time; it is injectable for tests.
  InviteLinkListStatus statusAt(DateTime now) {
    if (revokedAt != null) return InviteLinkListStatus.revoked;
    if (expiresAt != null && !expiresAt!.isAfter(now)) {
      return InviteLinkListStatus.expired;
    }
    if (maxUses != null && useCount >= maxUses!) {
      return InviteLinkListStatus.exhausted;
    }
    return InviteLinkListStatus.active;
  }

  /// Convenience accessor using the current UTC time. See [statusAt].
  InviteLinkListStatus get status => statusAt(DateTime.now().toUtc());
}

/// Thrown by [InviteLinkRepository] on request failure. [code] is
/// machine-readable (e.g. `link_not_found`, `link_revoked`, `link_expired`,
/// `link_exhausted`, `network`, `unknown`) — callers must branch on it, never
/// on [message], mirroring `AuthRepository`'s error handling.
class InviteLinkException implements Exception {
  final String code;
  final int? statusCode;
  final String message;

  InviteLinkException(this.code, this.message, {this.statusCode});

  /// Derives the machine-readable error [code] from a failed request,
  /// preferring the backend's own `code`/`detail` body field and falling back
  /// to a status-code-based guess when the body doesn't carry one.
  static InviteLinkException fromDioException(DioException e) {
    final statusCode = e.response?.statusCode;

    if (statusCode == null) {
      return InviteLinkException(
        'network',
        e.message ??
            'Unable to reach the server. Check your connection and try again.',
      );
    }

    final bodyCode = _extractCode(e.response?.data);
    if (bodyCode != null) {
      return InviteLinkException(
        bodyCode,
        _extractMessage(e.response?.data) ?? bodyCode,
        statusCode: statusCode,
      );
    }

    if (statusCode == 404) {
      return InviteLinkException(
        'link_not_found',
        _extractMessage(e.response?.data) ?? 'This invite link was not found.',
        statusCode: statusCode,
      );
    }

    return InviteLinkException(
      'unknown',
      _extractMessage(e.response?.data) ?? e.message ?? 'Something went wrong.',
      statusCode: statusCode,
    );
  }

  static String? _extractCode(dynamic data) {
    if (data is Map) {
      final code = data['code'];
      if (code is String && code.trim().isNotEmpty) {
        return code.trim();
      }
    }
    return null;
  }

  static String? _extractMessage(dynamic data) {
    if (data is Map) {
      for (final key in const ['detail', 'message', 'error']) {
        final value = data[key];
        if (value is String && value.trim().isNotEmpty) {
          return value.trim();
        }
      }
    }
    return null;
  }

  @override
  String toString() => message;
}

DateTime? _tryParseDate(dynamic value) {
  if (value is String) {
    return DateTime.tryParse(value);
  }
  return null;
}

String? _asString(dynamic value) => value is String ? value : null;
