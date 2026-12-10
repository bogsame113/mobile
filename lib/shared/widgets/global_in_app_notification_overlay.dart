import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/app_route_tracker.dart';
import 'package:veryfyd/core/services/notification_stream_service.dart';
import 'package:veryfyd/core/utils/push_notification_banner.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/notification/bloc/notification_event.dart' as notification_events;
import 'package:veryfyd/features/notification/models/notification_model.dart';
import 'package:veryfyd/features/notification/pages/notifications_page.dart';
import 'package:veryfyd/features/notification/repositories/notification_repository.dart';
import 'package:veryfyd/features/notification/utils/notification_navigation_helper.dart';
import 'package:veryfyd/features/notification/utils/notification_presentation_helper.dart';
import 'package:veryfyd/features/post/pages/post_detail.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/group/pages/group_detail_page.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';

import '../../features/notification/bloc/notification_bloc.dart';

class GlobalInAppNotificationOverlay extends StatefulWidget {
  const GlobalInAppNotificationOverlay({
    super.key,
    required this.child,
    required this.navigatorKey,
    required this.routeTracker,
  });

  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;
  final AppRouteTracker routeTracker;

  @override
  State<GlobalInAppNotificationOverlay> createState() => _GlobalInAppNotificationOverlayState();
}

class _GlobalInAppNotificationOverlayState extends State<GlobalInAppNotificationOverlay>
    with WidgetsBindingObserver {
  late final NotificationStreamService _notificationStreamService;
  late final NotificationRepository _notificationRepository;
  final _groupRepository = GroupRepository();
  late final ProfileRepository _profileRepository;
  final NotificationNavigationHelper _navigationHelper = NotificationNavigationHelper();

  StreamSubscription<Map<String, dynamic>>? _notificationStreamSubscription;

  NotificationItem? _inAppNotification;
  bool _isInAppNotificationVisible = false;
  bool _isFetchingInAppNotificationFallback = false;
  Timer? _inAppNotificationDismissTimer;
  int _inAppNotificationVersion = 0;
  final Map<String, String?> _actorAvatarCache = {};

  /// A burst of events asks for the unread count once, not once per event.
  static const Duration _unreadRefreshSpacing = Duration(seconds: 5);
  Timer? _unreadRefreshTimer;
  bool _unreadRefreshPending = false;

  /// The latest list read for a banner, reused while it is this young and
  /// already holds the notification being shown.
  static const Duration _recentNotificationsTtl = Duration(seconds: 10);
  List<NotificationItem> _recentNotifications = const [];
  DateTime? _recentNotificationsAt;

  @override
  void initState() {
    super.initState();
    _notificationStreamService = GetIt.instance<NotificationStreamService>();
    _notificationRepository = GetIt.instance<NotificationRepository>();
    _profileRepository = GetIt.instance<ProfileRepository>();
    WidgetsBinding.instance.addObserver(this);
    _listenNotificationStream();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationStreamSubscription?.cancel();
    _inAppNotificationDismissTimer?.cancel();
    _unreadRefreshTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    // Notification sync is only meaningful for an authenticated session. During
    // unauthenticated flows (login, registration/OTP, reset-password) these
    // authenticated calls would 401 and be misread as an expired session,
    // bouncing the user to login. Mirror the isAuthenticated gate the visual
    // overlay already applies in build().
    if (context.read<AuthBloc>().state is! AuthAuthenticatedState) return;
    // Returning to the foreground: a socket suspended in the background may be
    // silently dead. Revive it immediately (rather than waiting for the
    // heartbeat watchdog) and re-sync the unread count so the bell is accurate
    // even if the connection looked alive.
    _notificationStreamService.reconnectNow();
    context.read<NotificationBloc>().add(const notification_events.RefreshUnreadCountEvent());
  }

  /// Asks for the unread count now, then at most once per
  /// [_unreadRefreshSpacing]; events arriving meanwhile share the next ask.
  void _requestUnreadRefresh() {
    if (_unreadRefreshTimer?.isActive ?? false) {
      _unreadRefreshPending = true;
      return;
    }
    context.read<NotificationBloc>().add(const notification_events.RefreshUnreadCountEvent());
    _unreadRefreshTimer = Timer(_unreadRefreshSpacing, () {
      if (!_unreadRefreshPending || !mounted) {
        _unreadRefreshPending = false;
        return;
      }
      _unreadRefreshPending = false;
      _requestUnreadRefresh();
    });
  }

  void _listenNotificationStream() {
    _notificationStreamSubscription = _notificationStreamService.notificationStream.listen(
      (data) {
        if (!mounted) return;
        _requestUnreadRefresh();
        unawaited(_handleIncomingNotification(data));
      },
      onError: (_) {
        // Stream service handles reconnect internally.
      },
    );
  }

  Future<void> _handleIncomingNotification(Map<String, dynamic> eventData) async {
    final notification = _parseNotificationFromEvent(eventData);
    if (notification != null) {
      final enriched = await _resolveBannerNotification(notification);
      final withActorDetails = await _resolveActorDetails(enriched);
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

  NotificationItem? _parseNotificationFromEvent(Map<String, dynamic> eventData) {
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
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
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

  Future<List<NotificationItem>> _fetchRecentNotifications({String? mustContainId}) async {
    final readAt = _recentNotificationsAt;
    if (mustContainId != null &&
        mustContainId.isNotEmpty &&
        readAt != null &&
        DateTime.now().difference(readAt) < _recentNotificationsTtl &&
        _recentNotifications.any((item) => item.id.trim() == mustContainId)) {
      return _recentNotifications;
    }

    try {
      final response = await _notificationRepository.getNotifications(page: 1, pageSize: 20);
      _recentNotifications = response.items;
      _recentNotificationsAt = DateTime.now();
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
    return normalized.isEmpty || normalized == 'unknown user' || normalized == 'unknown';
  }

  bool _needsBannerEnrichment(NotificationItem notification) {
    if (_isUnknownActorName(notification.actor.fullName)) return true;

    final displayText = notification.displayText.trim();
    final message = notification.message.trim();
    return displayText.isEmpty && message.isEmpty;
  }

  Future<NotificationItem> _resolveBannerNotification(NotificationItem incoming) async {
    if (!_needsBannerEnrichment(incoming)) return incoming;

    final incomingId = incoming.id.trim();
    final recent = await _fetchRecentNotifications(mustContainId: incomingId);
    if (recent.isEmpty) return incoming;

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

  Future<NotificationItem> _resolveActorDetails(NotificationItem notification) async {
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
      final fetchedAvatar = _normalizedAvatarOrEmpty(actorProfile?.profile?.profilePic);
      final fetchedName = _normalizedNameOrFallback(
        '${actorProfile?.firstName ?? ''} ${actorProfile?.lastName ?? ''}'.trim(),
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

    final currentId = _inAppNotification?.id.trim();
    final incomingId = notification.id.trim();
    if (_isInAppNotificationVisible && incomingId.isNotEmpty && currentId == incomingId) {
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
    _inAppNotificationDismissTimer = Timer(const Duration(seconds: 5), _hideInAppNotification);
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

  String? _extractPostId(NotificationItem notification) {
    return NotificationNavigationHelper.extractPostId(notification);
  }

  bool _isMentionNotification(NotificationItem notification) {
    return NotificationNavigationHelper.isMentionNotification(notification);
  }

  bool _isReplyMentionNotification(NotificationItem notification) {
    if (!_isMentionNotification(notification)) return false;

    final type = notification.type.toLowerCase();
    final contentType = notification.content?.type.toLowerCase() ?? '';
    final text = '${notification.message} ${notification.displayText}'.toLowerCase();

    return type.contains('reply') ||
        contentType.contains('reply') ||
        text.contains('reply to comment') ||
        text.contains('replied');
  }

  bool _isCommentMentionNotification(NotificationItem notification) {
    if (!_isMentionNotification(notification)) return false;
    if (_isReplyMentionNotification(notification)) return false;

    final type = notification.type.toLowerCase();
    final contentType = notification.content?.type.toLowerCase() ?? '';
    final text = '${notification.message} ${notification.displayText}'.toLowerCase();

    return type.contains('comment') || contentType.contains('comment') || text.contains('comment');
  }

  bool _isCommentNotification(NotificationItem notification) {
    if (_isMentionNotification(notification)) return false;
    return NotificationNavigationHelper.isCommentNotification(notification);
  }

  Future<bool> _ensurePostAvailable(String postId, ScaffoldMessengerState? messenger) async {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) return false;

    try {
      final postRepository = PostRepository(apiClient: ApiClient.shared());
      await postRepository.getPostById(normalizedPostId);
      return true;
    } catch (_) {
      PushNotificationBanner.show(messenger: messenger, message: 'Post is unavailable');
      return false;
    }
  }

  Future<void> _onInAppNotificationTap(NotificationItem notification) async {
    _hideInAppNotification();

    if (!mounted) return;
    if (!notification.isRead && notification.id.trim().isNotEmpty) {
      context.read<NotificationBloc>().add(
        notification_events.MarkNotificationReadEvent(notification.id),
      );
    }

    final navigator = widget.navigatorKey.currentState;
    final navContext = widget.navigatorKey.currentContext;
    if (navigator == null || navContext == null) return;
    final scaffoldMessenger = ScaffoldMessenger.maybeOf(navContext);
    final isVerified = Provider.of<UserProvider>(navContext, listen: false).user.isVerified;

    if (NotificationNavigationHelper.opensCommunityJoinRequests(notification)) {
      await _openCommunityNotification(
        navigator,
        scaffoldMessenger,
        notification,
        openPendingJoinRequestsOnLoad: true,
      );
      return;
    }

    if (NotificationNavigationHelper.opensCommunityPendingPosts(notification)) {
      await _openCommunityNotification(
        navigator,
        scaffoldMessenger,
        notification,
        openPendingPostsOnLoad: true,
      );
      return;
    }

    if (NotificationNavigationHelper.opensCommunityDetail(notification)) {
      await _openCommunityNotification(
        navigator,
        scaffoldMessenger,
        notification,
      );
      return;
    }

    final isMentionNotification = _isMentionNotification(notification);
    final isCommentNotification = _isCommentNotification(notification);

    if (isMentionNotification || isCommentNotification) {
      final target = await _navigationHelper.resolveTarget(notification);
      if (target != null) {
        final canOpenPost = await _ensurePostAvailable(target.postId, scaffoldMessenger);
        if (!canOpenPost) return;
        await navigator.push(
          MaterialPageRoute(
            builder:
                (_) => PostDetailPage(
                  postId: target.postId,
                  isVerified: isVerified,
                  openCommentsSheetOnLoad:
                      target.focusCommentId != null && target.focusCommentId!.isNotEmpty,
                  focusCommentId: target.focusCommentId,
                  focusReplyId: target.focusReplyId,
                ),
          ),
        );
        return;
      }
    }

    final postId = _extractPostId(notification);
    if (postId != null && postId.isNotEmpty) {
      final canOpenPost = await _ensurePostAvailable(postId, scaffoldMessenger);
      if (!canOpenPost) return;
      await navigator.push(
        MaterialPageRoute(
          builder:
              (_) => PostDetailPage(
                postId: postId,
                isVerified: isVerified,
                openCommentsSheetOnLoad: isCommentNotification,
              ),
        ),
      );
      return;
    }

    await navigator.push(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/notifications'),
        builder: (_) => const NotificationsPage(),
      ),
    );
  }

  Future<void> _openCommunityNotification(
    NavigatorState navigator,
    ScaffoldMessengerState? messenger,
    NotificationItem notification, {
    bool openPendingJoinRequestsOnLoad = false,
    bool openPendingPostsOnLoad = false,
  }) async {
    final communityId =
        NotificationNavigationHelper.extractCommunityId(notification)?.trim() ??
        '';
    if (communityId.isEmpty) {
      PushNotificationBanner.show(
        messenger: messenger,
        message: 'Community is unavailable',
      );
      return;
    }

    try {
      final group = await _groupRepository.getGroupById(communityId);
      await navigator.push(
        MaterialPageRoute(
          builder: (_) => GroupDetailPage(
            group: group,
            openPendingJoinRequestsOnLoad: openPendingJoinRequestsOnLoad,
            openPendingPostsOnLoad: openPendingPostsOnLoad,
          ),
        ),
      );
    } catch (_) {
      PushNotificationBanner.show(
        messenger: messenger,
        message: 'Community is unavailable',
      );
    }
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
    if (NotificationPresentationHelper.isHighPriorityCommunityNotification(
      notification,
    )) {
      return NotificationPresentationHelper.buildPrimaryText(notification);
    }

    final notificationType = notification.type.toLowerCase().trim();
    final text = '${notification.message} ${notification.displayText}'.toLowerCase();

    final isMention = _isMentionNotification(notification);
    if (isMention) {
      if (_isReplyMentionNotification(notification)) {
        return 'mentioned you in a reply';
      }
      if (_isCommentMentionNotification(notification)) {
        return 'mentioned you in a comment';
      }
      return 'mentioned you in a post';
    }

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
    final normalizedProfilePic = ImageRepository.sanitizeImageReference(profilePic);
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
            border: Border.all(color: Colors.white.withValues(alpha: 0.08), width: 1),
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

  bool _isAuthRoute(String? routeName) {
    return routeName == '/login' || routeName == '/register' || routeName == '/reset-password';
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      buildWhen: (previous, current) => previous.runtimeType != current.runtimeType,
      builder: (context, authState) {
        final isAuthenticated = authState is AuthAuthenticatedState;
        return ValueListenableBuilder<String?>(
          valueListenable: widget.routeTracker.currentRouteName,
          builder: (context, currentRouteName, _) {
            final canShowOverlay = isAuthenticated && !_isAuthRoute(currentRouteName);
            return Stack(
              children: [
                widget.child,
                if (canShowOverlay && _inAppNotification != null)
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 8 + MediaQuery.of(context).padding.bottom,
                    child: IgnorePointer(
                      ignoring: !_isInAppNotificationVisible,
                      child: AnimatedSlide(
                        key: ValueKey(
                          'global_in_app_notification_${_inAppNotificationVersion}_${_inAppNotification!.id}',
                        ),
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        offset: _isInAppNotificationVisible ? Offset.zero : const Offset(0, 0.32),
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 220),
                          opacity: _isInAppNotificationVisible ? 1 : 0,
                          child: _buildInAppNotificationBanner(_inAppNotification!),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
