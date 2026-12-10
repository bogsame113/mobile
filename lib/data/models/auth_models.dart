import 'package:equatable/equatable.dart';

class AuthCapabilities extends Equatable {
  final bool canCreatePosts;
  final bool canCreateGroups;
  final bool canJoinGroup;
  final bool canAccessVmarket;
  final bool canLikeAndShare;
  final bool canAccessAnalytics;
  final bool canBlockAndReport;
  final bool canSendVoiceNotes;
  final bool canViewOwnProfile;
  final bool canCommentAndReact;
  final bool isProfileSearchable;
  final bool canInviteOtherUsers;
  final bool canCreate24HrStories;
  final bool canCreateLiveStreams;
  final bool canUseVchatNicknames;
  final bool canViewOtherProfiles;
  final bool canRateNetworkProfiles;
  final bool canUseQuickMediaEdits;
  final bool canSendVchatAttachments;
  final bool canCreateBusinessAccount;
  final bool canCreateAndSetupAccount;
  final bool canViewNetworksAndGroups;
  final bool canViewPostsVideosPhotos;
  final bool canMakeCallsAndVideoCalls;
  final bool canAddMinor;
  final bool canDeclineInvitedRegistrants;
  final bool hasFullUnlimitedSystemAccess;
  final bool hasMaximumVisibilityAndCredibility;
  final bool hasIncreasedVisibilityAndCredibility;
  final bool canAccessBusinessToolsAndMarketplace;
  final bool canEditPublicProfile;
  final int? maxConnections;

  const AuthCapabilities({
    this.canCreatePosts = false,
    this.canCreateGroups = false,
    this.canJoinGroup = true,
    this.canAccessVmarket = false,
    this.canLikeAndShare = false,
    this.canAccessAnalytics = false,
    this.canBlockAndReport = false,
    this.canSendVoiceNotes = false,
    this.canViewOwnProfile = false,
    this.canCommentAndReact = false,
    this.isProfileSearchable = false,
    this.canInviteOtherUsers = false,
    this.canCreate24HrStories = false,
    this.canCreateLiveStreams = false,
    this.canUseVchatNicknames = false,
    this.canViewOtherProfiles = false,
    this.canRateNetworkProfiles = false,
    this.canUseQuickMediaEdits = false,
    this.canSendVchatAttachments = false,
    this.canCreateBusinessAccount = false,
    this.canCreateAndSetupAccount = false,
    this.canViewNetworksAndGroups = false,
    this.canViewPostsVideosPhotos = false,
    this.canMakeCallsAndVideoCalls = false,
    this.canAddMinor = false,
    this.canDeclineInvitedRegistrants = false,
    this.hasFullUnlimitedSystemAccess = false,
    this.hasMaximumVisibilityAndCredibility = false,
    this.hasIncreasedVisibilityAndCredibility = false,
    this.canAccessBusinessToolsAndMarketplace = false,
    this.canEditPublicProfile = false,
    this.maxConnections,
  });

  static const Set<String> capabilityKeys = {
    'can_create_posts',
    'can_create_groups',
    'can_join_group',
    'can_access_vmarket',
    'can_like_and_share',
    'can_access_analytics',
    'can_block_and_report',
    'can_send_voice_notes',
    'can_view_own_profile',
    'can_comment_and_react',
    'is_profile_searchable',
    'can_invite_other_users',
    'can_create_24hr_stories',
    'can_create_live_streams',
    'can_use_vchat_nicknames',
    'can_view_other_profiles',
    'can_rate_network_profiles',
    'can_use_quick_media_edits',
    'can_send_vchat_attachments',
    'can_create_business_account',
    'can_create_and_setup_account',
    'can_view_networks_and_groups',
    'can_view_posts_videos_photos',
    'can_make_calls_and_video_calls',
    'can_add_minor',
    'can_decline_invited_registrants',
    'has_full_unlimited_system_access',
    'has_maximum_visibility_and_credibility',
    'has_increased_visibility_and_credibility',
    'can_access_business_tools_and_marketplace',
    'can_edit_public_profile',
    'max_connections',
  };

