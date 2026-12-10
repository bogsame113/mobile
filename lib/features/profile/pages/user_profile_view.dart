import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:intl/intl.dart' as intl;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/models/user_education_background.dart';
import 'package:veryfyd/data/models/user_workplace.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';

import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/profile_depth_model.dart';
import 'package:veryfyd/features/post/pages/post_detail.dart';
import 'package:veryfyd/features/post/pages/user_post_page.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart' as post_events;
import 'package:veryfyd/features/auth/utils/auth_capability_helper.dart';
import 'package:veryfyd/features/profile/pages/update_contact_info.dart';
import 'package:veryfyd/features/profile/pages/update_education.dart';
import 'package:veryfyd/features/profile/pages/update_profile.dart';
import 'package:veryfyd/features/profile/models/founding_member_badge.dart';
import 'package:veryfyd/features/profile/widgets/face_aware_profile_photo.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';
import 'package:veryfyd/features/profile/widgets/locked_profile_view.dart';
import 'package:veryfyd/features/profile/widgets/gallery_view.dart';
import 'package:veryfyd/features/profile/widgets/profile_preview_banner.dart';
import 'package:veryfyd/features/profile/widgets/profile_post_collection_view.dart';
import 'package:veryfyd/features/profile/pages/update_workplace.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:get_it/get_it.dart';
import 'package:veryfyd/shared/widgets/top_bar.dart';
import 'package:veryfyd/shared/widgets/user_level_stars.dart';
import 'package:veryfyd/shared/widgets/report_bottom_sheet.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/features/connection/widgets/block_user_flow.dart';
import 'package:veryfyd/features/connection/blocs/connections_bloc.dart';
import 'package:veryfyd/features/connection/blocs/connections_event.dart';
import 'package:veryfyd/features/connection/blocs/connections_state.dart';
import 'package:veryfyd/features/connection/models/connection_list_model.dart';
import 'package:veryfyd/features/connection/models/connection_stats_model.dart';
import 'package:veryfyd/features/home/pages/home_page.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/connection/services/connections_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:dio/dio.dart';
import 'dart:async';
import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:veryfyd/shared/image-picker/services/custom_media_picker_service.dart';

import '../../../data/provider/user_provider.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';

class UserProfileViewPage extends StatefulWidget {
  final String userId;
  final ProfilePreviewAudience? previewAudience;
  final ProfileRepository? profileRepository;

  /// Level of the user being viewed, when the caller knows it (the profile
  /// response does not carry it). The signed-in user's own level is read from
  /// the session. Without a level no stars are shown.
  final int? userLevel;

  const UserProfileViewPage({
    super.key,
    this.userId = '',
    this.previewAudience,
    this.profileRepository,
    this.userLevel,
  });

  @override
  State<UserProfileViewPage> createState() => _UserProfileViewPageState();
}

class _UserProfileViewPageState extends State<UserProfileViewPage> {
  static const int _maxShowcaseBioLines = 2;
  static const TextStyle _showcaseBioTextStyle = TextStyle(
    color: Colors.white,
    fontSize: 16,
    fontWeight: FontWeight.w500,
    height: 1.3,
  );
  static const Color _showcaseBackground = Color(0xFF121212);
  static const Color _showcaseCardColor = Color(0xFF1E1E1E);
  static const Color _showcaseMutedText = Color(0xFFA0A4AB);
  static const double _showcaseCardPadding = 16;
  static const double _showcaseMinPhotoHeight = 240;

  late final ProfileRepository _profileRepository;
  final _imageRepository = ImageRepository();
  final _educationImageFutures = <String, Future<dynamic>>{};
  final _workImageFutures = <String, Future<dynamic>>{};
  ConnectionsBloc? _connectionsBloc;

  String currentUserId = '';

  bool _isLoading = true;
  String? _error;
  UserFullProfile? _userProfile;
  bool _isConnected = false;
  bool _isCheckingConnection = false;
  bool _isOwnProfile = false;
  // Read by the nickname switch only, so a save rebuilds the switch, not the page.
  final _isSavingNickname = ValueNotifier<bool>(false);
  bool _isRequestingConnection = false;
  bool _hasPendingRequest = false;
  bool _isCancellingRequest = false;
  bool _isPrivateProfile = false;
  bool _connectionLimitReached = false;
  String _connectionLimitMessage =
      'You have reached the maximum number of connections for your account level.';
  int? _connectionUsageCount;
  String? _pendingConnectionId;
  StreamSubscription<ConnectionsState>? _connectionSubscription;
  // Bumped when the connect button's inputs change (checking, requesting,
  // pending, usage), so a response rebuilds the button and not the whole page.
  final _connectionRevision = ValueNotifier<int>(0);
  // Bumped when the profile depth loads; the stats card and the profile tab
  // sections read it through [_withDepth].
  final _depthRevision = ValueNotifier<int>(0);
  ProfileDepthSummary? _profileDepth;
  bool _isLoadingProfileDepth = false;
  DateTime? _profileDepthLoadedAt;
  ProfilePreviewAudience? _resolvedPreviewAudience;
  UserProvider? _userProvider;
  // The tab bodies, kept while their inputs stay the same: a page rebuild then
  // reuses the same widget and the tab (the posts list above all) is not
  // rebuilt with it.
  final _tabCache = <String, ({Object key, Widget widget})>{};

  bool get _isPreviewMode => widget.previewAudience != null;

  // Enhanced scroll controller for auto-scroll functionality
  late ScrollController _nestedScrollController;
  Timer? _autoScrollTimer;
  bool _isUserScrolling = false;
  double _lastScrollPosition = 0;
  static const double _autoScrollThreshold =
      100.0; // Minimum scroll distance to trigger auto-scroll
  static const Duration _scrollIdleTimeout = Duration(
    milliseconds: 1500,
  ); // How long to wait after user stops scrolling

  String get _targetUserId {
    final incomingUserId = widget.userId.trim();
    if (incomingUserId.isNotEmpty) {
      return incomingUserId;
    }
    return currentUserId.trim();
  }

