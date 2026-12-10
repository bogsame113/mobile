import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'dart:math' as math;

import 'package:veryfyd/core/utils/pulse_animation.dart';
import 'package:veryfyd/features/announcement/services/announcement_coordinator.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/core/config/runtime_flags.dart';
import 'package:veryfyd/core/services/connection_request_stream_service.dart';
import 'package:veryfyd/core/services/notification_stream_service.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/media/feed_video_aspect_cache.dart';
import 'package:veryfyd/shared/media/feed_video_controller_cache.dart';
import 'package:veryfyd/shared/media/repositories/multimedia_repository.dart';
import 'package:veryfyd/shared/media/video_init_gate.dart';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:veryfyd/shared/widgets/sidenav_drawer.dart';
import 'package:veryfyd/shared/widgets/top_bar.dart';
import 'package:veryfyd/shared/widgets/skeleton/skeleton_post_card.dart';
import 'package:veryfyd/shared/widgets/empty_state_widget.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';
import '../../../core/api/api_client.dart';
import '../../../core/constants/colors.dart';
import '../../../core/services/screen_frame_tag.dart';
import '../../../core/services/screen_open_trace.dart';
import '../../../core/utils/push_notification_banner.dart';
import '../../post/bloc/post_bloc.dart';
import '../../post/bloc/post_event.dart' as post_events;
import '../../post/bloc/post_state.dart';
import '../../post/bloc/post_creation_bloc.dart';
import '../../post/bloc/post_creation_progress.dart';
import '../../post/bloc/post_creation_state.dart';
import '../../post/widgets/spinning_gear.dart';
import '../../post/pages/create_post_page.dart';
import '../../post/pages/post_detail.dart';
import '../utils/feed_header_visibility.dart';
import '../widgets/bottom_bar.dart';
import '../../post/widgets/post_card.dart';
import '../../post/repositories/post_repository.dart';
import '../../post/models/post_model.dart';
import '../../profile/repositories/profile_repository.dart';
import '../../notification/bloc/notification_bloc.dart';
import '../../notification/bloc/notification_event.dart' as notification_events;
import '../../notification/bloc/notification_state.dart';
import '../../notification/models/notification_model.dart';
import '../../notification/pages/notifications_page.dart';
import '../../notification/repositories/notification_repository.dart';
import '../../notification/utils/notification_presentation_helper.dart';
import '../../../shared/widgets/network_error_widget.dart';
import '../../auth/utils/auth_capability_helper.dart';
import '../../group/models/group_model.dart';
import '../../group/repositories/group_repository.dart';
import '../../../shared/image/widgets/app_image.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';