  factory AuthCapabilities.fromJson(Map<String, dynamic> json) {
    bool read(String key) {
      final value = json[key];
      return value is bool ? value : false;
    }

    int? readInt(String key) {
      final value = json[key] ?? json[_camelCase(key)];
      if (value == null) return null;
      return int.tryParse(value.toString());
    }

    return AuthCapabilities(
      canCreatePosts: read('can_create_posts'),
      canCreateGroups: read('can_create_groups'),
      canJoinGroup: read('can_join_group'),
      canAccessVmarket: read('can_access_vmarket'),
      canLikeAndShare: read('can_like_and_share'),
      canAccessAnalytics: read('can_access_analytics'),
      canBlockAndReport: read('can_block_and_report'),
      canSendVoiceNotes: read('can_send_voice_notes'),
      canViewOwnProfile: read('can_view_own_profile'),
      canCommentAndReact: read('can_comment_and_react'),
      isProfileSearchable: read('is_profile_searchable'),
      canInviteOtherUsers: read('can_invite_other_users'),
      canCreate24HrStories: read('can_create_24hr_stories'),
      canCreateLiveStreams: read('can_create_live_streams'),
      canUseVchatNicknames: read('can_use_vchat_nicknames'),
      canViewOtherProfiles: read('can_view_other_profiles'),
      canRateNetworkProfiles: read('can_rate_network_profiles'),
      canUseQuickMediaEdits: read('can_use_quick_media_edits'),
      canSendVchatAttachments: read('can_send_vchat_attachments'),
      canCreateBusinessAccount: read('can_create_business_account'),
      canCreateAndSetupAccount: read('can_create_and_setup_account'),
      canViewNetworksAndGroups: read('can_view_networks_and_groups'),
      canViewPostsVideosPhotos: read('can_view_posts_videos_photos'),
      canMakeCallsAndVideoCalls: read('can_make_calls_and_video_calls'),
      canAddMinor: read('can_add_minor'),
      canDeclineInvitedRegistrants: read('can_decline_invited_registrants'),
      hasFullUnlimitedSystemAccess: read('has_full_unlimited_system_access'),
      hasMaximumVisibilityAndCredibility: read(
        'has_maximum_visibility_and_credibility',
      ),
      hasIncreasedVisibilityAndCredibility: read(
        'has_increased_visibility_and_credibility',
      ),
      canAccessBusinessToolsAndMarketplace: read(
        'can_access_business_tools_and_marketplace',
      ),
      canEditPublicProfile: read('can_edit_public_profile'),
      maxConnections: readInt('max_connections'),
    );
  }

  static String _camelCase(String key) {
    final parts = key.split('_');
    if (parts.isEmpty) return key;
    return parts.first +
        parts.skip(1).map((part) {
          if (part.isEmpty) return part;
          return part[0].toUpperCase() + part.substring(1);
        }).join();
  }

  Map<String, dynamic> toJson() => {
    'can_create_posts': canCreatePosts,
    'can_create_groups': canCreateGroups,
    'can_join_group': canJoinGroup,
    'can_access_vmarket': canAccessVmarket,
    'can_like_and_share': canLikeAndShare,
    'can_access_analytics': canAccessAnalytics,
    'can_block_and_report': canBlockAndReport,
    'can_send_voice_notes': canSendVoiceNotes,
    'can_view_own_profile': canViewOwnProfile,
    'can_comment_and_react': canCommentAndReact,
    'is_profile_searchable': isProfileSearchable,
    'can_invite_other_users': canInviteOtherUsers,
    'can_create_24hr_stories': canCreate24HrStories,
    'can_create_live_streams': canCreateLiveStreams,
    'can_use_vchat_nicknames': canUseVchatNicknames,
    'can_view_other_profiles': canViewOtherProfiles,
    'can_rate_network_profiles': canRateNetworkProfiles,
    'can_use_quick_media_edits': canUseQuickMediaEdits,
    'can_send_vchat_attachments': canSendVchatAttachments,
    'can_create_business_account': canCreateBusinessAccount,
    'can_create_and_setup_account': canCreateAndSetupAccount,
    'can_view_networks_and_groups': canViewNetworksAndGroups,
    'can_view_posts_videos_photos': canViewPostsVideosPhotos,
    'can_make_calls_and_video_calls': canMakeCallsAndVideoCalls,
    'can_add_minor': canAddMinor,
    'can_decline_invited_registrants': canDeclineInvitedRegistrants,
    'has_full_unlimited_system_access': hasFullUnlimitedSystemAccess,
    'has_maximum_visibility_and_credibility':
        hasMaximumVisibilityAndCredibility,
    'has_increased_visibility_and_credibility':
        hasIncreasedVisibilityAndCredibility,
    'can_access_business_tools_and_marketplace':
        canAccessBusinessToolsAndMarketplace,
    'can_edit_public_profile': canEditPublicProfile,
    'max_connections': maxConnections,
  };