  bool get _canViewOwnProfile => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canViewOwnProfile,
  );

  bool get _canInviteConnections => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canInviteOtherUsers,
  );

  int? get _maxConnections =>
      AuthCapabilityHelper.capabilitiesOf(context).maxConnections;

  bool get _hasReachedConnectionLimit {
    final capabilities = AuthCapabilityHelper.capabilitiesOf(context);
    if (capabilities.hasFullUnlimitedSystemAccess) return false;

    final maxConnections = capabilities.maxConnections;
    if (maxConnections == null || _connectionUsageCount == null) {
      return _connectionLimitReached;
    }
    if (maxConnections < 0) return false;
    return _connectionUsageCount! >= maxConnections;
  }

  String get _connectionLimitText {
    final maxConnections = _maxConnections;
    if (maxConnections != null) {
      return 'You have reached your connection limit of $maxConnections.';
    }
    return _connectionLimitMessage;
  }

  bool _isViewingOwnProfileTarget(String targetUserId) {
    return widget.userId.trim().isEmpty ||
        (currentUserId.isNotEmpty && targetUserId == currentUserId);
  }

  String formatDate(DateTime? date) {
    return date != null ? intl.DateFormat('MM/dd/yyyy').format(date) : '';
  }

  String _formatPostTimestamp(DateTime date) {
    final localDate = date.toLocal();
    final difference = DateTime.now().difference(localDate);

    if (difference.inMinutes < 1) {
      return 'Just now';
    }
    if (difference.inHours < 1) {
      return '${difference.inMinutes}m ago';
    }
    if (difference.inDays < 1) {
      return '${difference.inHours}h ago';
    }
    if (difference.inDays < 7) {
      return '${difference.inDays}d ago';
    }
    return intl.DateFormat('MMM d').format(localDate);
  }

  void _showProfileOptions(BuildContext context) {
    if (_isOwnProfile) {
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: Icon(
                    Icons.flag_outlined,
                    color: AppColors.getTextPrimary(sheetContext),
                  ),
                  title: Text(
                    'Report User',
                    style: TextStyle(
                      color: AppColors.getTextPrimary(sheetContext),
                    ),
                  ),
                  subtitle: Text(
                    'Let us know if this profile violates community guidelines.',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(sheetContext),
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _reportUser(context);
                  },
                ),
                ListTile(
                  leading: Icon(
                    Icons.block_rounded,
                    color: AppColors.errorColor(sheetContext),
                  ),
                  title: Text(
                    'Block User',
                    style: TextStyle(color: AppColors.errorColor(sheetContext)),
                  ),
                  subtitle: Text(
                    'Hide their posts and comments and remove them from your connections.',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(sheetContext),
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _blockUser(context);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  bool get _canBlockAndReport => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canBlockAndReport,
  );

  bool _isConnectionLimitMessage(String message) {
    final normalized = message.toLowerCase();
    return normalized.contains('connection') &&
        (normalized.contains('limit') ||
            normalized.contains('maximum') ||
            normalized.contains('quota'));
  }

  void _refreshConnectionSummary() {
    final targetUserId = _targetUserId;
    if (targetUserId.isEmpty) return;

    _fetchConnectionStats(targetUserId);
    unawaited(_loadPendingRequest());
    // On the viewer's own profile the stats answer above also carries the
    // usage (see _setupBlocListener); reading it again would repeat the call.
    if (!_isViewingCurrentUser) unawaited(_loadConnectionUsage());
  }

  bool get _isViewingCurrentUser {
    final viewerId = currentUserId.trim();
    return viewerId.isNotEmpty && _targetUserId == viewerId;
  }

  /// Asks for the connection count of [userId] through the page's own bloc,
  /// the one the stats card and the listener below read.
  void _fetchConnectionStats(String userId) {
    _connectionsBloc?.add(FetchConnectionStatsEvent(userId));
  }

  void _applyConnectionUsage(ConnectionStats stats) {
    if (!mounted) return;
    final reachedBefore = _hasReachedConnectionLimit;
    final textBefore = _connectionLimitText;
    _connectionUsageCount = stats.connections + stats.userRequests;
    _connectionLimitReached = _hasReachedConnectionLimit;
    _connectionLimitMessage = _connectionLimitText;
    // Only the connect button shows these: skip the rebuild when it would
    // look the same (always so on the viewer's own profile).
    if (reachedBefore != _hasReachedConnectionLimit ||
        textBefore != _connectionLimitText) {
      _refreshConnectionButton();
    }
  }

  void _refreshConnectionButton() {
    if (mounted) _connectionRevision.value++;
  }

  Widget _withDepth(Widget Function(BuildContext context) build) {
    return ValueListenableBuilder<int>(
      valueListenable: _depthRevision,
      builder: (context, _, _) => build(context),
    );
  }

  Widget _cachedTab(String name, Object key, Widget Function() build) {
    final cached = _tabCache[name];
    if (cached != null && cached.key == key) return cached.widget;
    final widget = build();
    _tabCache[name] = (key: key, widget: widget);
    return widget;
  }

  /// Takes the signed-in user's profile when it is replaced (the posts tab
  /// reads it again and stores it), so the own profile never shows an older
  /// copy.
  void _onUserProviderChanged() {
    if (!mounted || !_isOwnProfile || _isPreviewMode) return;
    final currentProfile = _userProvider?.user;
    if (currentProfile == null || _userProfile == currentProfile) return;

    void apply() {
      final latest = _userProvider?.user;
      if (!mounted || !_isOwnProfile || latest == null) return;
      if (_userProfile == latest) return;
      setState(() => _userProfile = latest);
    }

    // A notification during a build cannot call setState.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  /// The viewer's own count, for the connection limit. Only needed when the
  /// viewed profile is someone else's; otherwise the stats of the profile are
  /// the viewer's own.
  Future<void> _loadConnectionUsage() async {
    final userId = currentUserId.trim();
    if (userId.isEmpty) return;

    try {
      final response = await GetIt.instance<ApiClient>().get(
        '/connection/connection-requests/connection-count/$userId',
      );
      _applyConnectionUsage(ConnectionStats.fromJson(response.data));
    } catch (_) {
      // Leave existing connection limit state unchanged if this endpoint fails.
    }
  }

  void _showBlockReportRestrictionDialog(BuildContext context) {
    AuthCapabilityHelper.showLevelRestrictionDialog(
      context,
      message: 'Your account does not currently allow blocking or reporting.',
    );
  }

  Future<void> _blockUser(BuildContext context) async {
    final targetUserId = _targetUserId;
    if (targetUserId.isEmpty) {
      return;
    }

    if (!_canBlockAndReport) {
      _showBlockReportRestrictionDialog(context);
      return;
    }

    final displayName =
        '${_userProfile?.firstName ?? ''} ${_userProfile?.lastName ?? ''}'
            .trim();
    final blocked = await showBlockUserFlow(
      context,
      userId: targetUserId,
      displayName: displayName,
    );

    // Leave the profile once blocked: the screen underneath has already
    // dropped their content (ticket 2170).
    if (blocked && context.mounted) {
      await Navigator.of(context).maybePop();
    }
  }

  Future<void> _reportUser(BuildContext context) async {
    final targetUserId = _targetUserId;
    if (targetUserId.isEmpty) {
      return;
    }

    if (!_canBlockAndReport) {
      _showBlockReportRestrictionDialog(context);
      return;
    }

    final reason = await showReportBottomSheet(
      context,
      title: 'Report User',
      description:
          'Reports are confidential. Let us know if this profile violates our guidelines.',
      submitLabel: 'Report',
    );

    if (!mounted || reason == null) {
      return;
    }

    try {
      await _profileRepository.reportUser(targetUserId, reason: reason);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Report submitted. Thanks for helping keep Veryfyd safe.',
          ),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to submit report. Please try again.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _profileRepository = widget.profileRepository ?? ProfileRepository();
    final currentUser = Provider.of<UserProvider>(context, listen: false).user;
    currentUserId = (currentUser.id ?? '').trim();

    _setupScrollController();
    _loadUserProfile();

    if (_isPreviewMode) {
      return;
    }

    _connectionsBloc = ConnectionsBloc();
    _userProvider = Provider.of<UserProvider>(context, listen: false)
      ..addListener(_onUserProviderChanged);

    // Use WidgetsBinding to ensure context is ready
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _setupBlocListener();
        final targetUserId = _targetUserId;
        if (targetUserId.isNotEmpty) {
          _fetchConnectionStats(targetUserId);
        }
        // One read of the viewer's count per open: on their own profile the
        // stats above are that count, so only another profile needs this.
        if (!_isViewingCurrentUser) unawaited(_loadConnectionUsage());
      }
    });

    // UserProfileViewPage initialized
  }

  void _preloadUserPosts() {
    // Load this user's posts using FetchPostsByAuthor
    // UserPostPage will display them and filter by author.id
    final targetUserId = _targetUserId;
    if (targetUserId.isEmpty) return;
    if (_isPrivateProfile && !_isOwnProfile) return;
    if (_isViewingOwnProfileTarget(targetUserId) && !_canViewOwnProfile) return;

    final postBloc = context.read<PostBloc>();
    postBloc.add(post_events.FetchPostsByAuthor(targetUserId, reset: true));
  }

  Future<void> _loadProfileDepth({bool force = false}) async {
    final targetUserId = _targetUserId;
    if (targetUserId.isEmpty) return;
    if (_isViewingOwnProfileTarget(targetUserId) && !_canViewOwnProfile) return;
    if (_isLoadingProfileDepth && !force) return;

    if (!force &&
        _profileDepthLoadedAt != null &&
        DateTime.now().difference(_profileDepthLoadedAt!) <
            const Duration(seconds: 15)) {
      return;
    }

    if (mounted) {
      _isLoadingProfileDepth = true;
      _depthRevision.value++;
    }

    try {
      final summary = await GetIt.instance<PostRepository>().getProfileDepth(
        targetUserId,
      );

      if (!mounted) return;

      _profileDepth = summary;
      _profileDepthLoadedAt = DateTime.now();
    } catch (_) {
      // Keep the profile page resilient even if the depth endpoint is down.
    } finally {
      if (mounted) {
        _isLoadingProfileDepth = false;
        _depthRevision.value++;
      }
    }
  }

  void _setupBlocListener() {
    _connectionSubscription?.cancel(); // Cancel existing subscription

    // Listen to this page's own ConnectionsBloc, not the context's: that one
    // can be the app-level bloc shared with every other open profile, and its
    // request states carry no user id to tell whose Follow they answer.
    _connectionSubscription = _connectionsBloc?.stream.listen(
      (state) {
        if (!mounted) return; // Safety check

        if (state is ConnectionStatsLoadedState) {
          if (_isViewingCurrentUser) _applyConnectionUsage(state.stats);
        } else if (state is ConnectionRequestLoadingState) {
          _isRequestingConnection = true;
          _refreshConnectionButton();
        } else if (state is ConnectionRequestSuccessState) {
          _isRequestingConnection = false;
          _hasPendingRequest = true; // Mark as pending after request sent
          _refreshConnectionButton();
          _refreshConnectionSummary();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  state.message,
                  style: const TextStyle(color: AppColors.snackBarTextOnYellow),
                ),
                backgroundColor: AppColors.primary,
              ),
            );
          }
        } else if (state is ConnectionRequestErrorState) {
          // The server knows better than the cached lists: when it refuses
          // because the two are already linked, show that link.
          final message = state.message.toLowerCase();
          final alreadyConnected = message.contains('already connected');
          final alreadyRequested = message.contains(
            'pending connection request already exists',
          );
          if (alreadyConnected) {
            ConnectionsCache.instance.markConnectedId(_targetUserId);
          } else if (alreadyRequested) {
            // Loads the request id, which Cancel needs. The server has the
            // request even when the list is too short to include it.
            unawaited(
              _loadPendingRequest(force: true).then((_) {
                if (mounted) {
                  _hasPendingRequest = true;
                  _refreshConnectionButton();
                }
              }),
            );
          }
          _isRequestingConnection = false;
          if (alreadyConnected) _isConnected = true;
          if (alreadyRequested) _hasPendingRequest = true;
          if (_isConnectionLimitMessage(state.message)) {
            _connectionLimitReached = true;
            _connectionLimitMessage = state.message;
          }
          // Connected also changes the media tab, so that one is the page's.
          if (alreadyConnected) {
            setState(() {});
          } else {
            _refreshConnectionButton();
          }
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.message),
                backgroundColor: AppColors.errorColor(context),
              ),
            );
          }
        }
      },
      onError: (error) {
        if (mounted) {
          _isRequestingConnection = false;
          _refreshConnectionButton();
        }
      },
    );
  }

  void _setupScrollController() {
    _nestedScrollController = ScrollController();
    _nestedScrollController.addListener(_onScrollChanged);
  }

  void _onScrollChanged() {
    if (!_nestedScrollController.hasClients) return;

    final currentPosition = _nestedScrollController.position.pixels;
    final maxScrollExtent = _nestedScrollController.position.maxScrollExtent;

    // Pagination disabled - UserPostPage now filters from global state
    // No need to load author-specific posts

    // Detect if user is actively scrolling
    if ((currentPosition - _lastScrollPosition).abs() > 5.0) {
      _isUserScrolling = true;
      _autoScrollTimer?.cancel();

      // Set timer to detect when user stops scrolling
      _autoScrollTimer = Timer(_scrollIdleTimeout, () {
        if (mounted) {
          _handleScrollIdle(currentPosition, maxScrollExtent);
        }
      });
    }

    _lastScrollPosition = currentPosition;
  }

  void _handleScrollIdle(double currentPosition, double maxScrollExtent) {
    _isUserScrolling = false;

    // Calculate the dynamic expanded height based on screen size
    final screenHeight = MediaQuery.sizeOf(context).height;
    final expandedHeight = screenHeight * 0.6;

    // Only trigger auto-scroll if user has scrolled significantly into the posts content
    // The threshold should be slightly more than the expanded height to ensure user is in posts area
    final scrollThreshold = expandedHeight * 0.7; // 70% of expanded height

    if (currentPosition > scrollThreshold &&
        currentPosition < maxScrollExtent - _autoScrollThreshold &&
        !_isUserScrolling) {
      // Only auto-scroll when user is not actively scrolling

      // Auto-scroll to show the tabs area
      _autoScrollToTabsView();
    }
  }

  void _autoScrollToTabsView() {
    if (!_nestedScrollController.hasClients || !mounted) return;

    // Calculate the ideal position where tabs are perfectly visible
    // This should position the view so tabs are pinned at the top
    final screenHeight = MediaQuery.sizeOf(context).height;
    final expandedHeight = screenHeight * 0.6;

    // Target position should be where the SliverAppBar is collapsed and tabs are pinned
    final targetPosition = expandedHeight - kToolbarHeight;

    // Animate to the target position with smooth curve
    _nestedScrollController.animateTo(
      targetPosition,
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _connectionSubscription?.cancel();
    _userProvider?.removeListener(_onUserProviderChanged);
    _autoScrollTimer?.cancel();
    _nestedScrollController.dispose();
    _connectionsBloc?.close();
    _isSavingNickname.dispose();
    _connectionRevision.dispose();
    _depthRevision.dispose();
    _levelFromPosts.dispose();

    // Dispose isolated PostBloc to prevent memory leaks

    // Debug: Log disposal
    // UserProfileViewPage disposing

    super.dispose();
  }

  Future<void> _loadUserProfile() async {
    try {
      setState(() {
        _isLoading = true;
        _error = null;
        _isPrivateProfile = false;
        if (_isPreviewMode) {
          _userProfile = null;
          _resolvedPreviewAudience = null;
        }
      });

      final providerUser =
          Provider.of<UserProvider>(context, listen: false).user;
      var targetUserId = _targetUserId;
      if (targetUserId.isEmpty) {
        final fallbackUserId = providerUser.id?.trim() ?? '';
        if (fallbackUserId.isNotEmpty) {
          currentUserId = fallbackUserId;
          targetUserId = fallbackUserId;
        }
      }

      if (targetUserId.isEmpty) {
        setState(() {
          _error =
              _isPreviewMode
                  ? 'Unable to load profile preview. Please try again.'
                  : 'Unable to load profile: missing user ID';
          _isPrivateProfile = false;
        });
        return;
      }

      if (_isPreviewMode) {
        final preview = await _profileRepository.getProfilePreview(
          widget.previewAudience!,
        );
        if (!mounted) return;

        setState(() {
          _userProfile = preview.profile;
          _isOwnProfile = true;
          _isPrivateProfile = preview.profile.isPrivateProfile;
          _resolvedPreviewAudience = preview.audience;
        });
        return;
      }

      final isViewingOwnProfile = _isViewingOwnProfileTarget(targetUserId);
      if (isViewingOwnProfile) {
        if (!_canViewOwnProfile) {
          const message =
              'Your account does not currently allow viewing your own profile.';
          setState(() {
            _error = message;
            _isOwnProfile = true;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              AuthCapabilityHelper.showLevelRestrictionDialog(
                context,
                message: message,
              );
            }
          });
          return;
        }

        setState(() {
          _userProfile = providerUser;
          _isOwnProfile = true;
          _isPrivateProfile = false;
        });
        return;
      }

      final userProfile = await _profileRepository.getUserById(targetUserId);

      if (userProfile != null) {
        setState(() {
          _userProfile = userProfile;
          _isPrivateProfile =
              userProfile.isPrivateProfile && !isViewingOwnProfile;
        });
        await _checkIfOwnProfile();

        if (_isPrivateProfile && !_isOwnProfile) {
          return;
        }

        unawaited(_loadProfileDepth());
        _preloadUserPosts();

        if (!_isOwnProfile) {
          // Only the button waits for this; the profile shows meanwhile.
          unawaited(_checkConnectionStatus());
        }
      } else {
        setState(() {
          _error = 'User not found';
          _isPrivateProfile = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error =
            _isPreviewMode
                ? 'Unable to load profile preview. Please try again.'
                : 'Error loading user profile: $e';
        if (_isPreviewMode) {
          _userProfile = null;
        }
        _isPrivateProfile = false;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _checkIfOwnProfile() async {
    try {
      final loggedInUserId =
          Provider.of<UserProvider>(context, listen: false).user.id?.trim() ??
          '';
      final viewedUserId = _targetUserId;
      setState(() {
        _isOwnProfile =
            viewedUserId.isNotEmpty && loggedInUserId == viewedUserId;
      });
    } catch (e) {
      setState(() {
        _isOwnProfile = false;
      });
    }
  }

  /// Reads whether the viewer is connected with, or has a request out to,
  /// this user from the shared lists, which hold every page. The button
  /// waits for both, so a tap cannot race the first load.
  Future<void> _checkConnectionStatus() async {
    final targetUserId = _targetUserId;
    if (targetUserId.isEmpty || !mounted) return;

    _isCheckingConnection = true;
    _refreshConnectionButton();

    // A request out to this user may have been accepted or refused since
    // the list was loaded, so check it again. When it is gone, the cache
    // marks the connections list out of date.
    await _loadPendingRequest(
      force: PendingRequestsCache.instance.pendingReceiverIds.contains(
        targetUserId,
      ),
    );

    final connections = ConnectionsCache.instance;
    Connection? connection;
    var isConnected = false;
    try {
      final list = await connections.ensureLoaded(force: !connections.isFresh);
      connection = list.where((c) => c.userId == targetUserId).firstOrNull;
      isConnected = connections.isConnectedWith(targetUserId);
    } catch (_) {
      // Connect stays available: the server refuses a duplicate, and the
      // error handler then shows what it reports.
    }
    if (!mounted) return;

    if (connection?.hasBlockedCurrentUser ?? false) {
      _safeNavigateToHome('You cannot access this profile');
      return;
    }

    final connectedChanged = _isConnected != isConnected;
    _isConnected = isConnected;
    _isCheckingConnection = false;
    // The media tab reads isConnected too, so a change is the page's.
    if (connectedChanged) {
      setState(() {});
    } else {
      _refreshConnectionButton();
    }
  }

  /// Shows Pending while the viewer has a request out to this user, and keeps
  /// the request id that Cancel needs.
  Future<void> _loadPendingRequest({bool force = false}) async {
    final targetUserId = _targetUserId;
    if (targetUserId.isEmpty) return;

    final pending = PendingRequestsCache.instance;
    try {
      final requests = await pending.ensureLoaded(
        currentUserId: currentUserId,
        force: force || !pending.isFresh,
      );
      if (!mounted) return;
      _hasPendingRequest = requests.containsKey(targetUserId);
      _pendingConnectionId = requests[targetUserId];
      _refreshConnectionButton();
    } catch (_) {
      // Keep what the button shows when the list cannot be loaded.
    }
  }

  Future<void> _cancelConnectionRequest() async {
    final pendingConnectionId = _pendingConnectionId?.trim();
    if (pendingConnectionId == null || pendingConnectionId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Unable to cancel: missing connection id'),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
      return;
    }

    _isCancellingRequest = true;
    _refreshConnectionButton();

    try {
      // Use the DELETE endpoint to cancel the request
      await GetIt.instance<ApiClient>().delete(
        '/connection/connection-requests/cancel-my-request/$pendingConnectionId',
      );
      // Resolved here, so the reload does not read it as maybe accepted.
      PendingRequestsCache.instance
        ..markResolved(_targetUserId)
        ..invalidate();

      // Add haptic feedback for better UX
      HapticFeedback.lightImpact();

      if (mounted) {
        _hasPendingRequest = false;
        _pendingConnectionId = null;
        _isCancellingRequest = false;
        _refreshConnectionButton();

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Connection request cancelled successfully',
              style: TextStyle(color: AppColors.snackBarTextOnYellow),
            ),
            duration: Duration(seconds: 2),
            backgroundColor: AppColors.primary,
          ),
        );

        // Refresh the connection requests list
        unawaited(_loadPendingRequest());
        unawaited(_loadConnectionUsage());

        // Notify parent page that a request was cancelled by popping with result
        // This will trigger the connections page to refresh when we navigate back
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        _isCancellingRequest = false;
        _refreshConnectionButton();

        String message = 'Failed to cancel request. Please try again.';
        if (e is DioException) {
          final code = e.response?.statusCode;
          final data = e.response?.data;
          if (data is Map && data['message'] != null) {
            message = data['message'].toString();
          } else if (code != null) {
            message = 'Failed to cancel request (HTTP $code)';
          }
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 3),
            backgroundColor: AppColors.errorColor(context),
          ),
        );

        // Refresh from server to get accurate state
        PendingRequestsCache.instance.invalidate();
        unawaited(_loadPendingRequest());
      }
    }
  }

  void _showCancelRequestDialog() {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Cancel connection request?'),
          content: const Text(
            'Are you sure you want to cancel this connection request?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('No'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _cancelConnectionRequest();
              },
              style: TextButton.styleFrom(
                foregroundColor: AppColors.errorColor(context),
              ),
              child: const Text('Yes, cancel'),
            ),
          ],
        );
      },
    );
  }

  void _safeNavigateToHome(String message) {
    if (mounted && Navigator.canPop(context)) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => const HomePage()),
        (route) => false,
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    }
  }

  ImageProvider getUserProfileImage(String? url) {
    if (url == null || url.isEmpty) {
      return const AssetImage('assets/images/no-profile-pic.png');
    }

    try {
      return CachedNetworkImageProvider(
        url,
        cacheKey: stableImageCacheKey(url),
      );
    } catch (_) {
      return const AssetImage('assets/images/no-profile-pic.png');
    }
  }

  Widget _buildPreviewPage(BuildContext context) {
    final audience = _resolvedPreviewAudience ?? widget.previewAudience!;
    Widget content;

    if (_isLoading) {
      content = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      content = Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.getTextSecondary(context),
              fontSize: 16,
              height: 1.4,
            ),
          ),
        ),
      );
    } else if (_userProfile == null) {
      content = const Center(
        child: Text('Unable to load profile preview. Please try again.'),
      );
    } else if (_isPrivateProfile) {
      content = const LockedProfileView(
        title: 'Profile is private',
        subtitle: 'This profile is not available for the selected audience.',
      );
    } else {
      final profile = _userProfile!;
      final rawUserName = profile.profile?.userName ?? '';
      final userName =
          rawUserName.trim().isNotEmpty ? '@${rawUserName.trim()}' : '';
      final aboutMe = profile.profile?.aboutMe ?? '';
      final headerHeight = _calculateShowcaseExpandedHeight(
        context,
        profile: profile,
        aboutMe: aboutMe,
      );

      content = ListView(
        children: [
          SizedBox(
            height: headerHeight,
            child: _buildShowcaseProfileHeader(
              context: context,
              profile: profile,
              userName: userName,
              aboutMe: aboutMe,
            ),
          ),
          _buildPreviewOverview(context, profile),
        ],
      );
    }

    return Scaffold(
      backgroundColor: AppColors.getSurface(context),
      appBar: const PreferredSize(
        preferredSize: Size.fromHeight(kToolbarHeight),
        child: TopBar(
          title: 'Profile preview',
          showBackButton: true,
          showMenuIcon: false,
        ),
      ),
      body: Column(
        children: [
          ProfilePreviewBanner(
            audience: audience,
            onExit: () => Navigator.of(context).pop(),
          ),
          Expanded(child: content),
        ],
      ),
    );
  }

  Widget _buildPreviewOverview(BuildContext context, UserFullProfile profile) {
    final contact =
        profile.contactInformations.isEmpty
            ? null
            : profile.contactInformations.first;
    final location =
        '${contact?.cityState ?? ''} ${contact?.country ?? ''}'.trim();
    final birthdate = formatDate(
      DateTime.tryParse(profile.profile?.birthdate ?? ''),
    );
    final gender = switch (profile.profile?.gender) {
      1 => 'Male',
      2 => 'Female',
      3 => 'Prefer not to say',
      _ => '',
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Overview',
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.getBackground(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.getDivider(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InfoItem(label: 'Location', value: location),
                InfoItem(label: 'Birthdate', value: birthdate),
                InfoItem(label: 'Gender', value: gender),
                InfoItem(label: 'Website', value: contact?.website ?? ''),
              ],
            ),
          ),
          if (profile.educationalBackgrounds.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              'Educational Background',
              style: TextStyle(
                color: AppColors.getTextPrimary(context),
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            ...profile.educationalBackgrounds.map(
              (education) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.school_outlined),
                title: Text(education.schoolName),
                subtitle: Text(education.degree),
              ),
            ),
          ],
          if (profile.workplaces.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              'Workplace',
              style: TextStyle(
                color: AppColors.getTextPrimary(context),
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            ...profile.workplaces.map(
              (workplace) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.work_outline),
                title: Text(workplace.companyName ?? ''),
                subtitle: Text(workplace.position ?? ''),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isPreviewMode) {
      return _buildPreviewPage(context);
    }

    // The page's own bloc (closed in dispose), so the stats card, the
    // listener and the fetch all share one connection-count read.
    return BlocProvider<ConnectionsBloc>.value(
      // created in initState; the fallback only covers a preview page that turns into a normal one without being rebuilt from scratch
      value: _connectionsBloc ??= ConnectionsBloc(),
      // No PostBloc listener here: nothing on this page reads that bloc (the
      // posts tab owns its list), and an empty setState on every state of a
      // bloc shared with the feed rebuilt the whole profile each time.
      child: Consumer<ThemeService>(
        builder: (context, themeService, child) {
          // The own profile follows the provider's user through
          // _onUserProviderChanged, not through a callback on every build.
          if (_isLoading) {
            return Scaffold(
              backgroundColor: AppColors.getSurface(context),
              appBar: const PreferredSize(
                preferredSize: Size.fromHeight(kToolbarHeight),
                child: TopBar(
                  title: 'Profile',
                  showBackButton: true,
                  showMenuIcon: false,
                ),
              ),
              body: const Center(child: CircularProgressIndicator()),
            );
          }

          if (_error != null) {
            return Scaffold(
              backgroundColor: AppColors.getSurface(context),
              appBar: const PreferredSize(
                preferredSize: Size.fromHeight(kToolbarHeight),
                child: TopBar(
                  title: 'Profile',
                  showBackButton: true,
                  showMenuIcon: false,
                ),
              ),
              body: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 80,
                      color: AppColors.getTextHint(context),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Error',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppColors.getTextPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32.0),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          fontSize: 16,
                          color: AppColors.getTextSecondary(context),
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: _loadUserProfile,
                      style: AppButtonStyles.primary(context).merge(
                        ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            );
          }

          if (_userProfile == null) {
            return Scaffold(
              backgroundColor: AppColors.getSurface(context),
              appBar: const PreferredSize(
                preferredSize: Size.fromHeight(kToolbarHeight),
                child: TopBar(
                  title: 'Profile',
                  showBackButton: true,
                  showMenuIcon: false,
                ),
              ),
              body: const Center(child: Text('User not found')),
            );
          }

          if (_isPrivateProfile && !_isOwnProfile) {
            return Scaffold(
              backgroundColor: AppColors.getSurface(context),
              appBar: const PreferredSize(
                preferredSize: Size.fromHeight(kToolbarHeight),
                child: TopBar(
                  title: 'Profile',
                  showBackButton: true,
                  showMenuIcon: false,
                ),
              ),
              body: const LockedProfileView(
                title: 'Profile is private',
                subtitle:
                    'This account is private and is not available to view right now.',
                infoNote:
                    'Minor profiles stay private by default to help keep younger users safe.',
              ),
            );
          }

          final profile = _userProfile!;
          final rawUserName = profile.profile?.userName ?? '';
          final userName =
              rawUserName.trim().isNotEmpty ? '@${rawUserName.trim()}' : '';

          final aboutMe = profile.profile?.aboutMe ?? '';
          final showcaseExpandedHeight = _calculateShowcaseExpandedHeight(
            context,
            profile: profile,
            aboutMe: aboutMe,
          );

          return Scaffold(
            backgroundColor: AppColors.getSurface(context),
            appBar: const PreferredSize(
              preferredSize: Size.fromHeight(kToolbarHeight),
              child: TopBar(
                title: 'Profile',
                showBackButton: true,
                showMenuIcon: false,
              ),
            ),
            body: DefaultTabController(
              length: 4,
              initialIndex: 1,
              child: Builder(
                builder: (context) {
                  return NestedScrollView(
                    controller: _nestedScrollController,
                    physics: const BouncingScrollPhysics(),
                    headerSliverBuilder: (context, innerBoxIsScrolled) {
                      return [
                        SliverAppBar(
                          automaticallyImplyLeading: false,
                          expandedHeight: showcaseExpandedHeight,
                          floating: false,
                          pinned: false,
                          snap: false,
                          stretch: true,
                          stretchTriggerOffset: 100.0,
                          // backgroundColor removed - let theme handle it automatically
                          flexibleSpace: FlexibleSpaceBar(
                            stretchModes: const [
                              StretchMode.zoomBackground,
                              StretchMode.fadeTitle,
                            ],
                            background: _buildShowcaseProfileHeader(
                              context: context,
                              profile: profile,
                              userName: userName,
                              aboutMe: aboutMe,
                            ),
                          ),
                        ),

                        // 👇 sticky TabBar
                        SliverPersistentHeader(
                          pinned: true,
                          delegate: _SliverTabBarDelegate(
                            TabBar(
                              isScrollable: true,
                              onTap: (index) {
                                if (index == 0) {
                                  _loadProfileDepth();
                                }
                              },
                              labelColor: AppColors.primary,
                              unselectedLabelColor: AppColors.getTextSecondary(
                                context,
                              ),
                              dividerColor: Colors.transparent,
                              indicator: const UnderlineTabIndicator(
                                borderSide: BorderSide(
                                  width: 2.0,
                                  color: AppColors.primary,
                                ),
                                insets: EdgeInsets.fromLTRB(
                                  0.0,
                                  0.0,
                                  0.0,
                                  46.0,
                                ),
                                // push line upward (46px is approx. tab height - adjust as needed)
                              ),
                              tabs: const [
                                Tab(
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.person_4_outlined, size: 18),
                                      SizedBox(width: 6),
                                      Text('Profile'),
                                    ],
                                  ),
                                ),
                                Tab(
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.dynamic_feed_outlined,
                                        size: 18,
                                      ),
                                      SizedBox(width: 6),
                                      Text('Posts'),
                                    ],
                                  ),
                                ),
                                Tab(
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.photo_library_outlined,
                                        size: 18,
                                      ),
                                      SizedBox(width: 6),
                                      Text('Media'),
                                    ],
                                  ),
                                ),
                                Tab(
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.repeat_rounded, size: 18),
                                      SizedBox(width: 6),
                                      Text('Shared'),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ];
                    },
                    body: TabBarView(
                      children: [
                        // Profile Tab
                        SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _withDepth(_buildProfileActivitySection),
                              _withDepth(_buildProfileBadgesSection),
                              _withDepth(_buildPinnedHighlightsSection),
                              const Padding(
                                padding: EdgeInsets.all(16.0),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'Overview',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                              Stack(
                                children: [
                                  Container(
                                    width: 600,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: AppColors.getBackground(context),
                                      borderRadius: BorderRadius.circular(12),
                                      boxShadow: [
                                        BoxShadow(
                                          color: AppColors.getDivider(context),
                                          blurRadius: 6,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        InfoItem(
                                          label: 'Location',
                                          value:
                                              "${profile.contactInformations.isNotEmpty ? profile.contactInformations[0].cityState : ''} ${profile.contactInformations.isNotEmpty ? profile.contactInformations[0].country : ''}",
                                        ),
                                        if (_isOwnProfile)
                                          InfoItem(
                                            label: 'Phone Number',
                                            value:
                                                profile
                                                        .contactInformations
                                                        .isNotEmpty
                                                    ? profile
                                                        .contactInformations[0]
                                                        .contactNumber
                                                    : '',
                                          ),
                                        if (_isOwnProfile)
                                          InfoItem(
                                            label: 'Email Address',
                                            value: profile.email ?? '',
                                          ),
                                        InfoItem(
                                          label: 'Birthdate',
                                          value: formatDate(
                                            DateTime.tryParse(
                                              profile.profile?.birthdate ?? '',
                                            ),
                                          ),
                                        ),
                                        InfoItem(
                                          label: 'Gender',
                                          value:
                                              profile.profile?.gender == 1
                                                  ? 'Male'
                                                  : profile.profile?.gender == 2
                                                  ? 'Female'
                                                  : profile.profile?.gender == 3
                                                  ? 'Prefer not to say'
                                                  : '',
                                        ),
                                        InfoItem(
                                          label: 'Website',
                                          value:
                                              profile
                                                      .contactInformations
                                                      .isNotEmpty
                                                  ? profile
                                                      .contactInformations[0]
                                                      .website
                                                  : '',
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (_isOwnProfile)
                                    Positioned(
                                      top: 8,
                                      right: 20,
                                      child: IconButton(
                                        icon: const Icon(Icons.edit),
                                        onPressed: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder:
                                                  (context) =>
                                                      const UpdateContactInfoPage(),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                ],
                              ),

                              if (_isOwnProfile)
                                buildSectionHeader(
                                  'Educational Background',
                                  () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder:
                                            (context) =>
                                                const UpdateEducationPage(),
                                      ),
                                    );
                                  },
                                ),

                              if (!_isOwnProfile &&
                                  profile.educationalBackgrounds.isNotEmpty)
                                buildSectionHeader(
                                  'Educational Background',
                                  () => {},
                                ),

                              if (profile
                                  .educationalBackgrounds
                                  .isNotEmpty) ...[
                                ListView.builder(
                                  itemCount:
                                      profile.educationalBackgrounds.length,
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemBuilder: (context, index) {
                                    final education =
                                        profile.educationalBackgrounds[index];
                                    return _buildCardForSchool(
                                      context,
                                      education.schoolLogo ?? '',
                                      education.degree,
                                      education.schoolName,
                                      education,
                                    );
                                  },
                                ),
                              ],
                              if (_isOwnProfile)
                                buildSectionHeader('Workplace', () async {
                                  final updated = await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder:
                                          (context) =>
                                              const UpdateWorkplacePage(),
                                    ),
                                  );
                                  if (updated == true && context.mounted) {
                                    setState(() {
                                      _userProfile =
                                          Provider.of<UserProvider>(
                                            context,
                                            listen: false,
                                          ).user;
                                    });
                                  }
                                }),

                              if (!_isOwnProfile &&
                                  profile.workplaces.isNotEmpty)
                                buildSectionHeader('Workplace', () => {}),

                              if (profile.workplaces.isNotEmpty) ...[
                                ListView.builder(
                                  itemCount: profile.workplaces.length,
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemBuilder: (context, index) {
                                    final work = profile.workplaces[index];
                                    return _buildCardForWork(
                                      context,
                                      work.companyLogo ?? '',
                                      work.position ?? '',
                                      work.companyName ?? '',
                                      work,
                                    );
                                  },
                                ),
                                const SizedBox(height: 40),
                              ],
                            ],
                          ),
                        ),
                        // Posts Tab with shared PostBloc
                        // The tabs below are rebuilt only when their inputs (or the
                        // theme, which the colours follow) change, not with
                        // every rebuild of the page.
                        _cachedTab(
                          'posts',
                          (_targetUserId, themeService.isDarkMode),
                          () => UserPostPage(
                            userId: _targetUserId,
                            onAuthorLevel: _onAuthorLevel,
                          ),
                        ),
                        // Gallery Tab
                        _cachedTab(
                          'gallery',
                          (
                            _targetUserId,
                            _isOwnProfile,
                            _isConnected,
                            themeService.isDarkMode,
                          ),
                          () => GalleryView(
                            // Reads isConnected once; rebuild it when the
                            // connection status arrives.
                            key: ValueKey(_isConnected),
                            userId: _targetUserId,
                            isOwnProfile: _isOwnProfile,
                            isConnected: _isConnected,
                          ),
                        ),
                        _cachedTab(
                          'shared',
                          (_targetUserId, themeService.isDarkMode),
                          () => ProfilePostCollectionView(
                            loadPage:
                                (page, pageSize) =>
                                    GetIt.instance<PostRepository>()
                                        .getRepostedPostsPaginated(
                                          _targetUserId,
                                          page: page,
                                          pageSize: pageSize,
                                        ),
                            emptyTitle: 'No reposted posts yet',
                            emptySubtitle:
                                'Shared feed posts will appear here once this profile reposts something.',
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  /// Level of the viewed user, taken from their own posts (the profile and
  /// search responses do not carry it, but every post lists its author's
  /// level). Stays null for a user with no posts, which shows no stars.
  /// A notifier, so the level arriving with the posts rebuilds the stars row
  /// and not the page.
  final _levelFromPosts = ValueNotifier<int?>(null);

  void _onAuthorLevel(int level) {
    if (!mounted) return;
    _levelFromPosts.value = level;
  }

  /// The signed-in user's level, or null when the session is not available
  /// here; a missing level only means no stars, never an error.
  int? _signedInUserLevel(BuildContext context) {
    try {
      return AuthCapabilityHelper.userLevelOf(context);
    } catch (_) {
      return null;
    }
  }

  Widget _buildShowcaseProfileHeader({
    required BuildContext context,
    required UserFullProfile profile,
    required String userName,
    required String aboutMe,
  }) {
    final fullName =
        '${profile.firstName ?? ''} ${profile.lastName ?? ''}'.trim();
    final effectiveName = fullName.isEmpty ? 'Veryfyd User' : fullName;
    final targetUserId = _targetUserId;
    final profilePicFileId = profile.profile?.profilePic ?? '';
    final showOwnerControls = _isOwnProfile && !_isPreviewMode;
    final nickname = userName.trim().replaceFirst('@', '');
    final bioText = _resolveShowcaseBioText(profile, aboutMe);

    return Container(
      color: _showcaseBackground,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FaceAwareProfilePhoto(
                    fileId: profilePicFileId,
                    noImageUrl: 'assets/images/no-profile-pic.png',
                  ),
                  if (showOwnerControls)
                    Positioned(
                      top: 14,
                      right: 14,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color.fromRGBO(30, 34, 42, 0.85),
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: IconButton(
                          onPressed: pickAndUpload,
                          padding: EdgeInsets.zero,
                          icon: const Icon(
                            Icons.photo_camera_rounded,
                            size: 22,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  // Report-profile entry point hidden temporarily (2026-08-11).
                  // Restore by removing "&& false" below. Preview mode must
                  // never expose non-owner profile actions.
                  // ignore: dead_code
                  if (!_isOwnProfile && !_isPreviewMode && false)
                    Positioned(
                      top: 14,
                      right: 14,
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: const Color.fromRGBO(255, 255, 255, 0.85),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: IconButton(
                          onPressed: () => _showProfileOptions(context),
                          padding: EdgeInsets.zero,
                          icon: const Icon(
                            Icons.more_horiz,
                            size: 20,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(_showcaseCardPadding),
            decoration: BoxDecoration(
              color: _showcaseCardColor,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The whole name stays visible: a long one is shrunk to fit.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    effectiveName,
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                    ),
                  ),
                ),
                ValueListenableBuilder<int?>(
                  valueListenable: _levelFromPosts,
                  builder: (context, levelFromPosts, _) {
                    // The user's own level comes from the session; another
                    // user's from the caller, since the profile response does
                    // not carry it.
                    final level =
                        _isOwnProfile
                            ? _signedInUserLevel(context)
                            : (widget.userLevel ?? levelFromPosts);
                    if (userName.trim().isEmpty &&
                        UserLevelStars.starsFor(level) <= 0) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              userName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _showcaseMutedText,
                                fontSize: 18,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                          if (UserLevelStars.starsFor(level) > 0) ...[
                            const SizedBox(width: 8),
                            UserLevelStars(level: level),
                          ],
                        ],
                      ),
                    );
                  },
                ),
                if (profile.isReported) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color.fromRGBO(255, 77, 79, 0.18),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color.fromRGBO(255, 77, 79, 0.6),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.flag_rounded,
                          size: 14,
                          color: Color(0xFFFF6B6B),
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Reported',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color.fromRGBO(255, 233, 233, 0.95),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (showOwnerControls) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Nickname',
                              style: TextStyle(
                                color: _showcaseMutedText,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              nickname,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _buildNicknameToggle(context),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                const Divider(height: 1, color: Color(0xFF3A3D43)),
                const SizedBox(height: 12),
                const Text(
                  'About',
                  style: TextStyle(color: _showcaseMutedText, fontSize: 15),
                ),
                const SizedBox(height: 4),
                _buildShowcaseBio(context, bioText),
                if (!_isPreviewMode) ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ValueListenableBuilder<int>(
                      valueListenable: _connectionRevision,
                      builder:
                          (context, _, _) => _buildShowcasePrimaryActionButton(
                            context,
                            targetUserId,
                          ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _buildShowcaseStats(),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The about text cut to [_maxShowcaseBioLines] lines; "See more" opens all
  /// of it, so the header keeps a fixed height.
  Widget _buildShowcaseBio(BuildContext context, String bioText) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: bioText, style: _showcaseBioTextStyle),
          textDirection: Directionality.of(context),
          maxLines: _maxShowcaseBioLines,
        )..layout(maxWidth: constraints.maxWidth);
        final isCut = painter.didExceedMaxLines;
        painter.dispose();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              bioText,
              maxLines: _maxShowcaseBioLines,
              overflow: TextOverflow.ellipsis,
              style: _showcaseBioTextStyle,
            ),
            if (isCut)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _showFullAbout(context, bioText),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'See more',
                    style: TextStyle(
                      color: AppColors.getPrimary(context),
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _showFullAbout(BuildContext context, String bioText) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _showcaseCardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder:
          (sheetContext) => SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetContext).size.height * 0.7,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'About',
                      style: TextStyle(color: _showcaseMutedText, fontSize: 15),
                    ),
                    const SizedBox(height: 8),
                    Text(bioText, style: _showcaseBioTextStyle),
                  ],
                ),
              ),
            ),
          ),
    );
  }

  Widget _buildShowcaseStats() {
    return Row(
      children: [
        Expanded(
          child: _withDepth(
            (_) => _buildShowcaseStatCard(
              count: formatNumber(_profileDepth?.totalPosts ?? 0),
              label: 'Posts',
              isLoading: _isLoadingProfileDepth && _profileDepth == null,
            ),
          ),
        ),
        Container(width: 1, height: 40, color: const Color(0xFF3A3D43)),
        Expanded(
          child: BlocBuilder<ConnectionsBloc, ConnectionsState>(
            builder: (context, state) {
              final isLoading = state is ConnectionStatsLoadingState;
              final count =
                  state is ConnectionStatsLoadedState
                      ? formatNumber(state.stats.connections)
                      : '0';
              return _buildShowcaseStatCard(
                count: count,
                label: 'Connections',
                isLoading: isLoading,
              );
            },
          ),
        ),
      ],
    );
  }

  String _resolveShowcaseBioText(UserFullProfile profile, String aboutMe) {
    final normalizedAboutMe = aboutMe.trim();
    if (normalizedAboutMe.isNotEmpty) {
      return normalizedAboutMe;
    }

    final locationText =
        profile.contactInformations.isNotEmpty
            ? '${profile.contactInformations[0].cityState} ${profile.contactInformations[0].country}'
                .trim()
            : '';

    if (locationText.isNotEmpty) {
      return locationText;
    }

    return 'Welcome to my page!';
  }

  /// Height of the header: the photo takes what the details card leaves, so
  /// the card is measured, and a photo of at least [_showcaseMinPhotoHeight]
  /// is added to it.
  double _calculateShowcaseExpandedHeight(
    BuildContext context, {
    required UserFullProfile profile,
    required String aboutMe,
  }) {
    final bioText = _resolveShowcaseBioText(profile, aboutMe);
    // Screen width less the header's side padding and the card's own.
    final availableWidth =
        MediaQuery.sizeOf(context).width - 24 - (_showcaseCardPadding * 2);

    final textPainter = TextPainter(
      text: TextSpan(text: bioText, style: _showcaseBioTextStyle),
      textDirection: Directionality.of(context),
      maxLines: _maxShowcaseBioLines,
    )..layout(maxWidth: availableWidth > 0 ? availableWidth : 1);
    final bioLines = textPainter.computeLineMetrics().length.clamp(1, 99);
    final bioIsCut = textPainter.didExceedMaxLines;
    textPainter.dispose();

    var card = _showcaseCardPadding * 2;
    card += 30 + 4 + 22; // name, @username
    if (profile.isReported) card += 32;
    if (_isOwnProfile && !_isPreviewMode) card += 14 + 52; // nickname row
    card += 10 + 1 + 12; // divider
    card += 18 + 4 + (bioLines * 21.0) + (bioIsCut ? 28 : 0); // about
    if (!_isPreviewMode) {
      card += 14 + 48; // action buttons
      card += 14 + 62; // posts and connections
    }

    return _showcaseMinPhotoHeight + 10 + card + 24;
  }

  Future<void> _showPreviewAudienceSheet() async {
    final selectedAudience = await showModalBottomSheet<ProfilePreviewAudience>(
      context: context,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder:
          (sheetContext) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                    child: Text(
                      'View profile as',
                      style: TextStyle(
                        color: AppColors.getTextPrimary(sheetContext),
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  ProfilePreviewAudiencePicker(
                    onSelected:
                        (audience) => Navigator.of(sheetContext).pop(audience),
                  ),
                ],
              ),
            ),
          ),
    );

    if (!mounted || selectedAudience == null) return;

    final ownerId = currentUserId.trim();
    if (ownerId.isEmpty) return;

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => UserProfileViewPage(
              userId: ownerId,
              previewAudience: selectedAudience,
              profileRepository: _profileRepository,
            ),
      ),
    );
  }

  Widget _buildNicknameToggle(BuildContext context) {
    final useNickname =
        context.watch<UserProvider>().user.profile?.useNickname ?? false;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Use Nick',
          style: TextStyle(color: _showcaseMutedText, fontSize: 16),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 64,
          height: 40,
          child: FittedBox(
            child: Semantics(
              label: 'Use Nick',
              child: ValueListenableBuilder<bool>(
                valueListenable: _isSavingNickname,
                builder:
                    (context, isSaving, _) => Switch(
                      value: useNickname,
                      onChanged: isSaving ? null : _saveNicknamePreference,
                      activeTrackColor: AppColors.getPrimary(context),
                      // The track is the full primary colour here, so the
                      // thumb must not be primary too, or it disappears into
                      // the track.
                      thumbColor: WidgetStateProperty.resolveWith(
                        (states) =>
                            states.contains(WidgetState.selected)
                                ? Colors.white
                                : null,
                      ),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _saveNicknamePreference(bool value) async {
    if (_isSavingNickname.value) return;
    _isSavingNickname.value = true;
    var saved = false;
    try {
      saved = await context.read<UserProvider>().updateNicknamePreference(
        value,
      );
    } catch (_) {
      // Leave the last saved setting visible if the request fails.
    }
    if (!mounted) return;
    _isSavingNickname.value = false;
    if (!saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to save Use Nick. Please try again.'),
        ),
      );
    }
  }

  Widget _buildShowcasePrimaryActionButton(
    BuildContext context,
    String targetUserId,
  ) {
    if (_isPreviewMode) {
      return const SizedBox.shrink();
    }

    if (_isOwnProfile) {
      final gold = AppColors.getPrimary(context);
      return Row(
        children: [
          Expanded(
            child: ElevatedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const UpdateProfilePage(),
                  ),
                );
              },
              style: _showcasePillStyle(
                backgroundColor: gold,
                foregroundColor: Colors.black87,
              ).copyWith(
                minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
              icon: const Icon(Icons.edit_rounded, size: 20),
              label: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Edit profile'),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _showPreviewAudienceSheet,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                side: BorderSide(color: gold),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              icon: const Icon(Icons.visibility_outlined, size: 20),
              label: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('View profile as'),
              ),
            ),
          ),
        ],
      );
    }
    if (_isCheckingConnection ||
        _isRequestingConnection ||
        _isCancellingRequest) {
      return ElevatedButton(
        onPressed: null,
        style: _showcasePillStyle(
          backgroundColor: const Color.fromRGBO(255, 255, 255, 0.35),
          foregroundColor: Colors.black87,
        ),
        child: const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
        ),
      );
    }

    if (_isConnected) {
      return ElevatedButton.icon(
        onPressed: () => _openMessengerChat(context, targetUserId),
        icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
        label: const Text('Message'),
        style: _showcasePillStyle(
          backgroundColor: AppColors.getPrimary(context),
          foregroundColor: Colors.black87,
        ),
      );
    }

    if (_hasPendingRequest) {
      return ElevatedButton.icon(
        onPressed: _showCancelRequestDialog,
        icon: const Icon(Icons.schedule_rounded, size: 17),
        label: const Text('Pending'),
        style: _showcasePillStyle(
          backgroundColor: const Color.fromRGBO(255, 255, 255, 0.28),
          foregroundColor: Colors.white,
        ),
      );
    }

    if (!_canInviteConnections) {
      return ElevatedButton.icon(
        onPressed: null,
        icon: const Icon(Icons.lock_outline_rounded, size: 17),
        label: const Text('Unavailable'),
        style: _showcasePillStyle(
          backgroundColor: const Color.fromRGBO(255, 255, 255, 0.28),
          foregroundColor: Colors.white,
        ),
      );
    }

    if (_hasReachedConnectionLimit) {
      return ElevatedButton.icon(
        onPressed: () {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(_connectionLimitText),
              backgroundColor: AppColors.errorColor(context),
            ),
          );
        },
        icon: const Icon(Icons.info_outline_rounded, size: 17),
        label: const Text('Limit reached'),
        style: _showcasePillStyle(
          backgroundColor: const Color.fromRGBO(255, 255, 255, 0.28),
          foregroundColor: Colors.white,
        ),
      );
    }

    return ElevatedButton.icon(
      onPressed: () {
        if (!_canInviteConnections) return;
        if (_hasReachedConnectionLimit) return;
        if (_isRequestingConnection) return;
        _connectionsBloc?.add(CreateConnectionRequestEvent(targetUserId));
      },
      icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
      label: const Text('Connect'),
      style: _showcasePillStyle(
        backgroundColor: AppColors.getPrimary(context),
        foregroundColor: Colors.black87,
      ),
    );
  }

  ButtonStyle _showcasePillStyle({
    required Color backgroundColor,
    required Color foregroundColor,
  }) {
    return ElevatedButton.styleFrom(
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
      elevation: 0,
      minimumSize: const Size(116, 48),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    );
  }

  Widget _buildShowcaseStatCard({
    required String count,
    required String label,
    required bool isLoading,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 30,
          child:
              isLoading
                  ? const Center(
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                  )
                  : Text(
                    count,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
        ),
        Text(
          label,
          style: const TextStyle(color: _showcaseMutedText, fontSize: 17),
        ),
      ],
    );
  }

  Widget _buildProfileActivitySection(BuildContext context) {
    final summary = _profileDepth;
    if (summary == null && !_isLoadingProfileDepth) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.getCardSurface(context),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.getDivider(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Profile depth',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Highlights built from posts, reactions, reposts, and views.',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.getTextSecondary(context),
              ),
            ),
            const SizedBox(height: 14),
            if (summary == null)
              const Center(child: CircularProgressIndicator())
            else ...[
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _buildProfileMetricCard(
                    context,
                    label: 'Pinned',
                    value: formatNumber(summary.pinnedPostsCount),
                    icon: Icons.push_pin_rounded,
                  ),
                  _buildProfileMetricCard(
                    context,
                    label: 'Media',
                    value: formatNumber(summary.mediaPostsCount),
                    icon: Icons.photo_library_outlined,
                  ),
                  _buildProfileMetricCard(
                    context,
                    label: 'Shared',
                    value: formatNumber(summary.repostedPostsCount),
                    icon: Icons.repeat_rounded,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '${formatNumber(summary.totalViews)} views • ${formatNumber(summary.totalReactions)} reactions • ${formatNumber(summary.totalComments)} comments • ${formatNumber(summary.totalShares)} shares',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.getTextSecondary(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProfileMetricCard(
    BuildContext context, {
    required String label,
    required String value,
    required IconData icon,
  }) {
    final cardWidth = (MediaQuery.sizeOf(context).width - 58) / 2;

    return Container(
      width: cardWidth,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.getBackground(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.primary),
          const SizedBox(height: 16),
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: AppColors.getTextSecondary(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileBadgesSection(BuildContext context) {
    final badges = _profileDepth?.badges ?? const <ProfileBadge>[];
    final isFoundingMember = _userProfile?.profile?.hasBadge ?? false;
    if (badges.isEmpty && !isFoundingMember) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Achievements',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              if (isFoundingMember) _buildFoundingMemberBadge(),
              ...badges.map((badge) => _buildBadgeChip(context, badge)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFoundingMemberBadge() {
    return Semantics(
      label: 'Founding 500 badge, member since 2026',
      image: true,
      child: Image.asset(
        FoundingMemberBadge.assetPath,
        key: const ValueKey('founding-member-badge'),
        width: 140,
        cacheWidth: 420,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      ),
    );
  }

  Widget _buildBadgeChip(BuildContext context, ProfileBadge badge) {
    final accent = _badgeAccentColor(badge.tone);
    final background = _badgeBackgroundColor(badge.tone, context);

    return Container(
      constraints: const BoxConstraints(minWidth: 150, maxWidth: 220),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(_badgeIcon(badge.iconKey), color: accent, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  badge.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.getTextPrimary(context),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  badge.description,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    color: AppColors.getTextSecondary(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPinnedHighlightsSection(BuildContext context) {
    final summary = _profileDepth;
    if (summary == null) {
      return const SizedBox.shrink();
    }

    if (summary.pinnedPosts.isEmpty) {
      if (!_isOwnProfile) {
        return const SizedBox.shrink();
      }

      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.getCardSurface(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.getDivider(context)),
          ),
          child: Row(
            children: [
              const Icon(Icons.push_pin_outlined, color: AppColors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Pin up to 3 posts from your feed to feature them on your profile.',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.getTextSecondary(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pinned highlights',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 190,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: summary.pinnedPosts.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                return _buildPinnedHighlightCard(
                  context,
                  summary.pinnedPosts[index],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPinnedHighlightCard(BuildContext context, Post post) {
    final title =
        post.title.trim().isNotEmpty
            ? post.title.trim()
            : post.content.trim().isNotEmpty
            ? post.content.trim()
            : 'Pinned post';
    final snippet =
        post.content.trim().isNotEmpty
            ? post.content.trim()
            : 'Open this post to view the full highlight.';
    final currentUserIsVerified =
        Provider.of<UserProvider>(context, listen: false).user.isVerified;

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder:
                (_) => PostDetailPage(
                  postId: post.id,
                  isVerified: currentUserIsVerified,
                  showReportedIndicator: true,
                ),
          ),
        );
      },
      child: Container(
        width: 248,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.getCardSurface(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.getDivider(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.push_pin_rounded,
                        size: 14,
                        color: AppColors.primary,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'Pinned',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Text(
                  _formatPostTimestamp(post.publishedAt),
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.getTextHint(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Text(
                snippet,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: AppColors.getTextSecondary(context),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${formatNumber(post.viewCount)} views • ${formatNumber(post.shareCount)} shares${post.images.isNotEmpty ? ' • ${post.images.length} media' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.getTextSecondary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _badgeAccentColor(String tone) {
    switch (tone) {
      case 'amber':
        return const Color(0xFFB7791F);
      case 'blue':
        return const Color(0xFF2B6CB0);
      case 'violet':
        return const Color(0xFF6B46C1);
      case 'rose':
        return const Color(0xFFBE185D);
      case 'green':
        return const Color(0xFF2F855A);
      case 'teal':
        return const Color(0xFF0F766E);
      default:
        return const Color(0xFF4B5563);
    }
  }

  Color _badgeBackgroundColor(String tone, BuildContext context) {
    final accent = _badgeAccentColor(tone);
    final opacity =
        Theme.of(context).brightness == Brightness.dark ? 0.18 : 0.1;
    return accent.withValues(alpha: opacity);
  }

  IconData _badgeIcon(String iconKey) {
    switch (iconKey) {
      case 'push_pin':
        return Icons.push_pin_rounded;
      case 'perm_media':
        return Icons.perm_media_outlined;
      case 'auto_stories':
        return Icons.auto_stories_outlined;
      case 'favorite':
        return Icons.favorite_rounded;
      case 'visibility':
        return Icons.visibility_rounded;
      case 'repeat':
        return Icons.repeat_rounded;
      case 'rocket_launch':
        return Icons.rocket_launch_outlined;
      default:
        return Icons.workspace_premium_outlined;
    }
  }

  Widget buildSectionHeader(String title, VoidCallback onAdd) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          if (_isOwnProfile)
            IconButton(icon: const Icon(Icons.add), onPressed: onAdd),
        ],
      ),
    );
  }

  void _openMessengerChat(BuildContext context, String userId) async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final Uri deepLink = Uri(
      scheme: 'veryfyd-messenger',
      host: 'open-chat',
      queryParameters: {
        'userId': userId,
        'currentUserId': userProvider.user.id,
      },
    );

    try {
      // Attempt to launch the messenger app directly
      await launchUrl(deepLink, mode: LaunchMode.externalApplication);
    } catch (e) {
      // Show user-friendly error message
      if (mounted) {
        scaffoldMessenger.showSnackBar(
          const SnackBar(
            content: Text('Messenger app is not available on this device.'),
          ),
        );
      }
    }
  }

  Widget _buildCardForSchool(
    BuildContext context,
    String fileId,
    String title,
    String subtitle,
    UserEducationBackground education,
  ) {
    void onEditTap() async {
      final updated = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => UpdateEducationPage(existingEducation: education),
        ),
      );

      // Optionally: refresh UI after returning from edit page
      if (updated == true && context.mounted) {
        setState(() {
          _userProfile = Provider.of<UserProvider>(context, listen: false).user;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Education updated!',
              style: TextStyle(color: AppColors.snackBarTextOnYellow),
            ),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    }

    if (fileId.isEmpty) {
      return Card(
        surfaceTintColor: AppColors.getCardSurface(context),
        color: AppColors.getCardSurface(context),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: ListTile(
          leading: Image.asset(
            'assets/images/no-school-logo.png',
            width: 40,
            height: 40,
          ),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing:
              _isOwnProfile
                  ? IconButton(
                    icon: const Icon(Icons.edit),
                    onPressed: onEditTap,
                  )
                  : null,
        ),
      );
    }

    return FutureBuilder(
      future: _educationImageFutures.putIfAbsent(
        fileId,
        () => _imageRepository.getImageFileUrl(
          'user',
          fileId,
          width: ImageRepository.thumbnailImageWidth,
        ),
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox();
        }

        final imageUrl =
            snapshot.data?.imageUrl ?? 'assets/images/no-work-logo.png';

        return Card(
          surfaceTintColor: AppColors.getCardSurface(context),
          color: AppColors.getCardSurface(context),
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: ListTile(
            leading: CachedNetworkImage(
              imageUrl: imageUrl,
              cacheKey: stableImageCacheKey(imageUrl),
              width: 40,
              height: 40,
              memCacheWidth: 80,
              errorWidget:
                  (_, __, ___) => const SizedBox(width: 40, height: 40),
            ),
            title: Text(title),
            subtitle: Text(subtitle),
            trailing:
                _isOwnProfile
                    ? IconButton(
                      icon: const Icon(Icons.edit),
                      onPressed: onEditTap,
                    )
                    : null,
          ),
        );
      },
    );
  }

  Widget _buildCardForWork(
    BuildContext context,
    String fileId,
    String title,
    String subtitle,
    UserWorkplace workplace,
  ) {
    void onEditTap() async {
      final updated = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => UpdateWorkplacePage(workplace: workplace),
        ),
      );

      // Optionally: refresh UI after returning from edit page
      if (updated == true && context.mounted) {
        setState(() {
          _userProfile = Provider.of<UserProvider>(context, listen: false).user;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Workplace updated!',
              style: TextStyle(color: AppColors.snackBarTextOnYellow),
            ),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    }

    if (fileId.isEmpty) {
      return Card(
        surfaceTintColor: AppColors.getCardSurface(context),
        color: AppColors.getCardSurface(context),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: ListTile(
          leading: Image.asset(
            'assets/images/no-work-logo.png',
            width: 40,
            height: 40,
          ),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing:
              _isOwnProfile
                  ? IconButton(
                    icon: const Icon(Icons.edit),
                    onPressed: onEditTap,
                  )
                  : null,
        ),
      );
    }

    return FutureBuilder(
      future: _workImageFutures.putIfAbsent(
        fileId,
        () => _imageRepository.getImageFileUrl(
          'user',
          fileId,
          width: ImageRepository.thumbnailImageWidth,
        ),
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox();
        }

        final imageUrl =
            snapshot.data?.imageUrl ?? 'assets/images/no-work-logo.png';

        return Card(
          surfaceTintColor: AppColors.getCardSurface(context),
          color: AppColors.getCardSurface(context),
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: ListTile(
            leading: CachedNetworkImage(
              imageUrl: imageUrl,
              cacheKey: stableImageCacheKey(imageUrl),
              width: 40,
              height: 40,
              memCacheWidth: 80,
              errorWidget:
                  (_, __, ___) => Image.asset(
                    'assets/images/no-work-logo.png',
                    width: 40,
                    height: 40,
                  ),
            ),
            title: Text(title),
            subtitle: Text(subtitle),
            trailing:
                _isOwnProfile
                    ? IconButton(
                      icon: const Icon(Icons.edit),
                      onPressed: onEditTap,
                    )
                    : null,
          ),
        );
      },
    );
  }

  Future<File?> pickImage() async {
    return CustomMediaPickerService.pickSingleImage(context);
  }

  void pickAndUpload() async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final image = await pickImage();
    if (image != null) {
      try {
        await userProvider.updateUserProfilePicture(image);
        await _loadUserProfile();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Profile picture updated',
                style: TextStyle(color: AppColors.snackBarTextOnYellow),
              ),
              backgroundColor: AppColors.primary,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Failed to upload image',
                style: TextStyle(color: AppColors.snackBarTextOnYellow),
              ),
              backgroundColor: AppColors.primary,
            ),
          );
        }
      }
    }
  }
}

class InfoItem extends StatelessWidget {
  final String label;
  final String value;

  const InfoItem({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: AppColors.getTextHint(context),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
        ],
      ),
    );
  }
}

String formatNumber(int number) {
  if (number >= 1000000) {
    return '${(number / 1000000).toStringAsFixed(1)}M';
  } else if (number >= 1000) {
    return '${(number / 1000).toStringAsFixed(1)}K';
  } else {
    return number.toString();
  }
}

class _SliverTabBarDelegate extends SliverPersistentHeaderDelegate {
  final TabBar tabBar;

  _SliverTabBarDelegate(this.tabBar);

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(
      color: AppColors.getSurface(context), // Theme-aware surface color
      child: tabBar,
    );
  }

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  bool shouldRebuild(_SliverTabBarDelegate oldDelegate) => false;
}