/// How the feed opens, for the `screen_open` trace: `warm` when posts are
/// already loaded as the page is created (a page made again over the same
/// feed), `cold` when it has to wait for them.
@visibleForTesting
String feedOpenStart(PostState state) =>
    state is PostLoadedState && state.posts.isNotEmpty ? 'warm' : 'cold';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with TickerProviderStateMixin {
  /// Screen created → first post painted (spec 5.1 `screen_open`). Made in
  /// initState: it reads the bloc to tell a warm open from a cold one.
  late final ScreenOpenTrace _openTrace;
  late TabController _tabController;
  final ProfileRepository _profileRepository = ProfileRepository();
  final GroupRepository _groupRepository = GroupRepository();
  final ImageRepository _imageRepository = ImageRepository();
  final MultimediaRepository _multimediaRepository = MultimediaRepository();
  late final ConnectionRequestStreamService _connectionStreamService;
  late final NotificationStreamService _notificationStreamService;
  late final NotificationRepository _notificationRepository;

  bool _isVisible = true;
  // Bumped when the header, the scroll-to-top arrow or the drawer flag change.
  // Only the chrome around the feed listens, so a scroll that hides the header
  // no longer rebuilds the whole page and every visible post card with it.
  final ValueNotifier<int> _chromeRevision = ValueNotifier<int>(0);
  bool _isFeedScrolling = false;
  bool? _pendingHeaderVisibility;
  double _lastScrollPosition = 0;
  StreamSubscription<int>? _countStreamSubscription;
  StreamSubscription<Map<String, dynamic>>? _notificationStreamSubscription;
  late ScrollController _scrollController;
  bool _isVerified = false;
  bool _canPostByVerification = false;
  NotificationItem? _inAppNotification;
  bool _isInAppNotificationVisible = false;
  bool _isFetchingInAppNotificationFallback = false;
  Timer? _inAppNotificationDismissTimer;
  int _inAppNotificationVersion = 0;
  final Map<String, String?> _actorAvatarCache = {};
  double _createButtonSpinTurns = 0.0;
  late final AnimationController _collapsedBellHeartbeatController;
  late final AnimationController _scrollToTopArrowController;
  bool _isEndDrawerOpen = false;
  bool _showScrollToTopArrow = false;
  String? _activeHashtag;

  // Throttling for scroll performance
  DateTime? _lastScrollUpdate;
  static const _scrollThrottleDuration = Duration(milliseconds: 50);
  static const double _scrollToTopRevealOffset = 280;
  static const Color _scrollToTopAccent = Color(0xFFF6CF4A);

  // Tab-specific state management
  int _currentTabIndex =
      0; // Feed of the current tab: 0=Recent, 1=Connections, 2=Popular, 3=Community

  /// The feeds shown as tabs, in order: Recent, Popular, Community. The
  /// Connections feed (1) was removed (#2511), so feed ids skip 1.
  static const List<int> _visibleTabs = <int>[0, 2, 3];

  /// The feed (0..3) of the selected tab, whatever its position in the bar.
  int get _selectedFeed {
    final index = _tabController.index;
    if (index < 0 || index >= _visibleTabs.length) return _visibleTabs.first;
    return _visibleTabs[index];
  }

  Timer? _tabSwitchDebounce; // Debounce rapid tab switches
  Post? _pendingCreatedPostForRecent;
  bool _awaitingRecentLoadForCreatedPost = false;
  int? _prefetchTriggeredForPostCount;
  static const int _feedPrefetchRemainingItemsThreshold = 3;
  static const int _mediaWarmupAheadPosts = 4;
  bool _creationHadVideoStep = false;
  static const int _maxPrefetchedMediaEntries = 120;
  final LinkedHashSet<String> _prefetchedMediaKeys = LinkedHashSet<String>();
  final Set<String> _mediaPrefetchInFlightKeys = <String>{};

  /// Videos of the posts around the one being read. A video whose post has
  /// been scrolled past is dropped from the queue instead of being saved.
  Set<String> _wantedWarmupVideoIds = <String>{};
  List<Post>? _pendingWarmupPosts;
  int _pendingWarmupAnchor = 0;
  bool _mediaWarmupScheduled = false;

  @override
  void initState() {
    super.initState();
    _openTrace = ScreenOpenTrace(
      'feed',
      start: feedOpenStart(context.read<PostBloc>().state),
    );
    _connectionStreamService = GetIt.instance<ConnectionRequestStreamService>();
    _notificationStreamService = GetIt.instance<NotificationStreamService>();
    _notificationRepository = GetIt.instance<NotificationRepository>();
    _tabController = TabController(length: _visibleTabs.length, vsync: this);
    _collapsedBellHeartbeatController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _scrollToTopArrowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _tabController.addListener(_onTabChanged);
    _loadUserProfile();

    // Load posts when page initializes
    _loadPosts();

    // Start monitoring connection requests using singleton service
    _startConnectionRequestStream();
    // The reaction catalog is not preloaded here: each post card asks for it
    // through ReactionBloc.LoadNewAvailableReactionsEvent, which is cached and
    // shared. A second, uncached catalog request on feed open was redundant.
    _scrollController = ScrollController()..addListener(_onScroll);
  }

  void _loadPosts() {
    _prefetchTriggeredForPostCount = null;
    _setActiveHashtag(null);
    final postBloc = context.read<PostBloc>();
    final currentState = postBloc.state;

    // Show loading skeleton only if no valid data exists
    final showLoading =
        currentState is! PostLoadedState || currentState.posts.isEmpty;

    postBloc.add(
      post_events.LoadPostsEvent(
        showLoading: showLoading,
        reset: true,
        isVerified: _isVerified,
        page: null,
      ),
    );
  }

  void _loadPopularPosts() {
    _prefetchTriggeredForPostCount = null;
    _setActiveHashtag(null);
    final postBloc = context.read<PostBloc>();

    postBloc.add(
      const post_events.LoadPopularPostsEvent(showLoading: true, reset: true),
    );
  }

  void _loadCommunityPosts() {
    _prefetchTriggeredForPostCount = null;
    _setActiveHashtag(null);
    final postBloc = context.read<PostBloc>();

    postBloc.add(
      const post_events.LoadCommunityPostsEvent(showLoading: true, reset: true),
    );
  }

  void _onTabChanged() {
    if (!_tabController.indexIsChanging) return;

    // Debounce rapid tab switches to prevent race conditions
    _tabSwitchDebounce?.cancel();
    _tabSwitchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) return;

      final selectedIndex = _selectedFeed;
      _currentTabIndex = selectedIndex;

      // Reset pagination when switching tabs
      context.read<PostBloc>().resetPagination();

      bool showLoading;
      if (selectedIndex == 0) {
        final postBloc = context.read<PostBloc>();
        final currentState = postBloc.state;
        showLoading =
            currentState is! PostLoadedState || currentState.posts.isEmpty;
      } else {
        showLoading = true;
      }

      _refreshCurrentTab(showLoading: showLoading, hashtag: '');
    });
  }

  void _setActiveHashtag(String? hashtag) {
    final normalized = hashtag?.trim();
    _activeHashtag =
        (normalized == null || normalized.isEmpty) ? null : normalized;
  }

  void _refreshCurrentTab({bool showLoading = false, String? hashtag}) {
    _prefetchTriggeredForPostCount = null;
    if (hashtag != null) {
      _setActiveHashtag(hashtag);
    }

    final hashtagToUse = _activeHashtag;
    final selectedIndex = _selectedFeed;

    switch (selectedIndex) {
      case 0: // Recent tab
        context.read<PostBloc>().add(
          post_events.LoadPostsEvent(
            showLoading: showLoading,
            reset: true,
            isVerified: _isVerified,
            page: null,
            hashtag: hashtagToUse,
          ),
        );
        break;
      case 2: // Popular tab
        context.read<PostBloc>().add(
          post_events.LoadPopularPostsEvent(
            showLoading: showLoading,
            reset: true,
            hashtag: hashtagToUse,
          ),
        );
        break;
      case 3: // Community tab
        context.read<PostBloc>().add(
          post_events.LoadCommunityPostsEvent(
            showLoading: showLoading,
            reset: true,
            hashtag: hashtagToUse,
          ),
        );
        break;
    }
  }

  Future<void> _onRefresh() async {
    // Only clear cache on explicit user refresh (pull-to-refresh)
    PostRepository.clearCache();

    // CRITICAL FIX: Also reload user profile to update verification status during refresh
    await _loadUserProfile();

    // Trigger posts reload based on current tab
    if (!mounted) return;

    _refreshCurrentTab(showLoading: false, hashtag: '');

    // Wait for the posts to be loaded
    await Future.delayed(const Duration(milliseconds: 500));
  }

  Future<void> _loadUserProfile() async {
    try {
      final userProfile = await _profileRepository.getFullProfile();
      if (userProfile != null) {
        if (mounted) {
          setState(() {
            _isVerified = userProfile.isVerified;
            _canPostByVerification = userProfile.canCreatePostsByVerification;
          });
          Provider.of<UserProvider>(
            context,
            listen: false,
          ).setUser(userProfile);
        }
      }
    } catch (e) {
      // Don't change verification status on error - keep previous state
    }
  }

  Future<void> _navigateToCreatePost() async {
    if (!AuthCapabilityHelper.hasAccess(
      context,
      (capabilities) => capabilities.canCreatePosts,
    )) {
      AuthCapabilityHelper.showLevelRestrictionDialog(
        context,
        message: 'Your account does not currently allow creating posts.',
      );
      return;
    }

    try {
      // Navigate to the create post page and wait for a result
      final result = await Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const CreatePostPage()),
      );

      if (!mounted) return;

      if (result == CreatePostPage.startedResult) {
        PushNotificationBanner.show(
          messenger: ScaffoldMessenger.maybeOf(context),
          message: 'Uploading in progress…',
          position: PushNotificationBannerPosition.bottom,
        );
      }

      // Legacy fallback: support routes returning `true` for successful creation.
      if (result == true) {
        context.read<PostBloc>().add(
          post_events.LoadPostsEvent(
            showLoading: false,
            reset: true,
            isVerified: _isVerified,
            page: null,
          ),
        );
        _scrollToTop();
      }
    } catch (e) {
      // Error during navigation - silently handle
    }
  }

  Future<void> _startConnectionRequestStream() async {
    // Start the singleton stream service (idempotent - safe to call multiple times)
    await _connectionStreamService.startStream();

    // Listen to count updates from the service
    _countStreamSubscription = _connectionStreamService.countStream.listen(
      (count) {
        // Connection request count is still tracked for the sidebar
      },
      onError: (error) {
        // Silently handle errors - connection stream service manages reconnection
      },
    );
  }

  // ignore: unused_element
  void _listenNotificationStream() {
    // Fetch initial unread count
    context.read<NotificationBloc>().add(
      const notification_events.RefreshUnreadCountEvent(),
    );

    // Listen for new notification events and refresh unread count
    _notificationStreamSubscription = _notificationStreamService
        .notificationStream
        .listen(
          (data) {
            if (mounted) {
              context.read<NotificationBloc>().add(
                const notification_events.RefreshUnreadCountEvent(),
              );
              unawaited(_handleIncomingNotification(data));
            }
          },
          onError: (error) {
            // Silently handle - stream service manages reconnection
          },
        );
  }

  Future<void> _handleIncomingNotification(
    Map<String, dynamic> eventData,
  ) async {
    final notification = _parseNotificationFromEvent(eventData);
    if (notification != null) {
      final enrichedNotification = await _resolveBannerNotification(
        notification,
      );
      final withActorDetails = await _resolveActorDetails(enrichedNotification);
      _showInAppNotification(withActorDetails);
      return;
    }

    if (_isFetchingInAppNotificationFallback) return;
    _isFetchingInAppNotificationFallback = true;

    try {
      final latest = await _fetchLatestNotification();
      if (latest != null) {
        final withActorDetails = await _resolveActorDetails(latest);
        _showInAppNotification(withActorDetails);
      }
    } finally {
      _isFetchingInAppNotificationFallback = false;
    }
  }

  NotificationItem? _parseNotificationFromEvent(
    Map<String, dynamic> eventData,
  ) {
    final candidates = <Map<String, dynamic>?>[
      _asMap(eventData['notification']),
      _asMap(eventData['data']),
      _asMap(eventData['payload']),
      _asMap(eventData['item']),
      _asMap(eventData),
    ];

    for (final candidate in candidates) {
      if (candidate == null || !_looksLikeNotificationPayload(candidate)) {
        continue;
      }

      try {
        return NotificationItem.fromJson(candidate);
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return null;

      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  bool _looksLikeNotificationPayload(Map<String, dynamic> payload) {
    if (payload.containsKey('actor') ||
        payload.containsKey('displayText') ||
        payload.containsKey('message')) {
      return true;
    }

    if (payload.containsKey('content') && payload.containsKey('id')) {
      return true;
    }

    return payload.containsKey('id') && payload.containsKey('type');
  }

  Future<List<NotificationItem>> _fetchRecentNotifications() async {
    try {
      final response = await _notificationRepository.getNotifications(
        page: 1,
        pageSize: 20,
      );
      return response.items;
    } catch (_) {
      return const [];
    }
  }

  Future<NotificationItem?> _fetchLatestNotification() async {
    final recent = await _fetchRecentNotifications();
    if (recent.isEmpty) return null;
    return recent.first;
  }

  bool _isUnknownActorName(String name) {
    final normalized = name.trim().toLowerCase();
    return normalized.isEmpty ||
        normalized == 'unknown user' ||
        normalized == 'unknown';
  }

  bool _needsBannerEnrichment(NotificationItem notification) {
    if (_isUnknownActorName(notification.actor.fullName)) return true;

    final displayText = notification.displayText.trim();
    final message = notification.message.trim();
    return displayText.isEmpty && message.isEmpty;
  }

  Future<NotificationItem> _resolveBannerNotification(
    NotificationItem incoming,
  ) async {
    if (!_needsBannerEnrichment(incoming)) return incoming;

    final recent = await _fetchRecentNotifications();
    if (recent.isEmpty) return incoming;

    final incomingId = incoming.id.trim();
    if (incomingId.isNotEmpty) {
      for (final item in recent) {
        if (item.id.trim() == incomingId) {
          return item;
        }
      }
    }

    return recent.first;
  }

  bool _hasActorAvatar(NotificationItem notification) {
    final avatar = notification.actor.profilePictureUrl?.trim() ?? '';
    return avatar.isNotEmpty && avatar.toLowerCase() != 'null';
  }

  String _normalizedAvatarOrEmpty(String? value) {
    return ImageRepository.sanitizeImageReference(value);
  }

  String _normalizedNameOrFallback(String? value, {String fallback = ''}) {
    final normalized = value?.trim() ?? '';
    if (normalized.isEmpty || normalized.toLowerCase() == 'null') {
      return fallback;
    }
    return normalized;
  }

  NotificationItem _copyNotificationActor(
    NotificationItem source, {
    required String fullName,
    required String? profilePictureUrl,
  }) {
    return NotificationItem(
      id: source.id,
      type: source.type,
      message: source.message,
      isRead: source.isRead,
      createdAt: source.createdAt,
      relativeTime: source.relativeTime,
      actor: NotificationActor(
        id: source.actor.id,
        fullName: fullName,
        profilePictureUrl: profilePictureUrl,
      ),
      content: source.content,
      reaction: source.reaction,
      actorCount: source.actorCount,
      displayText: source.displayText,
    );
  }

  Future<NotificationItem> _resolveActorDetails(
    NotificationItem notification,
  ) async {
    final actorId = notification.actor.id.trim();
    if (_hasActorAvatar(notification)) return notification;
    if (actorId.isEmpty) return notification;

    final cachedAvatar = _actorAvatarCache[actorId];
    if (cachedAvatar != null && cachedAvatar.isNotEmpty) {
      return _copyNotificationActor(
        notification,
        fullName: notification.actor.fullName,
        profilePictureUrl: cachedAvatar,
      );
    }

    try {
      final actorProfile = await _profileRepository.getUserById(actorId);
      final fetchedAvatar = _normalizedAvatarOrEmpty(
        actorProfile?.profile?.profilePic,
      );
      final fetchedName = _normalizedNameOrFallback(
        '${actorProfile?.firstName ?? ''} ${actorProfile?.lastName ?? ''}'
            .trim(),
        fallback: notification.actor.fullName,
      );

      _actorAvatarCache[actorId] = fetchedAvatar;

      if (fetchedAvatar.isEmpty && fetchedName == notification.actor.fullName) {
        return notification;
      }

      return _copyNotificationActor(
        notification,
        fullName: fetchedName,
        profilePictureUrl: fetchedAvatar.isEmpty ? null : fetchedAvatar,
      );
    } catch (_) {
      return notification;
    }
  }

  void _showInAppNotification(NotificationItem notification) {
    if (!mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;

    final currentId = _inAppNotification?.id.trim();
    final incomingId = notification.id.trim();
    if (_isInAppNotificationVisible &&
        incomingId.isNotEmpty &&
        currentId == incomingId) {
      _scheduleInAppNotificationDismiss();
      return;
    }

    _inAppNotificationDismissTimer?.cancel();
    setState(() {
      _inAppNotification = notification;
      _isInAppNotificationVisible = true;
      _inAppNotificationVersion++;
    });
    _scheduleInAppNotificationDismiss();
  }

  void _scheduleInAppNotificationDismiss() {
    _inAppNotificationDismissTimer?.cancel();
    _inAppNotificationDismissTimer = Timer(
      const Duration(seconds: 5),
      _hideInAppNotification,
    );
  }

  void _hideInAppNotification() {
    if (!mounted || _inAppNotification == null) return;

    setState(() {
      _isInAppNotificationVisible = false;
    });

    Future.delayed(const Duration(milliseconds: 260), () {
      if (!mounted || _isInAppNotificationVisible) return;
      setState(() {
        _inAppNotification = null;
      });
    });
  }

  Future<void> _onInAppNotificationTap(NotificationItem notification) async {
    _hideInAppNotification();

    if (!notification.isRead && notification.id.trim().isNotEmpty) {
      context.read<NotificationBloc>().add(
        notification_events.MarkNotificationReadEvent(notification.id),
      );
    }

    final postId = _extractPostId(notification);
    if (postId != null && postId.isNotEmpty) {
      await _openPostDetails(postId);
      return;
    }

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/notifications'),
        builder: (_) => const NotificationsPage(),
      ),
    );
  }

  String? _extractPostId(NotificationItem notification) {
    final content = notification.content;
    if (content == null) return null;

    final contentId = content.id.trim();
    if (contentId.isEmpty) return null;

    final contentType = content.type.toLowerCase().trim();
    final notificationType = notification.type.toLowerCase().trim();

    if (contentType.contains('post')) return contentId;
    if (notificationType.contains('post') && !contentType.contains('comment')) {
      return contentId;
    }
    return null;
  }

  Future<void> _openPostDetails(String postId) async {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty || !mounted) return;

    try {
      final postRepository = PostRepository(apiClient: ApiClient.shared());
      await postRepository.getPostById(normalizedPostId);
    } catch (_) {
      if (!mounted) return;
      PushNotificationBanner.show(
        messenger: ScaffoldMessenger.maybeOf(context),
        message: 'Post is unavailable',
      );
      return;
    }

    if (!mounted) return;
    final isVerified = context.read<UserProvider>().user.isVerified;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => PostDetailPage(
              postId: normalizedPostId,
              isVerified: isVerified,
            ),
      ),
    );
  }

  String _extractActorNameFromText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '';

    final actionWordIndex =
        RegExp(
          r'\b(reacted|liked|commented|shared|mentioned|replied|tagged|sent)\b',
          caseSensitive: false,
        ).firstMatch(trimmed)?.start;

    if (actionWordIndex == null || actionWordIndex <= 0) return '';
    return trimmed.substring(0, actionWordIndex).trim();
  }

  String _notificationActorName(NotificationItem notification) {
    final actorName = notification.actor.fullName.trim();
    if (!_isUnknownActorName(actorName)) {
      return actorName;
    }

    final fromDisplay = _extractActorNameFromText(notification.displayText);
    if (fromDisplay.isNotEmpty) return fromDisplay;

    final fromMessage = _extractActorNameFromText(notification.message);
    if (fromMessage.isNotEmpty) return fromMessage;

    return 'Someone';
  }

  String _notificationSecondaryText(NotificationItem notification) {
    final notificationType = notification.type.toLowerCase().trim();
    final text =
        '${notification.message} ${notification.displayText}'.toLowerCase();

    final isReaction =
        notificationType.contains('react') ||
        notificationType.contains('like') ||
        notificationType.contains('reaction') ||
        notification.reaction != null ||
        text.contains('reacted') ||
        text.contains('liked');

    if (isReaction) {
      return NotificationPresentationHelper.buildReactionActionText(
        notification,
        postTarget: 'your post',
        commentTarget: 'your comment',
        defaultTarget: 'your content',
      );
    }

    final relativeTime = notification.relativeTime.trim();
    if (relativeTime.isNotEmpty) return relativeTime;
    return 'Just now';
  }

  Widget _buildInAppAvatar(String? profilePic) {
    final normalizedProfilePic = ImageRepository.sanitizeImageReference(
      profilePic,
    );
    if (normalizedProfilePic.isEmpty) {
      return _buildInAppDefaultAvatar();
    }

    return CircularProfilePicture(
      imageUrl: normalizedProfilePic,
      radius: 23,
      useAppImage: true,
      containerName: 'user',
      backgroundColor: const Color(0xFF2A2D33),
      iconColor: Colors.white70,
      fallbackChild: const Icon(Icons.person, size: 22, color: Colors.white70),
    );
  }

  Widget _buildInAppNotificationBanner(NotificationItem notification) {
    final profilePic = notification.actor.profilePictureUrl?.trim();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _onInAppNotificationTap(notification),
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          decoration: BoxDecoration(
            color: const Color(0xFF17181C),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.08),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.42),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildInAppAvatar(profilePic),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _notificationActorName(notification),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _notificationSecondaryText(notification),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.white.withValues(alpha: 0.7),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInAppDefaultAvatar() {
    return CircleAvatar(
      radius: 23,
      backgroundColor: Colors.white.withValues(alpha: 0.12),
      child: const Icon(Icons.person, color: Colors.white70, size: 24),
    );
  }

  Widget _buildCollapsedFeedsBadge() {
    final activeTabLabel = _activeCollapsedTabLabel();
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final badgeBackground =
        isDarkMode
            ? Colors.white.withValues(alpha: 0.1)
            : Colors.black.withValues(alpha: 0.1);
    final badgeBorder =
        isDarkMode
            ? Colors.white.withValues(alpha: 0.18)
            : Colors.black.withValues(alpha: 0.1);

    return IgnorePointer(
      ignoring: _isVisible,
      child: AnimatedSlide(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        offset: _isVisible ? const Offset(0, -0.5) : Offset.zero,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          scale: _isVisible ? 0.94 : 1.0,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 220),
            opacity: _isVisible ? 0 : 1,
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(horizontal: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: badgeBackground,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: badgeBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: SizedBox(
                height: 30,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset(AppColors.logoPath, width: 20, height: 20),
                        const SizedBox(width: 8),
                        Text(
                          activeTabLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.1,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: _buildCollapsedTopBellButton(
                        iconColor: Colors.white,
                        badgeBorderColor: badgeBackground,
                        isDarkMode: isDarkMode,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _activeCollapsedTabLabel() {
    const tabLabels = <String>[
      'Recent',
      'Connections',
      'Popular',
      'Communities',
    ];
    if (_currentTabIndex >= 0 && _currentTabIndex < tabLabels.length) {
      return tabLabels[_currentTabIndex];
    }
    return 'Feeds';
  }

  Widget _buildCollapsedTopBellButton({
    required Color iconColor,
    required Color badgeBorderColor,
    required bool isDarkMode,
  }) {
    return GestureDetector(
      key: const ValueKey('home_collapsed_notifications_button'),
      onTap: _openNotificationsPage,
      child: ValueListenableBuilder<int>(
       valueListenable: AnnouncementCoordinator.shared.unseen,
       builder: (context, unseenAnnouncements, _) => BlocBuilder<NotificationBloc, NotificationState>(
        builder: (context, state) {
          int unreadCount = 0;
          if (state is NotificationLoadedState) {
            unreadCount = state.unreadCount;
          }
          // announcements the admin published that the person has not yet seen in the bell count too
          unreadCount += unseenAnnouncements;
          final hasUnread = unreadCount > 0;
          _collapsedBellHeartbeatController.pulseWhileAfterFrame(
            hasUnread,
            isMounted: () => mounted,
          );

          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: 36,
                height: 36,
                child:
                    hasUnread
                        ? AnimatedBuilder(
                          animation: _collapsedBellHeartbeatController,
                          builder: (context, _) {
                            final t = Curves.easeInOut.transform(
                              _collapsedBellHeartbeatController.value,
                            );
                            final bellShakeWave = math.sin(
                              _collapsedBellHeartbeatController.value *
                                  math.pi *
                                  6,
                            );
                            final bellAngle =
                                (math.pi / 180) * (5.0 * bellShakeWave);
                            final bellLift = -0.7 * t;

                            return Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.center,
                              children: [
                                ...List<Widget>.generate(2, (index) {
                                  final size = 30.0 - (index * 3.4) + (2.1 * t);
                                  final ringAlpha = (0.46 -
                                          (index * 0.13) +
                                          (0.2 * t))
                                      .clamp(0.08, 1.0);
                                  return Container(
                                    width: size,
                                    height: size,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: AppColors.errorColor(
                                          context,
                                        ).withValues(alpha: ringAlpha),
                                        width: 1.1,
                                      ),
                                    ),
                                  );
                                }),
                                Transform.translate(
                                  offset: Offset(0, bellLift),
                                  child: Transform.rotate(
                                    angle: bellAngle,
                                    child: Icon(
                                      Icons.notifications_outlined,
                                      color: iconColor,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        )
                        : Icon(
                          Icons.notifications_outlined,
                          color: iconColor,
                          size: 20,
                        ),
              ),
              if (hasUnread)
                Positioned(
                  top: -1,
                  right: -2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 18,
                      minHeight: 14,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.errorColor(context),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: badgeBorderColor,
                        width: isDarkMode ? 1.2 : 1.0,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        unreadCount > 99 ? '99+' : unreadCount.toString(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
       ),
      ),
    );
  }

  void _openNotificationsPage() {
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/notifications'),
        builder: (context) => const NotificationsPage(),
      ),
    );
  }

  void _chromeChanged() => _chromeRevision.value++;

  void _onScroll() {
    if (!_scrollController.hasClients) return;

    final currentScroll = _scrollController.position.pixels;
    final shouldShowScrollToTopArrow = currentScroll > _scrollToTopRevealOffset;

    // Throttle setState calls for visibility (performance optimization)
    final now = DateTime.now();
    final shouldUpdateVisibility =
        _lastScrollUpdate == null ||
        now.difference(_lastScrollUpdate!) > _scrollThrottleDuration;

    final newVisibility = feedHeaderVisibleAfterScroll(
      isVisible: _pendingHeaderVisibility ?? _isVisible,
      pixels: currentScroll,
      previousPixels: _lastScrollPosition,
      maxScrollExtent: _scrollController.position.maxScrollExtent,
      viewportDimension: _scrollController.position.viewportDimension,
    );
    final visibilityChanged =
        shouldUpdateVisibility && newVisibility != _isVisible;
    if (_isFeedScrolling && shouldUpdateVisibility) {
      _pendingHeaderVisibility = newVisibility;
    }
    if (mounted &&
        ((!_isFeedScrolling && visibilityChanged) ||
            shouldShowScrollToTopArrow != _showScrollToTopArrow)) {
      if (!_isFeedScrolling && visibilityChanged) {
        _lastScrollUpdate = now;
        _isVisible = newVisibility;
        _createButtonSpinTurns += 1;
      }
      _showScrollToTopArrow = shouldShowScrollToTopArrow;
      _scrollToTopArrowController.pulseWhile(_showScrollToTopArrow);
      _chromeChanged();
    }
    _lastScrollPosition = currentScroll;

    // Load more posts when near bottom
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentPosition = _scrollController.position.pixels;
    final threshold = maxScroll * 0.85; // Trigger when 85% scrolled

    if (currentPosition >= threshold) {
      // Check if we can load more posts (avoid duplicate requests)
      final postBloc = context.read<PostBloc>();
      if (postBloc.hasMore && !postBloc.isFetching) {
        _loadMorePostsForCurrentTab();
      }
    }
  }

  bool _onFeedScrollNotification(ScrollNotification notification) {
    // Image carousels and expanded captions have their own scrollables.
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification) {
      _isFeedScrolling = true;
    } else if (notification is ScrollEndNotification) {
      _isFeedScrolling = false;
      final visibility = _pendingHeaderVisibility;
      _pendingHeaderVisibility = null;
      if (visibility != null && visibility != _isVisible && mounted) {
        _isVisible = visibility;
        _lastScrollUpdate = DateTime.now();
        _createButtonSpinTurns += 1;
        _chromeChanged();
      }
    }
    return false;
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
    }
  }

  void _revealHeader() {
    _pendingHeaderVisibility = null;
    if (_isVisible || !mounted) {
      return;
    }

    _isVisible = true;
    _createButtonSpinTurns += 1;
    _chromeChanged();
  }

  void _handleHashtagTap(String tag) {
    final normalized = tag.trim();
    if (normalized.isEmpty) {
      return;
    }

    _refreshCurrentTab(showLoading: true, hashtag: normalized);
  }

  Future<void> _scrollToTopAndRefresh() async {
    if (_scrollController.hasClients) {
      await _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
    }

    if (!mounted) return;
    await _onRefresh();
  }

  void _loadMorePostsForCurrentTab() {
    final selectedIndex = _selectedFeed;
    final postBloc = context.read<PostBloc>();

    switch (selectedIndex) {
      case 0: // Recent tab
        postBloc.add(
          LoadPostsEvent(
            showLoading: false,
            reset: false,
            isVerified: _isVerified,
            hashtag: _activeHashtag,
          ),
        );
        break;
      case 2: // Popular tab
        postBloc.add(
          LoadPopularPostsEvent(
            showLoading: false,
            reset: false,
            hashtag: _activeHashtag,
          ),
        );
        break;
      case 3: // Community tab
        postBloc.add(
          post_events.LoadCommunityPostsEvent(
            showLoading: false,
            reset: false,
            hashtag: _activeHashtag,
          ),
        );
        break;
    }
  }

  int _getItemCount(int postCount) {
    final postBloc = context.read<PostBloc>();
    if (postBloc.hasMore) {
      // Show loading indicator
      return postCount + 1;
    } else if (!postBloc.hasMore && postCount > 0) {
      // Show "no more posts" indicator
      return postCount + 1;
    } else {
      // Just show posts
      return postCount;
    }
  }

  // The home page rebuilds for reasons that leave the posts as they are (the
  // header showing or hiding, the scroll-to-top arrow). Reading every media
  // entry of every post again each time is wasted work, and a new list for each
  // card makes every card look changed. The result is kept while the posts are
  // the same list; the bloc emits a new list for every change to a post.
  List<Post>? _videoItemsSource;
  int _videoItemsSourceLength = -1;
  List<VideoFeedItem> _videoItems = const <VideoFeedItem>[];

  List<VideoFeedItem> _collectVideoFeedItems(List<Post> posts) {
    if (identical(posts, _videoItemsSource) &&
        posts.length == _videoItemsSourceLength) {
      return _videoItems;
    }
    final items = _readVideoFeedItems(posts);
    _videoItemsSource = posts;
    _videoItemsSourceLength = posts.length;
    _videoItems = items;
    return items;
  }

  List<VideoFeedItem> _readVideoFeedItems(List<Post> posts) {
    final feedItems = <VideoFeedItem>[];
    final seen = <String>{};

    for (final post in posts) {
      final authorId = post.author.id.trim();
      final authorFullName = post.author.fullName.trim();
      final authorProfilePicFileId = post.author.profile.profilePic.trim();

      for (final mediaEntry in post.images) {
        final videoId = _extractVideoFileId(mediaEntry);
        if (videoId == null) continue;
        if (!seen.add(videoId)) continue;

        feedItems.add(
          VideoFeedItem(
            fileId: videoId,
            postId: post.id.trim().isEmpty ? null : post.id.trim(),
            groupId:
                post.groupId?.trim().isEmpty == false
                    ? post.groupId?.trim()
                    : null,
            authorId: authorId.isEmpty ? null : authorId,
            authorFullName: authorFullName.isEmpty ? null : authorFullName,
            authorNickname: post.author.profile.userName,
            authorUseNickname: post.author.profile.useNickname,
            authorProfilePicFileId:
                authorProfilePicFileId.isEmpty ? null : authorProfilePicFileId,
            authorUserLevel: post.author.userLevel,
            postContent:
                post.content.trim().isEmpty ? null : post.content.trim(),
            commentCount: post.commentsCount,
            shareCount: post.shareCount,
            viewCount: post.viewCount,
          ),
        );
      }
    }

    return feedItems;
  }

  String? _extractVideoFileId(String mediaEntry) {
    final trimmed = mediaEntry.trim();
    if (trimmed.isEmpty) return null;

    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final mediaType =
            (decoded['type'] ??
                    decoded['content_type'] ??
                    decoded['contentType'] ??
                    decoded['media_type'] ??
                    decoded['mediaType'] ??
                    decoded['mime_type'] ??
                    decoded['mimeType'])
                ?.toString()
                .toLowerCase();
        final mediaId =
            (decoded['id'] ?? decoded['fileId'] ?? decoded['file_id'])
                ?.toString()
                .trim();
        if (mediaType != null &&
            mediaType.contains('video') &&
            mediaId != null &&
            mediaId.isNotEmpty) {
          return mediaId;
        }
      }
    } catch (_) {
      // Handle non-JSON media strings below.
    }

    final lower = trimmed.toLowerCase();
    final isVideoLike = VideoStreamSupport.isVideoLikeMediaReference(lower);
    if (!isVideoLike) return null;

    final idMatch = RegExp(
      r'''(?:"id"|'id'|\bid\b|file_id|fileId)\s*[:=]\s*["']?([^,"'}\s]+)''',
    ).firstMatch(trimmed);

    final extractedId = idMatch?.group(1)?.trim();
    if (extractedId != null && extractedId.isNotEmpty) {
      return extractedId;
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }

    return null;
  }

  String? _extractImageFileId(String mediaEntry) {
    final trimmed = mediaEntry.trim();
    if (trimmed.isEmpty) return null;

    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final mediaType =
            (decoded['type'] ??
                    decoded['content_type'] ??
                    decoded['contentType'] ??
                    decoded['media_type'] ??
                    decoded['mediaType'] ??
                    decoded['mime_type'] ??
                    decoded['mimeType'])
                ?.toString()
                .toLowerCase();
        if (mediaType != null && mediaType.contains('video')) {
          return null;
        }

        final mediaId =
            (decoded['id'] ?? decoded['fileId'] ?? decoded['file_id'])
                ?.toString()
                .trim();
        if (mediaId != null && mediaId.isNotEmpty) {
          return ImageRepository.normalizeFileId(mediaId);
        }
      }
    } catch (_) {
      // Fall through to direct image parsing.
    }

    if (VideoStreamSupport.isVideoLikeMediaReference(trimmed.toLowerCase())) {
      return null;
    }

    final normalized = ImageRepository.normalizeFileId(trimmed);
    return normalized.isEmpty ? null : normalized;
  }

  void _scheduleUpcomingMediaWarmup(List<Post> posts, int anchorIndex) {
    if (posts.isEmpty) return;
    // A layout can build several neighboring cards. Warm their overlapping
    // window once, after layout, rather than parsing media for every card.
    if (!_mediaWarmupScheduled || !identical(_pendingWarmupPosts, posts)) {
      _pendingWarmupAnchor = anchorIndex;
    } else {
      _pendingWarmupAnchor = math.min(_pendingWarmupAnchor, anchorIndex);
    }
    _pendingWarmupPosts = posts;
    if (_mediaWarmupScheduled) return;
    _mediaWarmupScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _mediaWarmupScheduled = false;
      final pendingPosts = _pendingWarmupPosts;
      _pendingWarmupPosts = null;
      if (!mounted || pendingPosts == null) return;
      _warmUpcomingMedia(pendingPosts, _pendingWarmupAnchor);
    });
  }

  void _warmUpcomingMedia(List<Post> posts, int anchorIndex) {
    final safeAnchorIndex = anchorIndex.clamp(0, posts.length - 1);
    final endIndex = math.min(
      posts.length - 1,
      safeAnchorIndex + _mediaWarmupAheadPosts,
    );

    final wanted = <String>{};
    for (var index = safeAnchorIndex; index <= endIndex; index++) {
      final post = posts[index];
      final sharedImages = post.sharedPost?.images;
      for (final entries in [
        post.images,
        if (sharedImages != null) sharedImages,
      ]) {
        final first = entries.firstWhere(
          (entry) => entry.trim().isNotEmpty,
          orElse: () => '',
        );
        if (first.isEmpty) continue;
        final videoId = _extractVideoFileId(first);
        if (videoId != null && videoId.isNotEmpty) wanted.add(videoId);
      }
    }
    _wantedWarmupVideoIds = wanted;

    for (var index = safeAnchorIndex; index <= endIndex; index++) {
      unawaited(_warmPostMedia(posts[index]));
    }
  }

  Future<void> _warmPostMedia(Post post) async {
    await _warmMediaEntries(post.images);
    final sharedPost = post.sharedPost;
    if (sharedPost != null) {
      await _warmMediaEntries(sharedPost.images);
    }
  }

  /// Warms only the first picture or video of a post: it is the one the card
  /// shows. The others sit in a pager and are loaded when swiped to, so asking
  /// for all of them would add a request per picture for ones that are never seen.
  Future<void> _warmMediaEntries(List<String> mediaEntries) async {
    for (final mediaEntry in mediaEntries) {
      if (mediaEntry.trim().isEmpty) continue;
      if (_extractVideoFileId(mediaEntry) != null) {
        unawaited(_warmVideoMedia(mediaEntry));
      } else {
        unawaited(_warmImageMedia(mediaEntry));
      }
      return;
    }
  }

  bool _beginMediaPrefetch(String key) {
    if (key.isEmpty) return false;
    if (_prefetchedMediaKeys.contains(key) ||
        _mediaPrefetchInFlightKeys.contains(key)) {
      return false;
    }

    _mediaPrefetchInFlightKeys.add(key);
    return true;
  }

  void _finishMediaPrefetch(String key, {required bool success}) {
    _mediaPrefetchInFlightKeys.remove(key);
    if (!success || key.isEmpty) return;

    _prefetchedMediaKeys
      ..remove(key)
      ..add(key);

    while (_prefetchedMediaKeys.length > _maxPrefetchedMediaEntries) {
      _prefetchedMediaKeys.remove(_prefetchedMediaKeys.first);
    }
  }

  Future<void> _warmImageMedia(String mediaEntry) async {
    final imageId = _extractImageFileId(mediaEntry);
    if (imageId == null || imageId.isEmpty) return;

    final key = 'image:user/$imageId';
    if (!_beginMediaPrefetch(key)) return;

    try {
      final imageModel = await _imageRepository.getImageFileUrl(
        'user',
        imageId,
        width: ImageRepository.feedImageWidth,
      );
      // The picture's shape is kept, so its post block is already that shape
      // when the card is built.
      final dimensions = imageModel.metadata?.dimensions;
      if (dimensions != null && dimensions.width > 0 && dimensions.height > 0) {
        FeedVideoAspectCache.put(
          ImageRepository.normalizeFileId(mediaEntry),
          dimensions.width / dimensions.height,
        );
      }
      final imageUrl = ImageRepository.sanitizeImageReference(
        imageModel.imageUrl,
        allowFileId: false,
      );
      if (imageUrl.isEmpty) {
        _finishMediaPrefetch(key, success: false);
        return;
      }

      if (mounted) {
        await precacheImage(
          CachedNetworkImageProvider(
            imageUrl,
            cacheKey: stableImageCacheKey(imageUrl),
          ),
          context,
        );
      }

      _finishMediaPrefetch(key, success: true);
    } catch (_) {
      _finishMediaPrefetch(key, success: false);
    }
  }

  Future<void> _warmVideoMedia(String mediaEntry) async {
    // Can be switched off without a new release (see RuntimeFlags).
    if (!RuntimeFlags.isEnabled(RuntimeFlags.videoPrefetch)) return;
    final videoId = _extractVideoFileId(mediaEntry);
    if (videoId == null || videoId.isEmpty) return;

    final key = 'video:user/$videoId';
    if (!_beginMediaPrefetch(key)) return;

    try {
      final playbackState = await _multimediaRepository.getVideoPlaybackState(
        'user',
        videoId,
      );
      final normalizedVideoUrl = ImageRepository.sanitizeImageReference(
        playbackState.isReady ? playbackState.playbackUrl : '',
        allowFileId: false,
      );
      // While streaming is still being prepared the video plays from its
      // preview file, so that is what is saved.
      final previewUrl = ImageRepository.sanitizeImageReference(
        playbackState.previewUrl,
        allowFileId: false,
      );
      final startUrl =
          normalizedVideoUrl.isNotEmpty ? normalizedVideoUrl : previewUrl;
      if (startUrl.isEmpty) {
        _finishMediaPrefetch(key, success: false);
        return;
      }

      // Save the first half on the device (10 MB at most, one video at a
      // time, behind the video being watched) so it starts from there. Best
      // effort: it never throws and never creates a player.
      final startUri = VideoStreamSupport.tryParsePlayableVideoUri(startUrl);
      bool stillWanted() => mounted && _wantedWarmupVideoIds.contains(videoId);
      var saved = startUri == null;
      if (startUri != null) {
        await VideoInitGate.runWarmup(() async {
          saved = true;
          await VideoStreamSupport.prefetchStart(
            startUri,
            shouldContinue: stillWanted,
          );
        }, shouldRun: stillWanted);
      }
      // Scrolled past before its turn: not saved, so a later visit tries again.
      if (!saved) {
        _finishMediaPrefetch(key, success: false);
        return;
      }

      if (normalizedVideoUrl.isEmpty) {
        _finishMediaPrefetch(key, success: true);
        return;
      }

      // The cache keeps two prepared players. The videos wanted are in feed
      // order, so only the nearest two get one: a third would push out the
      // nearest. Its first part is already saved; it is tried again when it is
      // one of the next two.
      if (!_wantedWarmupVideoIds.take(2).contains(videoId)) {
        _finishMediaPrefetch(key, success: false);
        return;
      }

      await FeedVideoControllerCache.prewarm(
        key: 'user/$videoId',
        videoUrl: normalizedVideoUrl,
        mixWithOthers: true,
      );
      _finishMediaPrefetch(key, success: true);
    } catch (_) {
      _finishMediaPrefetch(key, success: false);
    }
  }

  Widget _buildListItem(
    BuildContext context,
    List<Post> posts,
    int index,
    List<VideoFeedItem> feedVideoItems,
  ) {
    final postBloc = context.read<PostBloc>();

    if (index < posts.length) {
      _scheduleFeedPrefetchIfNeeded(posts, index, postBloc);
      _scheduleUpcomingMediaWarmup(posts, index);

      // Regular post item with performance optimizations
      return RepaintBoundary(
        key: ValueKey('repaint_${posts[index].id}'),
        child: PostCard(
          key: ValueKey('post_${posts[index].id}'),
          post: posts[index],
          feedVideoItems: feedVideoItems,
          showPopularAnalytics: _currentTabIndex == 2,
          showInviteOnlyGroupHeader: _currentTabIndex == 3,
          isVerified: _isVerified,
          onTagTap: _handleHashtagTap,
          onTagTapShowHeader: _revealHeader,
        ),
      );
    } else {
      // Last item - either loading or "no more posts"
      if (postBloc.isFetching && postBloc.hasMore) {
        // Loading more posts
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Center(child: CircularProgressIndicator()),
        );
      } else if (!postBloc.hasMore) {
        // No more posts available
        return _buildNoMorePostsIndicator();
      } else {
        return Center(
          child: TextButton(
            onPressed: _loadMorePostsForCurrentTab,
            child: const Text('Load more posts'),
          ),
        );
      }
    }
  }

  void _scheduleFeedPrefetchIfNeeded(
    List<Post> posts,
    int index,
    PostBloc postBloc,
  ) {
    if (!postBloc.hasMore || postBloc.isFetching) {
      return;
    }

    final triggerIndex = math.max(
      0,
      posts.length - _feedPrefetchRemainingItemsThreshold,
    );
    if (index < triggerIndex) {
      return;
    }

    if (_prefetchTriggeredForPostCount == posts.length) {
      return;
    }

    _prefetchTriggeredForPostCount = posts.length;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final latestPostBloc = context.read<PostBloc>();
      if (!latestPostBloc.hasMore || latestPostBloc.isFetching) {
        return;
      }
      _loadMorePostsForCurrentTab();
    });
  }

  Widget _buildNoMorePostsIndicator() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Column(
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 48,
            color: AppColors.getTextHint(context),
          ),
          const SizedBox(height: 12),
          Text(
            'No more posts to show',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: AppColors.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'You\'ve reached the end of the feed',
            style: TextStyle(
              fontSize: 14,
              color: AppColors.getTextHint(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingCreatePostButton() {
    final safeBottomInset = MediaQuery.paddingOf(context).bottom;
    const buttonSize = 56.0;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final centeredLeft = (screenWidth - buttonSize) / 2;
    final rightDocked = screenWidth - buttonSize - 16;

    return BlocBuilder<PostCreationBloc, PostCreationState>(
      buildWhen: (previous, current) {
        final previousInProgress = previous is PostCreationInProgress;
        final currentInProgress = current is PostCreationInProgress;

        if (previousInProgress != currentInProgress) return true;
        if (previous is PostCreationInProgress &&
            current is PostCreationInProgress) {
          return previous.progress != current.progress ||
              previous.stage != current.stage;
        }
        return false;
      },
      builder: (context, creationState) {
        final inProgress = creationState is PostCreationInProgress;
        final leftPosition = _isVisible ? centeredLeft : rightDocked;
        // A video goes through an optimizing step before the upload; remember
        // that for the rest of this post so the steps are numbered right.
        if (creationState is PostCreationInProgress &&
            (creationState.stage == PostCreationStage.compressingVideo ||
                creationState.stage == PostCreationStage.convertingVideo)) {
          _creationHadVideoStep = true;
        } else if (!inProgress) {
          _creationHadVideoStep = false;
        }

        final progressView =
            creationState is PostCreationInProgress
                ? describePostCreationProgress(
                  creationState,
                  hasVideo: _creationHadVideoStep,
                )
                : null;
        // Optimizing shows a turning gear (its percent, when known, is in the
        // status line). The circle with a percent is for the upload, which
        // starts at 0% and ends at 100%.
        final isOptimizing =
            creationState is PostCreationInProgress &&
            (creationState.stage == PostCreationStage.compressingVideo ||
                creationState.stage == PostCreationStage.convertingVideo);
        final double? progressValue =
            isOptimizing || creationState is! PostCreationInProgress
                ? null
                : creationState.stage == PostCreationStage.creatingPost
                ? 1.0
                : (progressView?.value ?? 0.0);
        final progressText =
            progressValue == null
                ? ''
                : '${(progressValue * 100).clamp(0, 100).round()}%';
        // One word over the button; the ring around it carries the progress.
        final statusText = progressView?.shortLabel ?? '';
        // Optimizing: the ring follows the encoder's percent when it has one
        // (it turns on its own until then) and the gear is inside. Uploading:
        // the ring and the percent inside run from 0% to 100%.
        final double? ringValue =
            isOptimizing ? progressView?.value : progressValue;

        final button = AnimatedPositioned(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          left: leftPosition,
          bottom: safeBottomInset + 8,
          child: AnimatedScale(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            scale: 1,
            child: AnimatedRotation(
              duration: const Duration(milliseconds: 480),
              curve: Curves.easeOutCubic,
              turns: _createButtonSpinTurns,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 160),
                opacity: _isEndDrawerOpen ? 0 : 1,
                child: Material(
                  type: MaterialType.transparency,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: IgnorePointer(
                    ignoring: _isEndDrawerOpen || inProgress,
                    child: InkWell(
                      overlayColor: AppButtonStyles.overlay,
                      key: const ValueKey('home_floating_create_post_button'),
                      onTap: inProgress ? null : _handleCreatePostPress,
                      customBorder: const CircleBorder(),
                      child: Ink(
                        width: buttonSize,
                        height: buttonSize,
                        decoration: BoxDecoration(
                          color:
                              inProgress
                                  ? AppButtonStyles.disabledBackground(
                                    AppColors.getPrimary(context),
                                  )
                                  : AppColors.getPrimary(context),
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.getPrimary(
                                context,
                              ).withValues(alpha: 0.4),
                              blurRadius: 10,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Center(
                          child:
                              inProgress
                                  ? Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      SizedBox(
                                        width: buttonSize,
                                        height: buttonSize,
                                        child: CircularProgressIndicator(
                                          value: ringValue,
                                          strokeWidth: 4,
                                          strokeAlign:
                                              CircularProgressIndicator.strokeAlignInside,
                                          valueColor:
                                              const AlwaysStoppedAnimation<
                                                Color
                                              >(AppButtonStyles.foreground),
                                          backgroundColor: AppButtonStyles
                                              .foreground
                                              .withValues(alpha: 0.20),
                                        ),
                                      ),
                                      if (isOptimizing)
                                        const SpinningGear(
                                          size: 24,
                                          color: AppButtonStyles.foreground,
                                        )
                                      else
                                        Text(
                                          progressText,
                                          style: const TextStyle(
                                            color: AppButtonStyles.foreground,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12,
                                          ),
                                        ),
                                    ],
                                  )
                                  : const Icon(
                                    Icons.add,
                                    color: AppButtonStyles.foreground,
                                    size: 30,
                                  ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // The status line sits above the button, on the same side as it.
        return Positioned.fill(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (inProgress)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: safeBottomInset + 8 + buttonSize + 10,
                  child: IgnorePointer(
                    child: Align(
                      alignment:
                          _isVisible ? Alignment.center : Alignment.centerRight,
                      child: Container(
                        key: const ValueKey('home_post_creation_status'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          statusText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              button,
            ],
          ),
        );
      },
    );
  }

  Widget _buildScrollToTopButton() {
    final safeBottomInset = MediaQuery.paddingOf(context).bottom;
    const accentColor = _scrollToTopAccent;

    return Positioned(
      right: 14,
      bottom: safeBottomInset + 84,
      child: ValueListenableBuilder<int>(
        valueListenable: _chromeRevision,
        builder: (context, _, _) => IgnorePointer(
        ignoring: !_showScrollToTopArrow || _isEndDrawerOpen,
        child: AnimatedSlide(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          offset:
              _showScrollToTopArrow && !_isEndDrawerOpen
                  ? Offset.zero
                  : const Offset(0, 0.2),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: _showScrollToTopArrow && !_isEndDrawerOpen ? 1 : 0,
            child: AnimatedBuilder(
              animation: _scrollToTopArrowController,
              builder: (context, child) {
                final wave = math.sin(
                  _scrollToTopArrowController.value * math.pi,
                );
                return Transform.translate(
                  offset: Offset(0, -4 * wave),
                  child: child,
                );
              },
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const ValueKey('home_scroll_to_top_button'),
                  onTap: _scrollToTopAndRefresh,
                  borderRadius: BorderRadius.circular(28),
                  child: SizedBox(
                    width: 56,
                    height: 64,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned(
                          bottom: 10,
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  accentColor.withValues(alpha: 0.28),
                                  accentColor.withValues(alpha: 0.0),
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: accentColor.withValues(alpha: 0.18),
                                  blurRadius: 18,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.keyboard_arrow_up_rounded,
                              color: accentColor,
                              size: 34,
                              shadows: [
                                Shadow(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                            Transform.translate(
                              offset: const Offset(0, -14),
                              child: Icon(
                                Icons.keyboard_arrow_up_rounded,
                                color: accentColor.withValues(alpha: 0.94),
                                size: 30,
                                shadows: [
                                  Shadow(
                                    color: Colors.black.withValues(alpha: 0.4),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _countStreamSubscription?.cancel();
    _notificationStreamSubscription?.cancel();
    _scrollController.dispose();
    _tabSwitchDebounce?.cancel();
    _inAppNotificationDismissTimer?.cancel();
    _collapsedBellHeartbeatController.dispose();
    _scrollToTopArrowController.dispose();
    _chromeRevision.dispose();
    _openTrace.cancel();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<PostCreationBloc, PostCreationState>(
      listenWhen:
          (previous, current) =>
              current is PostCreationSuccess || current is PostCreationFailure,
      listener: (context, state) {
        if (state is PostCreationSuccess) {
          final isOnRecentTab = _tabController.index == 0;
          // The create response has no author level; use the signed-in user's.
          final createdPost = state.post.withAuthorUserLevel(
            AuthCapabilityHelper.userLevelOf(context),
          );

          if (isOnRecentTab) {
            context.read<PostBloc>().add(
              post_events.InsertCreatedPostEvent(post: createdPost),
            );
            _scrollToTop();
          } else {
            _pendingCreatedPostForRecent = createdPost;
            _awaitingRecentLoadForCreatedPost = true;
            _tabController.animateTo(0);
          }

          PushNotificationBanner.show(
            messenger: ScaffoldMessenger.maybeOf(context),
            message: 'Post created successfully!',
            position: PushNotificationBannerPosition.bottom,
          );
        } else if (state is PostCreationFailure) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(state.message),
                backgroundColor: AppColors.errorColor(context),
                duration: const Duration(seconds: 4),
              ),
            );
        }
      },
      child: Consumer<ThemeService>(
        builder: (context, themeService, child) {
          return Stack(
            children: [
              // Frames count as feed frames while this page's route is on top.
              const ScreenFrameTag(screen: 'feed'),
              Scaffold(
                endDrawer: const SideNavDrawer(),
                backgroundColor: AppColors.getSurface(context),
                onEndDrawerChanged: (isOpen) {
                  if (!mounted || _isEndDrawerOpen == isOpen) return;
                  _isEndDrawerOpen = isOpen;
                  _chromeChanged();
                },
                body: Stack(
                  children: [
                    Column(
                      children: [
                        ValueListenableBuilder<int>(
                          valueListenable: _chromeRevision,
                          builder:
                              (context, _, _) => ClipRect(
                                child: AnimatedAlign(
                                  duration: const Duration(milliseconds: 260),
                                  curve: Curves.easeOutCubic,
                                  alignment: Alignment.topCenter,
                                  heightFactor: _isVisible ? 1 : 0,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      TopBar(
                                        title: 'Feeds',
                                        showBackButton: false,
                                        showMenuIcon: true,
                                        onSearchPressed:
                                            () => Navigator.pushNamed(
                                              context,
                                              '/search',
                                            ),
                                      ),
                                      _buildTabBar(),
                                    ],
                                  ),
                                ),
                              ),
                        ),
                        Expanded(
                          child: NotificationListener<
                            ScrollMetricsNotification
                          >(
                            // A layout change (refresh, removed post) can leave the list at the
                            // top without a scroll update, so _onScroll never runs to show the
                            // header again.
                            onNotification: (notification) {
                              if (notification.depth == 0 &&
                                  notification.metrics.pixels <= 0) {
                                _revealHeader();
                              }
                              return false;
                            },
                            child: NotificationListener<ScrollNotification>(
                              onNotification: _onFeedScrollNotification,
                              child: _buildPostsList(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                bottomNavigationBar: ValueListenableBuilder<int>(
                  valueListenable: _chromeRevision,
                  builder:
                      (context, _, _) => ClipRect(
                        child: AnimatedAlign(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.bottomCenter,
                          heightFactor: _isVisible ? 1 : 0,
                          child: BottomBar(
                            currentIndex: 0,
                            onCreatePostPressed: _handleCreatePostPress,
                            onHomePressed: _scrollToTop,
                            showCreatePostButton: false,
                          ),
                        ),
                      ),
                ),
              ),
              _buildScrollToTopButton(),
              ValueListenableBuilder<int>(
                valueListenable: _chromeRevision,
                builder: (context, _, _) => _buildFloatingCreatePostButton(),
              ),
              Positioned(
                top: MediaQuery.paddingOf(context).top - 10,
                left: 0,
                right: 0,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ValueListenableBuilder<int>(
                    valueListenable: _chromeRevision,
                    builder: (context, _, _) => _buildCollapsedFeedsBadge(),
                  ),
                ),
              ),
              if (_inAppNotification != null)
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 8 + MediaQuery.paddingOf(context).bottom,
                  child: IgnorePointer(
                    ignoring: !_isInAppNotificationVisible,
                    child: AnimatedSlide(
                      key: ValueKey(
                        'in_app_notification_${_inAppNotificationVersion}_${_inAppNotification!.id}',
                      ),
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      offset:
                          _isInAppNotificationVisible
                              ? Offset.zero
                              : const Offset(0, 0.32),
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 220),
                        opacity: _isInAppNotificationVisible ? 1 : 0,
                        child: _buildInAppNotificationBanner(
                          _inAppNotification!,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTabBar() {
    final borderColor = AppColors.getTextSecondary(
      context,
    ).withValues(alpha: 0.22);
    return Container(
      color: AppColors.getCardSurface(context),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Container(
        height: 46,
        decoration: BoxDecoration(
          color: AppColors.getCardSurface(context),
          borderRadius: BorderRadius.circular(23),
          border: Border.all(color: borderColor),
        ),
        child: TabBar(
          controller: _tabController,
          padding: const EdgeInsets.all(4),
          labelPadding: EdgeInsets.zero,
          dividerColor: Colors.transparent,
          labelColor: AppColors.getPrimary(context),
          unselectedLabelColor: AppColors.getTextSecondary(context),
          indicatorSize: TabBarIndicatorSize.tab,
          indicator: BoxDecoration(
            color: AppColors.getBackground(context),
            borderRadius: BorderRadius.circular(19),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 6,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          // One tab for each of [_visibleTabs]: Recent, Popular, Community.
          tabs: const [
            Tab(icon: Icon(Icons.access_time_rounded, size: 22)),
            Tab(icon: Icon(Icons.local_fire_department_rounded, size: 22)),
            Tab(icon: Icon(Icons.groups_rounded, size: 22)),
          ],
        ),
      ),
    );
  }

  /// One list for every state that shows posts (loaded, refreshing, cached
  /// after a network error). The widget tree is identical in each, so the
  /// list keeps its scroll position instead of being rebuilt at the top when
  /// the state changes.
  Widget _buildFeedList({
    required List<Post> posts,
    Widget? header,
    bool refreshing = false,
  }) {
    if (posts.isNotEmpty) _openTrace.contentPainted();
    final feedVideoItems = _collectVideoFeedItems(posts);
    final postIndices = <String, int>{
      for (var i = 0; i < posts.length; i++) 'repaint_${posts[i].id}': i,
    };
    return RefreshIndicator(
      onRefresh: _onRefresh,
      child: Column(
        children: [
          header ?? const SizedBox.shrink(),
          Expanded(
            child: Stack(
              children: [
                ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.only(top: 8),
                  itemCount: _getItemCount(posts.length),
                  findChildIndexCallback:
                      (key) =>
                          key is ValueKey<String>
                              ? postIndices[key.value]
                              : null,
                  addAutomaticKeepAlives: false,
                  addRepaintBoundaries: true,
                  addSemanticIndexes: false,
                  cacheExtent: 1000.0,
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemBuilder: (context, index) {
                    return _buildListItem(
                      context,
                      posts,
                      index,
                      feedVideoItems,
                    );
                  },
                ),
                if (refreshing)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: SizedBox(
                        height: 3,
                        child: LinearProgressIndicator(
                          backgroundColor: Colors.transparent,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppColors.getPrimary(context),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// A load that settles with no post to show: an empty feed, or an error with
  /// no cached posts.
  bool _settlesWithoutPosts(PostState state) =>
      (state is PostLoadedState && state.posts.isEmpty) ||
      state is PostErrorState ||
      (state is PostNetworkErrorState && state.cachedPosts.isEmpty);

  Widget _buildPostsList() {
    return BlocListener<PostBloc, PostState>(
      listener: (context, state) {
        if (state is PostLoadingState ||
            state is PostErrorState ||
            state is PostSubmittingState ||
            state is PostSubmittedState ||
            (state is PostNetworkErrorState && state.cachedPosts.isEmpty) ||
            (state is PostRetryingState && state.cachedPosts.isEmpty) ||
            (state is PostLoadedState && state.posts.isEmpty)) {
          // Removing the scrollable need not send a ScrollEndNotification.
          _isFeedScrolling = false;
          _pendingHeaderVisibility = null;
        }
        // The empty state has nothing to scroll, so a hidden header could never come back.
        // Reveal after the frame that replaces the list: until then the list can still
        // report a scroll that hides the header again.
        if (state is PostLoadedState && state.posts.isEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _revealHeader());
        }

        if (_awaitingRecentLoadForCreatedPost &&
            _pendingCreatedPostForRecent != null &&
            _currentTabIndex == 0 &&
            state is PostLoadedState &&
            state is! PostDeletedState &&
            state is! PostDeleteErrorState) {
          final createdPost = _pendingCreatedPostForRecent!;
          _pendingCreatedPostForRecent = null;
          _awaitingRecentLoadForCreatedPost = false;

          context.read<PostBloc>().add(
            post_events.InsertCreatedPostEvent(post: createdPost),
          );
          _scrollToTop();
          return;
        }

        // Listen for post updates and deletions and refresh the feed
        if (state is PostUpdatedState) {
          // When a post is updated, refresh the current tab's posts
          Future.delayed(const Duration(milliseconds: 200), () {
            if (mounted) {
              _refreshCurrentTab(showLoading: false);
            }
          });
        }
        // Note: Post creation is handled via PostCreationBloc listener.
      },
      child: BlocBuilder<PostBloc, PostState>(
        buildWhen: (previous, current) {
          // Enhanced buildWhen with detailed logging and defensive checks
          final shouldBuild =
              current is PostLoadingState ||
              current is PostLoadedState ||
              current is PostDeletedState ||
              current is PostErrorState ||
              current is PostNetworkErrorState ||
              current is PostRetryingState ||
              current is PostSubmittingState ||
              current is PostSubmittedState ||
              current is PostRefreshingState;

          return shouldBuild;
        },
        builder: (context, state) {
          // Such a screen is not a feed opened to content: end the trace
          // unrecorded, so a later load or retry cannot stretch it into a sample.
          if (_settlesWithoutPosts(state)) _openTrace.cancel();
          // Defensive state checking - ensure we handle all possible states
          try {
            if (state is PostLoadingState) {
              return _buildSkeletonLoading();
            } else if (state is PostRefreshingState) {
              return _buildFeedList(posts: state.posts, refreshing: true);
            } else if (state is PostLoadedState) {
              if (state.posts.isEmpty &&
                  _currentTabIndex == 0 &&
                  context.read<PostBloc>().hasMore) {
                return _buildFeedList(posts: state.posts);
              }
              if (state.posts.isEmpty) {
                // Show different empty state based on current tab
                if (_currentTabIndex == 3) {
                  // Community tab
                  return _buildCommunityEmptyState();
                } else {
                  return _buildEmptyState();
                }
              } else {
                return _buildFeedList(posts: state.posts);
              }
            } else if (state is PostNetworkErrorState) {
              return _buildNetworkErrorState(state);
            } else if (state is PostRetryingState) {
              return _buildRetryingState(state);
            } else if (state is PostErrorState) {
              return RefreshIndicator(
                onRefresh: _onRefresh,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: SizedBox(
                    height: MediaQuery.sizeOf(context).height * 0.6,
                    child: _buildTabSpecificErrorState(
                      state.message,
                      _currentTabIndex,
                    ),
                  ),
                ),
              );
            } else {
              // Fallback for unknown states - show loading
              return _buildFallbackLoadingIndicator();
            }
          } catch (e) {
            // Catch any rendering errors and show fallback UI

            return _buildErrorState(
              'An unexpected error occurred. Please try again.',
            );
          }
        },
      ),
    );
  }

  Widget _buildSkeletonLoading() {
    return ListView.builder(
      padding: const EdgeInsets.only(top: 8),
      itemCount: 5,
      addAutomaticKeepAlives: false,
      addRepaintBoundaries: true,
      addSemanticIndexes: false,
      itemBuilder: (context, index) => const SkeletonPostCard(),
    );
  }

  /// Fallback loading indicator when state synchronization issues occur
  Widget _buildFallbackLoadingIndicator() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(
            'Loading...',
            style: TextStyle(
              fontSize: 16,
              color: AppColors.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Please wait while we fetch your posts',
            style: TextStyle(
              fontSize: 14,
              color: AppColors.getTextHint(context),
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  /// Enhanced error state with retry for specific tab
  Widget _buildTabSpecificErrorState(String message, int tabIndex) {
    final tabName =
        ['Recent', 'Connections', 'Popular', 'Communities'][tabIndex.clamp(
          0,
          3,
        )];
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.error_outline,
            size: 80,
            color: AppColors.errorColor(context),
          ),
          const SizedBox(height: 16),
          Text(
            'Failed to load $tabName posts',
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
              message,
              style: TextStyle(
                fontSize: 16,
                color: AppColors.getTextSecondary(context),
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _refreshCurrentTab,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.getPrimary(context),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    final hasMore = context.read<PostBloc>().hasMore;
    return EmptyStateWidget(
      icon: Icons.article_outlined,
      title: hasMore ? 'No posts loaded yet' : 'No posts yet',
      message:
          hasMore
              ? 'Check the remaining posts and communities'
              : 'Be the first to share something',
      onRefresh: hasMore ? _loadMorePostsForCurrentTab : _loadPosts,
      refreshButtonText: hasMore ? 'Load more posts' : 'Refresh',
    );
  }

  Widget _buildCommunityEmptyState() {
    return EmptyStateWidget(
      icon: Icons.groups_outlined,
      title: 'No community posts',
      message: 'Join groups to see posts from your communities',
      onRefresh: _loadCommunityPosts,
    );
  }

  Widget _buildErrorState(String message) {
    return EmptyStateWidget(
      icon: Icons.error_outline,
      iconColor: AppColors.errorColor(context),
      title: 'Something went wrong',
      message: message,
      onRefresh: _loadPosts,
      refreshButtonText: 'Retry',
    );
  }

  Future<void> _handleCreatePostPress() async {
    if (!AuthCapabilityHelper.hasAccess(
      context,
      (capabilities) => capabilities.canCreatePosts,
    )) {
      AuthCapabilityHelper.showLevelRestrictionDialog(
        context,
        message: 'Your account does not currently allow creating posts.',
      );
      return;
    }

    if (!_canPostByVerification) {
      context.read<PostBloc>().add(const post_events.ClearPostsEvent());
      PushNotificationBanner.show(
        messenger: ScaffoldMessenger.maybeOf(context),
        message: 'Please verify your account to create posts.',
        position: PushNotificationBannerPosition.bottom,
      );
      return;
    }

    if (_currentTabIndex == 3) {
      await _handleCommunityTabCreatePost();
    } else {
      _navigateToCreatePost();
    }
  }

  Future<void> _handleCommunityTabCreatePost() async {
    // Fetch joined communities
    List<Group> joinedGroups;
    try {
      final response = await _groupRepository.getMyGroups(
        pageNumber: 1,
        pageSize: 100,
      );
      joinedGroups = response.items.where((g) => g.isJoined).toList();
    } catch (_) {
      joinedGroups = [];
    }

    if (!mounted) return;

    if (joinedGroups.isEmpty) {
      PushNotificationBanner.show(
        messenger: ScaffoldMessenger.maybeOf(context),
        message: 'Join a community first to create a post.',
        position: PushNotificationBannerPosition.bottom,
      );
      return;
    }

    final selected = await showModalBottomSheet<Group>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _HomeCommunityPickerSheet(communities: joinedGroups),
    );

    if (selected == null || !mounted) return;

    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder:
            (_) => CreatePostPage(
              groupId: selected.id,
              groupName: selected.name,
              groupCoverPhotoFileId:
                  selected.coverPhotoUrl.trim().isNotEmpty
                      ? selected.coverPhotoUrl
                      : null,
              titleText: 'Create Community Post',
              submitLabel: 'Post to Community',
            ),
      ),
    );

    if (!mounted) return;
    if (result == CreatePostPage.startedResult) {
      PushNotificationBanner.show(
        messenger: ScaffoldMessenger.maybeOf(context),
        message: 'Uploading in progress…',
        position: PushNotificationBannerPosition.bottom,
      );
    }
  }

  Widget _buildNetworkErrorState(PostNetworkErrorState state) {
    // If we have cached posts, show them with a compact error at the top
    if (state.cachedPosts.isNotEmpty) {
      return _buildFeedList(
        posts: state.cachedPosts,
        header: NetworkErrorWidget(
          errorInfo: state.errorInfo,
          isCompact: true,
          onRetry: () => _retryLoadPosts(),
        ),
      );
    }

    // No cached posts - show full screen error
    return RefreshIndicator(
      onRefresh: _onRefresh,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: NetworkErrorWidget(
            errorInfo: state.errorInfo,
            onRetry: () => _retryLoadPosts(),
          ),
        ),
      ),
    );
  }

  Widget _buildRetryingState(PostRetryingState state) {
    final feedVideoItems = _collectVideoFeedItems(state.cachedPosts);
    return RefreshIndicator(
      onRefresh: _onRefresh,
      child: Column(
        children: [
          // Show retrying indicator
          Container(
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.blue[50],
              border: Border.all(color: Colors.blue[200]!),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Colors.blue[600]!,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Retrying... (attempt ${state.retryAttempt})',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.blue[700],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Show cached posts if available
          if (state.cachedPosts.isNotEmpty)
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.only(top: 8),
                itemCount: state.cachedPosts.length,
                addAutomaticKeepAlives: false,
                addRepaintBoundaries: true,
                addSemanticIndexes: false,
                cacheExtent: 1000.0,
                physics: const AlwaysScrollableScrollPhysics(),
                itemBuilder: (context, index) {
                  return RepaintBoundary(
                    child: PostCard(
                      key: ValueKey('post_${state.cachedPosts[index].id}'),
                      post: state.cachedPosts[index],
                      feedVideoItems: feedVideoItems,
                      showPopularAnalytics: _currentTabIndex == 2,
                      showInviteOnlyGroupHeader: _currentTabIndex == 3,
                      isVerified: _isVerified,
                      onTagTap: _handleHashtagTap,
                      onTagTapShowHeader: _revealHeader,
                    ),
                  );
                },
              ),
            )
          else
            Expanded(child: _buildSkeletonLoading()),
        ],
      ),
    );
  }

  Future<void> _retryLoadPosts() async {
    // Reset pagination and trigger posts reload based on current tab
    context.read<PostBloc>().resetPagination();

    // CRITICAL FIX: Also reload user profile to update verification status after network recovery
    await _loadUserProfile();

    final selectedIndex = _selectedFeed;
    switch (selectedIndex) {
      case 0: // Recent tab
        _loadPosts();
        break;
      case 2: // Popular tab
        _loadPopularPosts();
        break;
      case 3: // Community tab
        _loadCommunityPosts();
        break;
    }
  }
}

class _HomeCommunityPickerSheet extends StatelessWidget {
  const _HomeCommunityPickerSheet({required this.communities});
  final List<Group> communities;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.55,
      minChildSize: 0.35,
      maxChildSize: 0.85,
      expand: false,
      builder: (ctx, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: AppColors.getSurface(context),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.getDivider(context),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Post to your Community',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: communities.length,
                  itemBuilder: (context, index) {
                    final group = communities[index];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 4,
                      ),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child:
                            group.coverPhotoUrl.isNotEmpty
                                ? AppImage(
                                  containerName: 'user',
                                  fileId: group.coverPhotoUrl,
                                  width: 48,
                                  height: 48,
                                  fit: BoxFit.cover,
                                  borderRadius: 8,
                                  enableFullscreenView: false,
                                )
                                : Container(
                                  width: 48,
                                  height: 48,
                                  color: AppColors.getPrimary(
                                    context,
                                  ).withValues(alpha: 0.15),
                                  child: Icon(
                                    Icons.groups_rounded,
                                    color: AppColors.getPrimary(context),
                                    size: 26,
                                  ),
                                ),
                      ),
                      title: Text(
                        group.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppColors.getTextPrimary(context),
                        ),
                      ),
                      subtitle: Text(
                        '${group.memberCount} members',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.getTextSecondary(context),
                        ),
                      ),
                      onTap: () => Navigator.pop(context, group),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