  @override
  List<Object?> get props => [
    canCreatePosts,
    canCreateGroups,
    canJoinGroup,
    canAccessVmarket,
    canLikeAndShare,
    canAccessAnalytics,
    canBlockAndReport,
    canSendVoiceNotes,
    canViewOwnProfile,
    canCommentAndReact,
    isProfileSearchable,
    canInviteOtherUsers,
    canCreate24HrStories,
    canCreateLiveStreams,
    canUseVchatNicknames,
    canViewOtherProfiles,
    canRateNetworkProfiles,
    canUseQuickMediaEdits,
    canSendVchatAttachments,
    canCreateBusinessAccount,
    canCreateAndSetupAccount,
    canViewNetworksAndGroups,
    canViewPostsVideosPhotos,
    canMakeCallsAndVideoCalls,
    canAddMinor,
    canDeclineInvitedRegistrants,
    hasFullUnlimitedSystemAccess,
    hasMaximumVisibilityAndCredibility,
    hasIncreasedVisibilityAndCredibility,
    canAccessBusinessToolsAndMarketplace,
    canEditPublicProfile,
    maxConnections,
  ];
}

class LoginRequest extends Equatable {
  final String email;
  final String password;

  const LoginRequest({required this.email, required this.password});

  Map<String, dynamic> toJson() => {'email': email, 'password': password};

  @override
  List<Object?> get props => [email, password];
}

class LoginResponse extends Equatable {
  final String message;

  const LoginResponse({required this.message});

  factory LoginResponse.fromJson(Map<String, dynamic> json) {
    return LoginResponse(message: json['message'] ?? '');
  }

  @override
  List<Object?> get props => [message];
}

Map<String, dynamic> _readCapabilitiesPayload(Map<String, dynamic> json) {
  final dynamic capabilitySource = json['capabilities'];
  if (capabilitySource is Map<String, dynamic>) {
    return capabilitySource;
  }
  if (capabilitySource is Map) {
    try {
      return Map<String, dynamic>.from(capabilitySource);
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  final hasTopLevelCapabilities = AuthCapabilities.capabilityKeys.any(
    json.containsKey,
  );
  if (hasTopLevelCapabilities) {
    return json;
  }

  return const <String, dynamic>{};
}

class TokenValidationResponse extends Equatable {
  final bool isValid;
  final AuthCapabilities capabilities;
  final Map<String, dynamic> rawData;

  const TokenValidationResponse({
    required this.isValid,
    required this.capabilities,
    required this.rawData,
  });

  factory TokenValidationResponse.fromJson(Map<String, dynamic> json) {
    final isValidValue = json['isValid'] ?? json['valid'];
    final rawCapabilities = Map<String, dynamic>.from(
      _readCapabilitiesPayload(json),
    );
    if (!rawCapabilities.containsKey('max_connections') &&
        !rawCapabilities.containsKey('maxConnections')) {
      final maxConnections = _findIntValue(json, const {
        'max_connections',
        'maxConnections',
      });
      if (maxConnections != null) {
        rawCapabilities['max_connections'] = maxConnections;
      }
    }

    final userLevel = _findIntValue(json, const {'user_level', 'userLevel'});
    if (userLevel != null) {
      // The profile-privacy contract is level-driven: levels 2-5 can edit
      // profile visibility, while levels 0-1 cannot. Derive the capability
      // from the authoritative level so stale token payloads do not freeze the
      // selector in the mobile UI.
      rawCapabilities['can_edit_public_profile'] = userLevel >= 2;
    }

    return TokenValidationResponse(
      isValid:
          isValidValue is bool
              ? isValidValue
              : _hasValidatedSessionClaims(json),
      capabilities: AuthCapabilities.fromJson(rawCapabilities),
      rawData: json,
    );
  }

  @override
  List<Object?> get props => [isValid, capabilities, rawData];
}

/// The auth-service `GET /auth/validate-token` endpoint returns raw JWT claims
/// (`sub`, `user_id`, `exp`, ...) with no `isValid`/`valid` field — a 200 that
/// carries those claims means the token is valid. When no explicit boolean flag
/// is present, infer validity from the presence of those session claims so a
/// valid session is not misread as logged-out on cold start.
bool _hasValidatedSessionClaims(Map<String, dynamic> json) {
  final sub = json['sub'];
  final userId = json['user_id'] ?? json['userId'];
  final exp = json['exp'];
  return sub is String &&
      sub.trim().isNotEmpty &&
      userId != null &&
      exp != null;
}

int? _findIntValue(dynamic value, Set<String> keys) {
  if (value is Map) {
    for (final entry in value.entries) {
      if (keys.contains(entry.key.toString())) {
        return int.tryParse(entry.value.toString());
      }
    }
    for (final nested in value.values) {
      final result = _findIntValue(nested, keys);
      if (result != null) return result;
    }
  }

  if (value is List) {
    for (final nested in value) {
      final result = _findIntValue(nested, keys);
      if (result != null) return result;
    }
  }

  return null;
}
