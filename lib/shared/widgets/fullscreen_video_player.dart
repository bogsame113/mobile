import 'package:veryfyd/core/utils/pulse_animation.dart';
import 'package:veryfyd/shared/widgets/account_display_name.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:collection';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/runtime_flags.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/services/reported_content_visibility_service.dart';
import 'package:veryfyd/core/utils/push_notification_banner.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/utils/auth_capability_helper.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_state.dart';
import 'package:veryfyd/features/comment/widgets/comments_bottom_sheet.dart';
import 'package:veryfyd/features/notification/bloc/notification_bloc.dart';
import 'package:veryfyd/features/notification/bloc/notification_state.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/post_engagement_model.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/pages/hashtag_posts_page.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/utils/hashtag_utils.dart';
import 'package:veryfyd/features/post/widgets/share_to_feed_sheet.dart';
import 'package:veryfyd/features/profile/pages/user_profile_view.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';
import 'package:veryfyd/features/reaction/widgets/new_animated_reaction/new_animated_reaction_button.dart';
import 'package:veryfyd/shared/media/repositories/multimedia_repository.dart';
import 'package:veryfyd/shared/media/video_init_gate.dart';
import 'package:veryfyd/features/connection/services/connections_cache.dart';
import 'package:veryfyd/shared/media/playback_buffering_gate.dart';
import 'package:veryfyd/shared/media/tree_safe.dart';
import 'package:veryfyd/shared/media/playback_poll_schedule.dart';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:veryfyd/shared/media/video_pool_release.dart';
import 'package:veryfyd/shared/media/video_time_format.dart';
import 'package:veryfyd/shared/widgets/gold_progress_bar.dart';
import 'package:veryfyd/shared/widgets/video_poster.dart';
import 'package:veryfyd/shared/widgets/video_transport_controls.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';
import 'package:veryfyd/core/services/global_route_observer.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';
import 'package:veryfyd/shared/widgets/report_bottom_sheet.dart';
import 'package:veryfyd/shared/widgets/report_result_dialog.dart';
import 'package:video_player/video_player.dart';

/// One page of the Popular list behind the fullscreen player. The server's
/// default window is only the last 7 days (a handful of videos on a quiet
/// week), so the player asks for all of them and stays bounded by its own
/// page and video caps instead.
Future<PaginatedPostsResponse> loadFullscreenPopularVideoFeedPage(
  PostRepository repository,
  int pageNumber,
  int pageSize,
) {
  return repository.getPopularPostsPaginated(
    pageNumber,
    pageSize,
    timeRange: 'all',
  );
}

class FullScreenVideoPlayer extends StatefulWidget {
  final String videoUrl;
  final List<VideoFeedItem> videoFeedItems;
  final bool hydrateWithGlobalFeed;
  final VideoPlayerController? initialVideoController;

  // Legacy fallback support for existing callers that still pass only IDs.
  final List<String> videoFileIds;
  final String? currentVideoFileId;
  final String containerName;

  const FullScreenVideoPlayer({
    super.key,
    required this.videoUrl,
    this.videoFeedItems = const [],
    this.hydrateWithGlobalFeed = true,
    this.initialVideoController,
    this.videoFileIds = const [],
    this.currentVideoFileId,
    this.containerName = 'user',
  });

  @override
  State<FullScreenVideoPlayer> createState() => _FullscreenVideoViewerState();
}

enum _FullscreenFeedTab { connection, popular }

class _CachedFullscreenVideoController {
  final VideoPlayerController controller;
  final DateTime storedAt;

  const _CachedFullscreenVideoController({
    required this.controller,
    required this.storedAt,
  });
}

class _FullscreenVideoControllerCache {
  static const int _maxEntries = 6;
  static const Duration _maxAge = Duration(minutes: 10);
  static final LinkedHashMap<String, _CachedFullscreenVideoController>
  _entries = LinkedHashMap<String, _CachedFullscreenVideoController>();
  static final Map<String, Completer<void>> _warmingKeys =
      <String, Completer<void>>{};

  static VideoPlayerController? take(String key) {
    _evictExpiredEntries();
    final cached = _entries.remove(key);
    if (cached == null) return null;
    if (!_isReusable(cached.controller) ||
        !_isPlayableController(cached.controller)) {
      _disposeQuietly(cached.controller);
      return null;
    }
    return cached.controller;
  }

  static void store(String key, VideoPlayerController controller) {
    // Any initialized source is kept, HLS or the direct preview that plays
    // while HLS is still being prepared; otherwise a video that was already
    // watched would load again on the next visit.
    if (!_isReusable(controller) || !_isPlayableController(controller)) {
      _disposeQuietly(controller);
      return;
    }
    _FullscreenPoolMemoryGuard.ensureRegistered();

    _evictExpiredEntries();
    _disposeQuietly(_entries.remove(key)?.controller);
    _entries[key] = _CachedFullscreenVideoController(
      controller: controller,
      storedAt: DateTime.now(),
    );
    _trimOverflow();
  }

  static bool contains(String key) {
    _evictExpiredEntries();
    final cached = _entries[key];
    if (cached == null) return false;
    if (!_isReusable(cached.controller) ||
        !_isPlayableController(cached.controller)) {
      _disposeQuietly(_entries.remove(key)?.controller);
      return false;
    }
    return true;
  }

  static bool beginWarmup(String key) {
    if (_warmingKeys.containsKey(key)) return false;
    _warmingKeys[key] = Completer<void>();
    return true;
  }

  static Future<void> waitForWarmup(
    String key, {
    Duration timeout = const Duration(milliseconds: 900),
  }) async {
    final completer = _warmingKeys[key];
    if (completer == null) return;
    try {
      await completer.future.timeout(timeout);
    } catch (_) {
      // Timeout or failed warmup should fall back to the normal init path.
    }
  }

  static void endWarmup(String key) {
    final completer = _warmingKeys.remove(key);
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  static void _trimOverflow() {
    while (_entries.length > _maxEntries) {
      final oldestKey = _entries.keys.first;
      _disposeQuietly(_entries.remove(oldestKey)?.controller);
    }
  }

  static void _evictExpiredEntries() {
    final now = DateTime.now();
    final expiredKeys = _entries.entries
        .where((entry) => now.difference(entry.value.storedAt) > _maxAge)
        .map((entry) => entry.key)
        .toList(growable: false);

    for (final key in expiredKeys) {
      _disposeQuietly(_entries.remove(key)?.controller);
    }
  }

  static bool _isReusable(VideoPlayerController controller) {
    try {
      return controller.value.isInitialized;
    } catch (_) {
      return false;
    }
  }

  static bool _isPlayableController(VideoPlayerController controller) {
    return controller.dataSource.trim().isNotEmpty;
  }

  /// Disposes every parked controller (memory pressure / app going away).
  static void clear() {
    final controllers = _entries.values
        .map((entry) => entry.controller)
        .toList(growable: false);
    _entries.clear();
    controllers.forEach(_disposeQuietly);
  }

  static void _disposeQuietly(VideoPlayerController? controller) {
    if (controller == null) return;
    try {
      controller.pause();
    } catch (_) {}
    try {
      controller.dispose();
    } catch (_) {}
  }
}

/// Gives parked fullscreen players back when the system is short of memory,
/// like the feed pool does; the next visit simply loads again.
class _FullscreenPoolMemoryGuard with WidgetsBindingObserver {
  _FullscreenPoolMemoryGuard._();

  static final _FullscreenPoolMemoryGuard _instance =
      _FullscreenPoolMemoryGuard._();
  static bool _registered = false;

  static void ensureRegistered() {
    VideoPoolRelease.register(_FullscreenVideoControllerCache.clear);
    if (_registered) return;
    try {
      WidgetsBinding.instance.addObserver(_instance);
      _registered = true;
    } catch (_) {
      // No binding yet (very early start, some tests): try again next time.
    }
  }

  @override
  void didHaveMemoryPressure() {
    _FullscreenVideoControllerCache.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      _FullscreenVideoControllerCache.clear();
    }
  }
}

class _FullscreenWarmupTarget {
  final String? fileId;
  final String? preferredVideoUrl;

  const _FullscreenWarmupTarget({this.fileId, this.preferredVideoUrl});
}

String _buildFullscreenVideoControllerCacheKey({
  required String containerName,
  String? fileId,
  String? videoUrl,
}) {
  final normalizedContainer = containerName.trim();
  final normalizedFileId = fileId?.trim() ?? '';
  if (normalizedContainer.isEmpty) return '';
  if (normalizedFileId.isNotEmpty) {
    return '$normalizedContainer/file:$normalizedFileId';
  }
  final normalizedVideoUrl = videoUrl?.trim() ?? '';
  if (normalizedVideoUrl.isNotEmpty) {
    return '$normalizedContainer/url:$normalizedVideoUrl';
  }
  return '';
}

bool _isDirectFullscreenVideoUrl(String value) {
  final normalized = value.trim().toLowerCase();
  return normalized.startsWith('http://') || normalized.startsWith('https://');
}

List<VideoFeedItem> _normalizeFullscreenWarmupFeedItems(
  List<VideoFeedItem> items,
) {
  final seen = <String>{};
  final normalized = <VideoFeedItem>[];

  for (final item in items) {
    final fileId = item.fileId.trim();
    if (fileId.isEmpty || !seen.add(fileId)) continue;
    normalized.add(
      VideoFeedItem(
        fileId: fileId,
        postId:
            item.postId?.trim().isEmpty == true ? null : item.postId?.trim(),
        groupId:
            item.groupId?.trim().isEmpty == true ? null : item.groupId?.trim(),
        authorId:
            item.authorId?.trim().isEmpty == true
                ? null
                : item.authorId?.trim(),
        authorFullName:
            item.authorFullName?.trim().isEmpty == true
                ? null
                : item.authorFullName?.trim(),
        authorNickname: item.authorNickname,
        authorUseNickname: item.authorUseNickname,
        authorProfilePicFileId:
            item.authorProfilePicFileId?.trim().isEmpty == true
                ? null
                : item.authorProfilePicFileId?.trim(),
        postContent:
            item.postContent?.trim().isEmpty == true
                ? null
                : item.postContent?.trim(),
        commentCount: item.commentCount,
        shareCount: item.shareCount,
        viewCount: item.viewCount,
        authorUserLevel: item.authorUserLevel,
      ),
    );
  }

  return normalized;
}

bool _matchesFullscreenWarmupItem(
  VideoFeedItem item, {
  required String currentVideoUrl,
  required String currentVideoFileId,
}) {
  final itemFileId = item.fileId.trim();
  if (itemFileId.isEmpty) return false;
  if (currentVideoFileId.isNotEmpty && itemFileId == currentVideoFileId) {
    return true;
  }
  return currentVideoUrl.isNotEmpty && itemFileId == currentVideoUrl;
}

Future<String?> _resolveFullscreenWarmupUrl(
  _FullscreenWarmupTarget target, {
  required String containerName,
}) async {
  final preferredVideoUrl = target.preferredVideoUrl?.trim() ?? '';
  if (preferredVideoUrl.isNotEmpty &&
      VideoStreamSupport.isHlsReference(preferredVideoUrl)) {
    return preferredVideoUrl;
  }

  final fileId = target.fileId?.trim() ?? '';
  if (fileId.isEmpty) return null;
  if (_isDirectFullscreenVideoUrl(fileId)) {
    if (!VideoStreamSupport.isHlsReference(fileId)) {
      return null;
    }
    return fileId;
  }

  final multimediaRepository = MultimediaRepository();
  try {
    final resolvedUrl = await multimediaRepository
        .resolveVideoPlaybackUrl(containerName, fileId)
        .timeout(const Duration(seconds: 35));
    if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
      return resolvedUrl;
    }
  } catch (_) {
    return null;
  }

  return null;
}

Future<void> _prewarmFullscreenVideoTarget(
  _FullscreenWarmupTarget target, {
  required String containerName,
}) async {
  final cacheKey = _buildFullscreenVideoControllerCacheKey(
    containerName: containerName,
    fileId: target.fileId,
    videoUrl: target.preferredVideoUrl,
  );
  if (cacheKey.isEmpty || _FullscreenVideoControllerCache.contains(cacheKey)) {
    return;
  }
  if (!_FullscreenVideoControllerCache.beginWarmup(cacheKey)) {
    return;
  }

  try {
    final resolvedUrl = await _resolveFullscreenWarmupUrl(
      target,
      containerName: containerName,
    );
    if (resolvedUrl == null || resolvedUrl.isEmpty) return;

    final videoUri = VideoStreamSupport.tryParsePlayableVideoUri(resolvedUrl);
    if (videoUri == null) return;

    try {
      final controller =
          await VideoStreamSupport.createAndInitializeNetworkController(
            videoUri,
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
          );

      controller
        ..setLooping(false)
        ..setVolume(0)
        ..pause();
      _FullscreenVideoControllerCache.store(cacheKey, controller);
    } catch (_) {
      // Best-effort warmup only.
    }
  } finally {
    _FullscreenVideoControllerCache.endWarmup(cacheKey);
  }
}

Future<void> prewarmFullscreenVideoFeed({
  required String containerName,
  List<VideoFeedItem> videoFeedItems = const [],
  String? currentVideoFileId,
  String? currentVideoUrl,
  int preloadAheadCount = 2,
  Duration currentVideoWarmupBudget = const Duration(milliseconds: 900),
}) async {
  final normalizedContainerName = containerName.trim();
  if (normalizedContainerName.isEmpty) return;

  final normalizedCurrentFileId = currentVideoFileId?.trim() ?? '';
  final normalizedCurrentUrl = currentVideoUrl?.trim() ?? '';
  final normalizedItems = _normalizeFullscreenWarmupFeedItems(videoFeedItems);

  final startIndex = normalizedItems.indexWhere(
    (item) => _matchesFullscreenWarmupItem(
      item,
      currentVideoUrl: normalizedCurrentUrl,
      currentVideoFileId: normalizedCurrentFileId,
    ),
  );
  final safeStartIndex =
      normalizedItems.isEmpty
          ? -1
          : math.min(
            math.max(startIndex >= 0 ? startIndex : 0, 0),
            normalizedItems.length - 1,
          );

  final targets = <_FullscreenWarmupTarget>[];
  if (safeStartIndex >= 0) {
    final endIndex = math.min(
      normalizedItems.length,
      safeStartIndex + preloadAheadCount + 1,
    );
    for (var index = safeStartIndex; index < endIndex; index++) {
      final item = normalizedItems[index];
      final itemFileId = item.fileId.trim();
      final preferredVideoUrl =
          index == safeStartIndex &&
                  _matchesFullscreenWarmupItem(
                    item,
                    currentVideoUrl: normalizedCurrentUrl,
                    currentVideoFileId: normalizedCurrentFileId,
                  ) &&
                  normalizedCurrentUrl.isNotEmpty
              ? normalizedCurrentUrl
              : null;
      targets.add(
        _FullscreenWarmupTarget(
          fileId: itemFileId.isEmpty ? null : itemFileId,
          preferredVideoUrl: preferredVideoUrl,
        ),
      );
    }
  } else if (normalizedCurrentFileId.isNotEmpty ||
      normalizedCurrentUrl.isNotEmpty) {
    targets.add(
      _FullscreenWarmupTarget(
        fileId:
            normalizedCurrentFileId.isNotEmpty ? normalizedCurrentFileId : null,
        preferredVideoUrl:
            normalizedCurrentUrl.isNotEmpty ? normalizedCurrentUrl : null,
      ),
    );
  }

  if (targets.isEmpty) return;

  await _prewarmFullscreenVideoTarget(
    targets.first,
    containerName: normalizedContainerName,
  ).timeout(currentVideoWarmupBudget, onTimeout: () {});

  for (final target in targets.skip(1)) {
    unawaited(
      _prewarmFullscreenVideoTarget(
        target,
        containerName: normalizedContainerName,
      ),
    );
  }
}

class _FullscreenVideoViewerState extends State<FullScreenVideoPlayer>
    with SingleTickerProviderStateMixin {
  static final Map<_FullscreenFeedTab, List<VideoFeedItem>>
  _cachedVideoFeedItemsByTab = <_FullscreenFeedTab, List<VideoFeedItem>>{};
  static final Map<_FullscreenFeedTab, DateTime> _cachedVideoFeedAtByTab =
      <_FullscreenFeedTab, DateTime>{};
  static const Duration _videoFeedCacheTtl = Duration(minutes: 2);
  static const int _preloadAheadCount = 3;

  final Set<String> _requestingUserIds = <String>{};
  final Set<String> _requestedUserIds = <String>{};
  // Id of each pending request sent by this user, keyed by receiver, to cancel it.
  final Map<String, String> _pendingRequestIdByUserId = <String, String>{};
  final Set<String> _connectedUserIds = <String>{};
  final Map<String, VideoPlayerController> _preloadedVideoControllers =
      <String, VideoPlayerController>{};
  final Set<String> _preloadingVideoKeys = <String>{};
  final MultimediaRepository _multimediaRepository = MultimediaRepository();
  final PostRepository _postRepository = PostRepository();

  PageController? _pageController;
  List<_FullscreenVideoItem> _videoItems = const [];
  int _currentIndex = 0;
  int _videoPrepareToken = 0;

  bool _isPreparingFeed = true;
  bool _isLoadingConnectedUsers = false;
  String _currentUserId = '';
  String? _preparedForUserId;
  bool _isCurrentUserVerified = false;
  // Popular is the only feed offered; the Connections feed has no tab.
  _FullscreenFeedTab _selectedFeedTab = _FullscreenFeedTab.popular;
  bool _hasUserSwitchedTabs = false;
  double _horizontalDragDistance = 0;
  final Map<String, String?> _currentReactionsByPostId = <String, String?>{};
  final Set<String> _loadingReactionPostIds = <String>{};
  final Map<String, int> _reactionCountsByPostId = <String, int>{};
  final Set<String> _loadingReactionCountPostIds = <String>{};
  final Map<String, int> _commentCountsByPostId = <String, int>{};
  final Map<String, int> _shareCountsByPostId = <String, int>{};
  final Map<String, int> _viewCountsByPostId = <String, int>{};
  bool _isNavigatingToProfile = false;
  bool _immersiveApplied = false;
  // Height of the author/caption block; the action rail stays above it.
  double _bottomOverlayHeight = 0;
  bool _isNavigatingToNotifications = false;
  bool _isAutoAdvancingVideo = false;
  bool _isCommentSheetOpen = false;
  bool _isCaptionExpanded = false;
  late final AnimationController _notificationHeartbeatController;

  bool get _canReactAndComment => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canCommentAndReact,
  );

  bool get _canShare => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canLikeAndShare,
  );

  bool get _canViewOwnProfile => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canViewOwnProfile,
  );

  bool get _canViewOtherProfiles => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canViewOtherProfiles,
  );

  bool get _canReportAndBlock => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canBlockAndReport,
  );

  void _showCapabilityMessage(String message) {
    AuthCapabilityHelper.showLevelRestrictionDialog(context, message: message);
  }

  @override
  void initState() {
    super.initState();
    // Popular is the only feed offered, whichever screen opened this one.
    _selectedFeedTab = _FullscreenFeedTab.popular;
    _notificationHeartbeatController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    unawaited(_loadConnectedUserIds());
    // Set before didChangeDependencies runs: the shared pending list is keyed
    // by this id and only counts requests this user sent.
    _currentUserId =
        Provider.of<UserProvider>(context, listen: false).user.id?.trim() ?? '';
    unawaited(_loadPendingOutgoingRequests());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<ReactionBloc>().add(const LoadNewAvailableReactionsEvent());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final user = Provider.of<UserProvider>(context).user;
    final nextUserId = user.id?.trim() ?? '';
    final shouldPrepareForUser = _preparedForUserId != nextUserId;
    if (_currentUserId != nextUserId) {
      _commentCountsByPostId.clear();
    }
    _currentUserId = nextUserId;
    _isCurrentUserVerified = user.isVerified;
    if (shouldPrepareForUser) {
      _preparedForUserId = nextUserId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _currentUserId != nextUserId) return;
        _prepareVideoFeed();
      });
    }
  }

  @override
  void didUpdateWidget(covariant FullScreenVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldReloadFeed =
        oldWidget.videoUrl != widget.videoUrl ||
        oldWidget.containerName != widget.containerName ||
        oldWidget.hydrateWithGlobalFeed != widget.hydrateWithGlobalFeed ||
        oldWidget.currentVideoFileId != widget.currentVideoFileId ||
        !listEquals(oldWidget.videoFileIds, widget.videoFileIds) ||
        !listEquals(oldWidget.videoFeedItems, widget.videoFeedItems);

    if (shouldReloadFeed) {
      setState(() => _isPreparingFeed = true);
      _prepareVideoFeed();
    }
  }

  Future<void> _prepareVideoFeed({
    bool includeCurrentVideoInHydratedFeed = true,
    bool forceRefresh = false,
  }) async {
    final token = ++_videoPrepareToken;
    final tabAtStart = _selectedFeedTab;

    final sourceItems = _collectSourceItemsForTab(tabAtStart);
    final currentVideoUrl = widget.videoUrl.trim();
    final currentVideoFileId = widget.currentVideoFileId?.trim();
    final provisionalSourceItems =
        includeCurrentVideoInHydratedFeed
            ? _ensureCurrentVideoPresent(
              sourceItems,
              currentVideoUrl: currentVideoUrl,
              currentVideoFileId: currentVideoFileId,
            )
            : sourceItems;
    final initialItems = _filterReportedVideoItems(
      _buildProvisionalItems(
        provisionalSourceItems,
        currentVideoUrl: currentVideoUrl,
        currentVideoFileId: currentVideoFileId,
      ),
    );
    final initialIndex = _indexOfCurrentResolvedItem(
      initialItems,
      currentVideoUrl: currentVideoUrl,
      currentVideoFileId: currentVideoFileId,
    );

    if (!mounted ||
        token != _videoPrepareToken ||
        tabAtStart != _selectedFeedTab) {
      return;
    }

    final safeInitialIndex = _clampVideoIndex(
      initialIndex,
      initialItems.length,
    );

    _pageController?.dispose();
    setState(() {
      _videoItems = initialItems;
      _currentIndex = safeInitialIndex;
      _isCaptionExpanded = false;
      _pageController = PageController(initialPage: safeInitialIndex);
      _isPreparingFeed = initialItems.isEmpty;
    });
    final initialPostId =
        initialItems.isNotEmpty
            ? initialItems[safeInitialIndex].postId?.trim() ?? ''
            : '';
    _ensureCurrentReactionLoaded(initialPostId);
    _ensureReactionCountLoaded(initialPostId);
    _schedulePreloadUpcomingVideos(safeInitialIndex);

    unawaited(
      _hydrateVideoFeedInBackground(
        token: token,
        selectedTab: tabAtStart,
        sourceItems: sourceItems,
        currentVideoUrl: currentVideoUrl,
        currentVideoFileId: currentVideoFileId,
        includeCurrentVideoInHydratedFeed: includeCurrentVideoInHydratedFeed,
        forceRefresh: forceRefresh,
      ),
    );
  }

  Future<void> _hydrateVideoFeedInBackground({
    required int token,
    required _FullscreenFeedTab selectedTab,
    required List<VideoFeedItem> sourceItems,
    required String currentVideoUrl,
    required String? currentVideoFileId,
    required bool includeCurrentVideoInHydratedFeed,
    bool forceRefresh = false,
  }) async {
    // The list is applied once the first page is in, and again when the rest
    // is: waiting for every page left only the few caller videos on screen.
    var appliedSeq = 0;
    Future<void> apply(List<VideoFeedItem> tabFeedItems, int seq) async {
      List<VideoFeedItem> mergedFeedItems = sourceItems;
      if (!mounted ||
          token != _videoPrepareToken ||
          selectedTab != _selectedFeedTab) {
        return;
      }
      if (_hasUserSwitchedTabs) {
        // After explicit tab switch, only the selected tab's feed is shown, so
        // the previous tab's videos never stay in this list (an empty tab shows
        // as empty).
        mergedFeedItems = tabFeedItems;
      } else if (tabFeedItems.isNotEmpty) {
        mergedFeedItems = _mergeFeedItems(sourceItems, tabFeedItems);
      }
      if (!mounted ||
          token != _videoPrepareToken ||
          selectedTab != _selectedFeedTab) {
        return;
      }

      final hydratedItems =
          includeCurrentVideoInHydratedFeed
              ? _ensureCurrentVideoPresent(
                mergedFeedItems,
                currentVideoUrl: currentVideoUrl,
                currentVideoFileId: currentVideoFileId,
              )
              : mergedFeedItems;
      final resolvedItems = _filterReportedVideoItems(
        await _resolveVideoItems(hydratedItems, token: token),
      );
      if (!mounted ||
          token != _videoPrepareToken ||
          selectedTab != _selectedFeedTab ||
          seq != appliedSeq) {
        return;
      }
      if (resolvedItems.isEmpty) {
        setState(() {
          _videoItems = const [];
          _currentIndex = 0;
          _isPreparingFeed = false;
        });
        return;
      }

      final activeItem = _currentVideoItem;
      final activeFileId = activeItem?.fileId?.trim() ?? '';
      final activeVideoUrl = activeItem?.videoUrl?.trim() ?? '';

      var nextIndex = -1;
      if (activeFileId.isNotEmpty || activeVideoUrl.isNotEmpty) {
        nextIndex = resolvedItems.indexWhere((item) {
          final itemFileId = item.fileId?.trim() ?? '';
          final itemVideoUrl = item.videoUrl?.trim() ?? '';
          if (activeFileId.isNotEmpty && itemFileId == activeFileId) {
            return true;
          }
          if (activeVideoUrl.isNotEmpty && itemVideoUrl == activeVideoUrl) {
            return true;
          }
          return false;
        });
      }

      if (nextIndex < 0) {
        nextIndex = _indexOfCurrentResolvedItem(
          resolvedItems,
          currentVideoUrl: currentVideoUrl,
          currentVideoFileId: currentVideoFileId,
        );
      }

      if (nextIndex < 0 && _hasUserSwitchedTabs && tabFeedItems.isNotEmpty) {
        nextIndex = 0;
      }

      nextIndex = _clampVideoIndex(
        nextIndex >= 0 ? nextIndex : _currentIndex,
        resolvedItems.length,
      );

      setState(() {
        _videoItems = resolvedItems;
        _currentIndex = nextIndex;
        _isPreparingFeed = false;
      });
      final pageController = _pageController;
      if (pageController != null && pageController.hasClients) {
        final currentPage = pageController.page?.round() ?? _currentIndex;
        if (currentPage != nextIndex) {
          pageController.jumpToPage(nextIndex);
        }
      }

      if (nextIndex >= 0 && nextIndex < resolvedItems.length) {
        _ensureCurrentReactionLoaded(resolvedItems[nextIndex].postId ?? '');
        _ensureReactionCountLoaded(resolvedItems[nextIndex].postId ?? '');
        _schedulePreloadUpcomingVideos(nextIndex);
      }
    }

    final tabFeedItems = await _fetchVideoFeedItemsForTab(
      selectedTab,
      forceRefresh: forceRefresh,
      onFirstPage: (firstPage) {
        if (!mounted || token != _videoPrepareToken) return;
        unawaited(apply(firstPage, ++appliedSeq));
      },
    );
    if (!mounted ||
        token != _videoPrepareToken ||
        selectedTab != _selectedFeedTab) {
      return;
    }
    await apply(tabFeedItems, ++appliedSeq);
  }

  List<VideoFeedItem> _ensureCurrentVideoPresent(
    List<VideoFeedItem> items, {
    required String currentVideoUrl,
    required String? currentVideoFileId,
  }) {
    if (_indexOfCurrentFeedItem(
          items,
          currentVideoUrl: currentVideoUrl,
          currentVideoFileId: currentVideoFileId,
        ) >=
        0) {
      return items;
    }

    final fallbackId =
        currentVideoFileId != null && currentVideoFileId.isNotEmpty
            ? currentVideoFileId
            : currentVideoUrl;
    if (fallbackId.isEmpty) return items;

    return [VideoFeedItem(fileId: fallbackId), ...items];
  }

  int _indexOfCurrentFeedItem(
    List<VideoFeedItem> items, {
    required String currentVideoUrl,
    required String? currentVideoFileId,
  }) {
    for (var index = 0; index < items.length; index++) {
      if (_matchesCurrentFeedItem(
        items[index],
        currentVideoUrl: currentVideoUrl,
        currentVideoFileId: currentVideoFileId,
      )) {
        return index;
      }
    }

    return -1;
  }

  bool _matchesCurrentFeedItem(
    VideoFeedItem item, {
    required String currentVideoUrl,
    required String? currentVideoFileId,
  }) {
    final itemFileId = item.fileId.trim();
    if (itemFileId.isEmpty) return false;

    final normalizedCurrentFileId = currentVideoFileId?.trim() ?? '';
    if (normalizedCurrentFileId.isNotEmpty &&
        itemFileId == normalizedCurrentFileId) {
      return true;
    }

    final normalizedCurrentVideoUrl = currentVideoUrl.trim();
    if (normalizedCurrentVideoUrl.isNotEmpty &&
        itemFileId == normalizedCurrentVideoUrl) {
      return true;
    }

    return false;
  }

  int _indexOfCurrentResolvedItem(
    List<_FullscreenVideoItem> items, {
    required String currentVideoUrl,
    required String? currentVideoFileId,
  }) {
    final normalizedCurrentFileId = currentVideoFileId?.trim() ?? '';
    final normalizedCurrentVideoUrl = currentVideoUrl.trim();

    for (var index = 0; index < items.length; index++) {
      final itemFileId = items[index].fileId?.trim() ?? '';
      final itemVideoUrl = items[index].videoUrl?.trim() ?? '';

      if (normalizedCurrentFileId.isNotEmpty &&
          itemFileId == normalizedCurrentFileId) {
        return index;
      }

      if (normalizedCurrentVideoUrl.isNotEmpty &&
          (itemFileId == normalizedCurrentVideoUrl ||
              itemVideoUrl == normalizedCurrentVideoUrl)) {
        return index;
      }
    }

    return -1;
  }

  int _clampVideoIndex(int index, int length) {
    if (length <= 0) return 0;
    if (index < 0) return 0;
    if (index >= length) return length - 1;
    return index;
  }

  List<_FullscreenVideoItem> _buildProvisionalItems(
    List<VideoFeedItem> items, {
    required String currentVideoUrl,
    required String? currentVideoFileId,
  }) {
    final provisional = <_FullscreenVideoItem>[];

    for (var index = 0; index < items.length; index++) {
      final item = items[index];
      final fileId = item.fileId.trim();
      String? videoUrl;
      if (_matchesCurrentFeedItem(
            item,
            currentVideoUrl: currentVideoUrl,
            currentVideoFileId: currentVideoFileId,
          ) &&
          currentVideoUrl.isNotEmpty &&
          VideoStreamSupport.isHlsReference(currentVideoUrl)) {
        videoUrl = currentVideoUrl;
      } else if (_isDirectUrl(fileId) &&
          VideoStreamSupport.isHlsReference(fileId)) {
        videoUrl = fileId;
      }

      provisional.add(
        _FullscreenVideoItem(
          fileId: fileId.isEmpty ? null : fileId,
          videoUrl: videoUrl,
          postId: item.postId,
          groupId: item.groupId,
          authorId: item.authorId,
          authorFullName: item.authorFullName,
          authorNickname: item.authorNickname,
          authorUseNickname: item.authorUseNickname,
          authorProfilePicFileId: item.authorProfilePicFileId,
          postContent: item.postContent,
          commentCount: item.commentCount,
          shareCount: item.shareCount,
          viewCount: item.viewCount,
          authorUserLevel: item.authorUserLevel,
        ),
      );
    }

    if (provisional.isEmpty && currentVideoUrl.isNotEmpty) {
      provisional.add(
        _FullscreenVideoItem(
          fileId: currentVideoFileId,
          videoUrl: currentVideoUrl,
        ),
      );
    }

    return provisional;
  }

  List<VideoFeedItem> _mergeFeedItems(
    List<VideoFeedItem> primary,
    List<VideoFeedItem> fallback,
  ) {
    final seen = <String>{};
    final merged = <VideoFeedItem>[];

    for (final item in [...primary, ...fallback]) {
      final id = item.fileId.trim();
      if (id.isEmpty) continue;
      if (!seen.add(id)) continue;
      merged.add(item);
    }

    return merged;
  }

  Future<List<VideoFeedItem>> _fetchVideoFeedItemsForTab(
    _FullscreenFeedTab tab, {
    bool forceRefresh = false,
    void Function(List<VideoFeedItem> firstPage)? onFirstPage,
  }) async {
    switch (tab) {
      case _FullscreenFeedTab.connection:
        return _fetchConnectionVideoFeedItems(
          forceRefresh: forceRefresh,
          onFirstPage: onFirstPage,
        );
      case _FullscreenFeedTab.popular:
        return _fetchPopularVideoFeedItems(
          forceRefresh: forceRefresh,
          onFirstPage: onFirstPage,
        );
    }
  }

  List<VideoFeedItem> _readCachedTabFeedItems(_FullscreenFeedTab tab) {
    final cachedItems = _cachedVideoFeedItemsByTab[tab];
    final cachedAt = _cachedVideoFeedAtByTab[tab];
    if (cachedItems == null ||
        cachedItems.isEmpty ||
        cachedAt == null ||
        DateTime.now().difference(cachedAt) >= _videoFeedCacheTtl) {
      return const [];
    }

    return _normalizeVideoFeedItems(cachedItems);
  }

  void _storeTabFeedItemsCache(
    _FullscreenFeedTab tab,
    List<VideoFeedItem> feedItems,
  ) {
    if (feedItems.isEmpty) return;
    _cachedVideoFeedItemsByTab[tab] = _normalizeVideoFeedItems(feedItems);
    _cachedVideoFeedAtByTab[tab] = DateTime.now();
  }

  /// With [forceRefresh] the list is always fetched again (the user switched
  /// to the tab); the saved list is only the fallback when that fails.
  Future<List<VideoFeedItem>> _fetchConnectionVideoFeedItems({
    bool forceRefresh = false,
    void Function(List<VideoFeedItem> firstPage)? onFirstPage,
  }) async {
    final cachedItems = _readCachedTabFeedItems(_FullscreenFeedTab.connection);
    if (cachedItems.isNotEmpty && !forceRefresh) {
      return cachedItems;
    }

    try {
      final feedItems = await _buildVideoFeedItemsFromPagedPosts(
        pageLoader:
            (repository, pageNumber, pageSize) =>
                repository.getConnectionPostsPaginated(pageNumber, pageSize),
        onFirstPage: onFirstPage,
      );
      _storeTabFeedItemsCache(_FullscreenFeedTab.connection, feedItems);
      return feedItems.isNotEmpty ? feedItems : cachedItems;
    } catch (_) {
      return cachedItems;
    }
  }

  Future<List<VideoFeedItem>> _fetchPopularVideoFeedItems({
    bool forceRefresh = false,
    void Function(List<VideoFeedItem> firstPage)? onFirstPage,
  }) async {
    final cachedItems = _readCachedTabFeedItems(_FullscreenFeedTab.popular);
    if (cachedItems.isNotEmpty && !forceRefresh) {
      return cachedItems;
    }

    try {
      final feedItems = await _buildVideoFeedItemsFromPagedPosts(
        pageLoader:
            (repository, pageNumber, pageSize) =>
                loadFullscreenPopularVideoFeedPage(
                  repository,
                  pageNumber,
                  pageSize,
                ),
        onFirstPage: onFirstPage,
      );
      _storeTabFeedItemsCache(_FullscreenFeedTab.popular, feedItems);
      return feedItems.isNotEmpty ? feedItems : cachedItems;
    } catch (_) {
      return cachedItems;
    }
  }

  Future<List<VideoFeedItem>> _buildVideoFeedItemsFromPagedPosts({
    required Future<PaginatedPostsResponse> Function(
      PostRepository repository,
      int pageNumber,
      int pageSize,
    )
    pageLoader,
    void Function(List<VideoFeedItem> firstPage)? onFirstPage,
  }) async {
    final feedItems = <VideoFeedItem>[];
    final seenVideoIds = <String>{};
    const pageSize = 20;
    // The list is fetched again on every tab switch, so it stays bounded:
    // enough videos to watch through, not the whole history.
    const maxPages = 10;
    const maxVideos = 60;
    final repository = PostRepository();
    var pageNumber = 1;
    var hasNextPage = true;

    while (hasNextPage &&
        pageNumber <= maxPages &&
        feedItems.length < maxVideos) {
      final PaginatedPostsResponse paginatedResponse;
      try {
        paginatedResponse = await pageLoader(repository, pageNumber, pageSize);
      } catch (_) {
        // Keep the videos of the pages that did load.
        if (feedItems.isEmpty) rethrow;
        break;
      }

      _appendVideoFeedItemsFromPosts(
        paginatedResponse.items,
        feedItems: feedItems,
        seenVideoIds: seenVideoIds,
      );

      hasNextPage = paginatedResponse.hasNextPage;
      // Show the first page right away; the rest keeps loading behind it.
      if (pageNumber == 1 && hasNextPage && feedItems.isNotEmpty) {
        onFirstPage?.call(List<VideoFeedItem>.of(feedItems));
      }
      pageNumber++;
    }

    return feedItems;
  }

  void _appendVideoFeedItemsFromPosts(
    List<Post> posts, {
    required List<VideoFeedItem> feedItems,
    required Set<String> seenVideoIds,
  }) {
    for (final post in posts) {
      final authorId = post.author.id.trim();
      final authorFullName = post.author.fullName.trim();
      final authorProfilePicFileId = post.author.profile.profilePic.trim();
      final postContent = post.content.trim();

      for (final mediaEntry in post.images) {
        final videoId = _extractVideoFileId(mediaEntry);
        if (videoId == null) continue;
        if (!seenVideoIds.add(videoId)) continue;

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
            postContent: postContent.isEmpty ? null : postContent,
            commentCount: post.commentsCount,
            shareCount: post.shareCount,
            viewCount: post.viewCount,
            authorUserLevel: post.author.userLevel,
          ),
        );
      }
    }
  }

  List<VideoFeedItem> _collectSourceItemsForTab(_FullscreenFeedTab tab) {
    final cachedItems = _readCachedTabFeedItems(tab);

    // After the user switches tabs, only the selected tab's own videos may
    // show: the video of the previous tab must not stay in this list.
    if (_hasUserSwitchedTabs) {
      return cachedItems;
    }

    final callerSourceItems = _collectSourceItems();

    // On first load, keep the full caller feed for a fast initial experience.
    if (callerSourceItems.isNotEmpty) {
      if (cachedItems.isNotEmpty) {
        return _mergeFeedItems(callerSourceItems, cachedItems);
      }
      return callerSourceItems;
    }

    if (cachedItems.isNotEmpty) {
      return cachedItems;
    }

    // Keep caller-provided metadata as a fallback so fullscreen controls
    // can render immediately even before tab feed hydration completes.
    return _collectCurrentContextSourceItems(callerSourceItems);
  }

  List<VideoFeedItem> _collectCurrentContextSourceItems(
    List<VideoFeedItem> callerSourceItems,
  ) {
    final activeItem = _currentVideoItem;
    final activeFileId = activeItem?.fileId?.trim() ?? '';
    final activeVideoUrl = activeItem?.videoUrl?.trim() ?? '';
    final currentVideoFileId = widget.currentVideoFileId?.trim() ?? '';
    final currentVideoUrl = widget.videoUrl.trim();

    for (final item in callerSourceItems) {
      final itemFileId = item.fileId.trim();
      if (itemFileId.isEmpty) continue;
      if (activeFileId.isNotEmpty && itemFileId == activeFileId) {
        return <VideoFeedItem>[item];
      }
      if (currentVideoFileId.isNotEmpty && itemFileId == currentVideoFileId) {
        return <VideoFeedItem>[item];
      }
      if (activeVideoUrl.isNotEmpty && itemFileId == activeVideoUrl) {
        return <VideoFeedItem>[item];
      }
      if (currentVideoUrl.isNotEmpty && itemFileId == currentVideoUrl) {
        return <VideoFeedItem>[item];
      }
    }

    if (activeItem != null) {
      final fallbackFileId =
          activeFileId.isNotEmpty
              ? activeFileId
              : (activeVideoUrl.isNotEmpty ? activeVideoUrl : '');
      if (fallbackFileId.isNotEmpty) {
        return <VideoFeedItem>[
          VideoFeedItem(
            fileId: fallbackFileId,
            postId: activeItem.postId,
            groupId: activeItem.groupId,
            authorId: activeItem.authorId,
            authorFullName: activeItem.authorFullName,
            authorNickname: activeItem.authorNickname,
            authorUseNickname: activeItem.authorUseNickname,
            authorProfilePicFileId: activeItem.authorProfilePicFileId,
            postContent: activeItem.postContent,
            commentCount: activeItem.commentCount,
            shareCount: activeItem.shareCount,
            viewCount: activeItem.viewCount,
            authorUserLevel: activeItem.authorUserLevel,
          ),
        ];
      }
    }

    final fallbackFromWidget =
        currentVideoFileId.isNotEmpty ? currentVideoFileId : currentVideoUrl;
    if (fallbackFromWidget.isNotEmpty) {
      return <VideoFeedItem>[VideoFeedItem(fileId: fallbackFromWidget)];
    }

    return const <VideoFeedItem>[];
  }

  List<VideoFeedItem> _collectSourceItems() {
    final source =
        widget.videoFeedItems.isNotEmpty
            ? widget.videoFeedItems
            : widget.videoFileIds
                .map((id) => VideoFeedItem(fileId: id.trim()))
                .where((item) => item.fileId.isNotEmpty)
                .toList();

    return _normalizeVideoFeedItems(source);
  }

  List<VideoFeedItem> _normalizeVideoFeedItems(List<VideoFeedItem> source) {
    final seen = <String>{};
    final deduped = <VideoFeedItem>[];
    for (final item in source) {
      final id = item.fileId.trim();
      if (id.isEmpty) continue;
      if (seen.add(id)) {
        deduped.add(
          VideoFeedItem(
            fileId: id,
            postId:
                item.postId?.trim().isEmpty == true
                    ? null
                    : item.postId?.trim(),
            groupId:
                item.groupId?.trim().isEmpty == true
                    ? null
                    : item.groupId?.trim(),
            authorId:
                item.authorId?.trim().isEmpty == true
                    ? null
                    : item.authorId?.trim(),
            authorFullName:
                item.authorFullName?.trim().isEmpty == true
                    ? null
                    : item.authorFullName?.trim(),
            authorNickname: item.authorNickname,
            authorUseNickname: item.authorUseNickname,
            authorProfilePicFileId:
                item.authorProfilePicFileId?.trim().isEmpty == true
                    ? null
                    : item.authorProfilePicFileId?.trim(),
            postContent:
                item.postContent?.trim().isEmpty == true
                    ? null
                    : item.postContent?.trim(),
            commentCount: item.commentCount,
            shareCount: item.shareCount,
            viewCount: item.viewCount,
            authorUserLevel: item.authorUserLevel,
          ),
        );
      }
    }

    return deduped;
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

    if (_isDirectUrl(trimmed)) {
      return trimmed;
    }

    return null;
  }

  Future<List<_FullscreenVideoItem>> _resolveVideoItems(
    List<VideoFeedItem> sourceItems, {
    int? token,
  }) async {
    final resolved = <_FullscreenVideoItem>[];
    final currentVideoUrl = widget.videoUrl.trim();
    final currentVideoFileId = widget.currentVideoFileId?.trim();

    for (final item in sourceItems) {
      if (token != null && token != _videoPrepareToken) {
        return resolved;
      }

      final fileId = item.fileId.trim();
      if (fileId.isEmpty) continue;
      String? videoUrl;
      if (_isDirectUrl(fileId) && VideoStreamSupport.isHlsReference(fileId)) {
        videoUrl = fileId;
      } else if (_matchesCurrentFeedItem(
            item,
            currentVideoUrl: currentVideoUrl,
            currentVideoFileId: currentVideoFileId,
          ) &&
          currentVideoUrl.isNotEmpty) {
        // Keep the live resolved URL for the active item so fullscreen can
        // continue using the borrowed controller instead of reinitializing.
        videoUrl = currentVideoUrl;
      }
      resolved.add(
        _FullscreenVideoItem(
          fileId: fileId,
          videoUrl: videoUrl,
          postId: item.postId,
          groupId: item.groupId,
          authorId: item.authorId,
          authorFullName: item.authorFullName,
          authorNickname: item.authorNickname,
          authorUseNickname: item.authorUseNickname,
          authorProfilePicFileId: item.authorProfilePicFileId,
          postContent: item.postContent,
          commentCount: item.commentCount,
          shareCount: item.shareCount,
          viewCount: item.viewCount,
          authorUserLevel: item.authorUserLevel,
        ),
      );
    }

    return resolved;
  }

  bool _isDirectUrl(String value) {
    return value.startsWith('http://') || value.startsWith('https://');
  }

  Future<void> _sendConnectionRequest(String userId) async {
    final normalizedUserId = userId.trim();
    if (normalizedUserId.isEmpty) return;
    if (_requestingUserIds.contains(normalizedUserId)) return;
    if (_connectedUserIds.contains(normalizedUserId)) return;
    if (_requestedUserIds.contains(normalizedUserId)) return;

    setState(() => _requestingUserIds.add(normalizedUserId));
    try {
      final response = await ApiClient.shared().post(
        '/connection/connection-requests/create-connection',
        data: {'receiverId': normalizedUserId},
      );

      if (!mounted) return;
      final requestId = _extractRequestId(response.data);
      setState(() {
        _requestingUserIds.remove(normalizedUserId);
        _requestedUserIds.add(normalizedUserId);
        if (requestId != null) {
          _pendingRequestIdByUserId[normalizedUserId] = requestId;
        }
      });
      PendingRequestsCache.instance.markPending(
        normalizedUserId,
        requestId: requestId,
      );
      // The reply did not name the request; find it so it can be cancelled.
      if (requestId == null) {
        unawaited(_loadPendingOutgoingRequests(force: true));
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Connection request sent')));
    } catch (error) {
      if (!mounted) return;

      final message = _extractConnectionErrorMessage(error);
      final normalizedMessage = message.toLowerCase();
      final isAlreadyConnected =
          (normalizedMessage.contains('already') &&
              normalizedMessage.contains('connect')) ||
          normalizedMessage.contains('are connected');
      final isAlreadyRequested =
          !isAlreadyConnected &&
          (normalizedMessage.contains('already') ||
              normalizedMessage.contains('exists') ||
              normalizedMessage.contains('pending'));

      setState(() {
        _requestingUserIds.remove(normalizedUserId);
        if (isAlreadyConnected) {
          _connectedUserIds.add(normalizedUserId);
          _requestedUserIds.remove(normalizedUserId);
          ConnectionsCache.instance.markConnectedId(normalizedUserId);
          PendingRequestsCache.instance.markResolved(normalizedUserId);
        } else if (isAlreadyRequested) {
          _requestedUserIds.add(normalizedUserId);
        }
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  String? _extractRequestId(dynamic data) {
    if (data is! Map) return null;
    final nested = data['data'] ?? data['request'] ?? data['connectionRequest'];
    for (final source in [data, if (nested is Map) nested]) {
      final id =
          (source['id'] ??
                  source['Id'] ??
                  source['connectionId'] ??
                  source['requestId'])
              ?.toString()
              .trim();
      if (id != null && id.isNotEmpty && id != 'null') return id;
    }
    return null;
  }

  Future<void> _cancelConnectionRequest(String userId) async {
    setState(() => _requestingUserIds.add(userId));
    try {
      var requestId = _pendingRequestIdByUserId[userId];
      if (requestId == null) {
        // Sent earlier, or the reply gave no id: look it up first.
        await _loadPendingOutgoingRequests(force: true);
        requestId = _pendingRequestIdByUserId[userId];
      }
      if (requestId == null) {
        throw StateError('connection request id not found');
      }

      await ApiClient.shared().delete(
        '/connection/connection-requests/cancel-my-request/$requestId',
      );
      PendingRequestsCache.instance.markResolved(userId);

      if (!mounted) return;
      setState(() {
        _requestingUserIds.remove(userId);
        _requestedUserIds.remove(userId);
        _pendingRequestIdByUserId.remove(userId);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Connection request cancelled')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _requestingUserIds.remove(userId));
      final message =
          error is DioException
              ? _extractConnectionErrorMessage(error)
              : 'Could not cancel the request. Please try again.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  String _extractConnectionErrorMessage(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map<String, dynamic>) {
        final message = data['message']?.toString().trim();
        if (message != null && message.isNotEmpty) return message;
      }
      if (data is String && data.trim().isNotEmpty) {
        return data.trim();
      }
    }
    return 'Failed to send connection request';
  }

  /// Receivers of connection requests this user sent that are still waiting
  /// to be accepted, so their button reads "Pending" from the start and not
  /// only right after the request was sent from this screen.
  ///
  /// Read from the shared [PendingRequestsCache]: opening this screen again
  /// does not ask the server again while the answer is fresh. [force] asks
  /// anyway (a request whose id was not in the reply).
  Future<void> _loadPendingOutgoingRequests({bool force = false}) async {
    try {
      final pending = await PendingRequestsCache.instance.ensureLoaded(
        currentUserId: _currentUserId,
        force: force,
      );

      if (!mounted || pending.isEmpty) return;
      setState(() {
        // Never turn a connected user back into a pending one.
        _requestedUserIds.addAll(
          pending.keys.toSet().difference(_connectedUserIds),
        );
        for (final entry in pending.entries) {
          final requestId = entry.value;
          if (requestId != null) {
            _pendingRequestIdByUserId[entry.key] = requestId;
          }
        }
      });
    } catch (_) {
      // Non-blocking: the button still works and learns from the server reply.
    }
  }

  /// Who the user is connected with, for the Connect button. Read from the
  /// shared [ConnectionsCache], so opening this screen does not page through
  /// every connection again.
  Future<void> _loadConnectedUserIds() async {
    if (_isLoadingConnectedUsers) return;
    _isLoadingConnectedUsers = true;

    try {
      await ConnectionsCache.instance.ensureLoaded();
      if (!mounted) return;
      setState(() {
        _connectedUserIds
          ..clear()
          ..addAll(ConnectionsCache.instance.connectedUserIds);
      });
    } catch (_) {
      // Non-blocking: keep connect CTA available if connection list fails to load.
    } finally {
      _isLoadingConnectedUsers = false;
    }
  }

  _FullscreenVideoItem? get _currentVideoItem {
    if (_videoItems.isEmpty) return null;
    if (_currentIndex < 0 || _currentIndex >= _videoItems.length) return null;
    return _videoItems[_currentIndex];
  }

  bool get _isCurrentCommunityVideo {
    final groupId = _currentVideoItem?.groupId?.trim() ?? '';
    if (_isRealGroupId(groupId)) return true;

    final currentVideoFileId = widget.currentVideoFileId?.trim() ?? '';
    final currentVideoUrl = widget.videoUrl.trim();
    for (final item in widget.videoFeedItems) {
      final itemFileId = item.fileId.trim();
      if (itemFileId.isEmpty) continue;
      final isCurrentItem =
          (currentVideoFileId.isNotEmpty && itemFileId == currentVideoFileId) ||
          (currentVideoUrl.isNotEmpty && itemFileId == currentVideoUrl);
      if (isCurrentItem && _isRealGroupId(item.groupId?.trim() ?? '')) {
        return true;
      }
    }

    return false;
  }

  bool _isRealGroupId(String groupId) {
    return groupId.isNotEmpty &&
        groupId != '00000000-0000-0000-0000-000000000000';
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    _horizontalDragDistance = 0;
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    _horizontalDragDistance += details.delta.dx;
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    final velocityX = details.primaryVelocity ?? 0;
    final isSwipeRight = velocityX > 350 || _horizontalDragDistance > 90;
    _horizontalDragDistance = 0;

    if (isSwipeRight && mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _onFeedTabSelected(_FullscreenFeedTab tab) {
    if (_selectedFeedTab == tab) return;

    for (final controller in _preloadedVideoControllers.values) {
      controller.dispose();
    }
    _preloadedVideoControllers.clear();
    _preloadingVideoKeys.clear();

    setState(() {
      _selectedFeedTab = tab;
      _hasUserSwitchedTabs = true;
      _isPreparingFeed = true;
    });

    unawaited(
      _prepareVideoFeed(
        includeCurrentVideoInHydratedFeed: false,
        forceRefresh: true,
      ),
    );
  }

  String _videoItemCacheKey(_FullscreenVideoItem item) {
    final fileId = item.fileId?.trim() ?? '';
    if (fileId.isNotEmpty) return 'file:$fileId';
    final url = item.videoUrl?.trim() ?? '';
    if (url.isNotEmpty) return 'url:$url';
    return '';
  }

  Future<String?> _resolveVideoUrlForItem(_FullscreenVideoItem item) async {
    final fileId = item.fileId?.trim() ?? '';
    if (fileId.isNotEmpty) {
      if (fileId.startsWith('http://') || fileId.startsWith('https://')) {
        return VideoStreamSupport.isHlsReference(fileId) ? fileId : null;
      }
      try {
        final resolvedFromFileId = await _multimediaRepository
            .resolveVideoPlaybackUrl(widget.containerName, fileId)
            .timeout(const Duration(seconds: 35));
        if (resolvedFromFileId != null && resolvedFromFileId.isNotEmpty) {
          return resolvedFromFileId;
        }
      } catch (_) {
        return null;
      }
    }

    final directUrl = item.videoUrl?.trim();
    if (directUrl != null &&
        directUrl.isNotEmpty &&
        VideoStreamSupport.isHlsReference(directUrl)) {
      return directUrl;
    }

    return null;
  }

  Uri? _tryParsePlayableVideoUri(String value) {
    return VideoStreamSupport.tryParsePlayableVideoUri(value);
  }

  VideoPlayerController? _takePreloadedControllerForItem(
    _FullscreenVideoItem item,
  ) {
    final key = _videoItemCacheKey(item);
    if (key.isEmpty) return null;
    final controller = _preloadedVideoControllers.remove(key);
    if (controller == null) return null;
    // HLS, or the direct preview that plays while HLS is being prepared.
    if (controller.dataSource.trim().isNotEmpty) return controller;
    controller.dispose();
    return null;
  }

  bool _matchesCurrentVideoItem(_FullscreenVideoItem item) {
    final currentFileId = widget.currentVideoFileId?.trim() ?? '';
    final itemFileId = item.fileId?.trim() ?? '';
    if (currentFileId.isNotEmpty && itemFileId == currentFileId) {
      return true;
    }

    final currentUrl = widget.videoUrl.trim();
    final itemUrl = item.videoUrl?.trim() ?? '';
    return currentUrl.isNotEmpty && itemUrl == currentUrl;
  }

  VideoPlayerController? _takeInitialVideoControllerForItem(
    _FullscreenVideoItem item,
  ) {
    final controller = widget.initialVideoController;
    if (controller == null) return null;
    if (!_matchesCurrentVideoItem(item)) return null;
    // The feed hands over whatever it is playing (HLS, or the direct preview
    // while HLS is still being prepared), so the video keeps playing.
    if (controller.dataSource.trim().isEmpty) return null;
    // The feed keeps owning this player and leaves it alone while this page is
    // open, so it can be handed out again: swiping back to the first video
    // plays it from the player that is still loaded instead of loading it
    // again. Only a player that has gone bad is not reused.
    try {
      final value = controller.value;
      if (!value.isInitialized || value.hasError) return null;
    } catch (_) {
      return null;
    }
    return controller;
  }

  Future<void> _preloadVideoControllerForItem(
    _FullscreenVideoItem item,
    String key,
  ) async {
    if (_preloadingVideoKeys.contains(key)) return;
    // Can be switched off without a new release (see RuntimeFlags).
    if (!RuntimeFlags.isEnabled(RuntimeFlags.videoPrefetch)) return;
    _preloadingVideoKeys.add(key);

    try {
      final resolvedUrl = await _resolveVideoUrlForItem(item);
      if (!mounted || resolvedUrl == null || resolvedUrl.isEmpty) return;
      final videoUri = _tryParsePlayableVideoUri(resolvedUrl);
      if (videoUri == null) return;

      // Save the first half on the device, one video at a time and behind the
      // video being watched, so it starts from there when it comes up.
      await VideoInitGate.runWarmup(
        () => VideoStreamSupport.prefetchStart(
          videoUri,
          shouldContinue: () => mounted && _isUpcomingVideoKey(key),
        ),
        shouldRun: () => mounted && _isUpcomingVideoKey(key),
      );
      if (!mounted || !_isUpcomingVideoKey(key)) return;

      // A player fetches data as soon as it is created. Upcoming ones are
      // created only once the video being watched is not waiting for data,
      // so they cannot make it stall mid-way.
      final settleBy = DateTime.now().add(const Duration(seconds: 20));
      while (mounted &&
          _isUpcomingVideoKey(key) &&
          (PlaybackBufferingGate.isBuffering || VideoInitGate.running > 0) &&
          DateTime.now().isBefore(settleBy)) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      if (!mounted || !_isUpcomingVideoKey(key)) return;

      try {
        final controller =
            await VideoStreamSupport.createAndInitializeNetworkController(
              videoUri,
              videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
            );
        if (!mounted) {
          controller.dispose();
          return;
        }

        controller
          ..setLooping(false)
          ..setVolume(0)
          ..pause();

        final previous = _preloadedVideoControllers.remove(key);
        previous?.dispose();
        _preloadedVideoControllers[key] = controller;
      } catch (_) {}
    } finally {
      _preloadingVideoKeys.remove(key);
      _trimPreloadedVideoControllers();
    }
  }

  /// Whether [key] is still one of the videos coming up after the current one.
  bool _isUpcomingVideoKey(String key) {
    for (var offset = 1; offset <= _preloadAheadCount; offset++) {
      final index = _currentIndex + offset;
      if (index < 0 || index >= _videoItems.length) break;
      if (_videoItemCacheKey(_videoItems[index]) == key) return true;
    }
    return false;
  }

  void _trimPreloadedVideoControllers() {
    if (_videoItems.isEmpty) {
      for (final controller in _preloadedVideoControllers.values) {
        controller.dispose();
      }
      _preloadedVideoControllers.clear();
      return;
    }

    final keepKeys = <String>{};
    for (var offset = 1; offset <= _preloadAheadCount; offset++) {
      final index = _currentIndex + offset;
      if (index < 0 || index >= _videoItems.length) break;
      final key = _videoItemCacheKey(_videoItems[index]);
      if (key.isNotEmpty) {
        keepKeys.add(key);
      }
    }

    final staleKeys = _preloadedVideoControllers.keys
        .where((key) => !keepKeys.contains(key))
        .toList(growable: false);
    for (final key in staleKeys) {
      final controller = _preloadedVideoControllers.remove(key);
      controller?.dispose();
    }
  }

  void _schedulePreloadUpcomingVideos([int? fromIndex]) {
    if (_videoItems.isEmpty) return;
    final startIndex = fromIndex ?? _currentIndex;
    if (startIndex < 0 || startIndex >= _videoItems.length) return;

    for (var offset = 1; offset <= _preloadAheadCount; offset++) {
      final index = startIndex + offset;
      if (index < 0 || index >= _videoItems.length) break;

      final item = _videoItems[index];
      final key = _videoItemCacheKey(item);
      if (key.isEmpty) continue;
      if (_preloadedVideoControllers.containsKey(key)) continue;
      if (_preloadingVideoKeys.contains(key)) continue;

      unawaited(_preloadVideoControllerForItem(item, key));
    }

    _trimPreloadedVideoControllers();
  }

  void _handleVideoPlaybackCompleted(int pageIndex) {
    if (!mounted || pageIndex != _currentIndex) return;
    unawaited(_autoAdvanceToNextVideo());
  }

  Future<void> _autoAdvanceToNextVideo() async {
    if (!mounted || _isAutoAdvancingVideo) return;
    if (_isCommentSheetOpen) return;
    final nextIndex = _currentIndex + 1;
    if (nextIndex >= _videoItems.length) return;

    final controller = _pageController;
    if (controller == null || !controller.hasClients) return;

    _isAutoAdvancingVideo = true;
    try {
      await controller.animateToPage(
        nextIndex,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    } catch (_) {
      // Ignore transient page animation failures.
    } finally {
      _isAutoAdvancingVideo = false;
    }
  }

  Future<void> _openCommentsForPost(String postId) async {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) return;
    if (_isCommentSheetOpen) return;
    if (!_canReactAndComment) {
      _showCapabilityMessage(
        'Your account does not currently allow comments or reactions.',
      );
      return;
    }

    if (mounted) {
      setState(() {
        _isCommentSheetOpen = true;
      });
    }

    try {
      await CommentsBottomSheet.show(
        context,
        normalizedPostId,
        isVerified: _isCurrentUserVerified,
      );
    } finally {
      if (mounted) {
        setState(() {
          _isCommentSheetOpen = false;
        });
      }
    }
  }

  Future<void> _openUserProfile(String userId) async {
    final normalizedUserId = userId.trim();
    if (normalizedUserId.isEmpty) return;
    if (_isNavigatingToProfile) return;

    final isOwnProfile =
        _currentUserId.isNotEmpty && normalizedUserId == _currentUserId;
    if (isOwnProfile && !_canViewOwnProfile) {
      _showCapabilityMessage(
        'Your account does not currently allow viewing your own profile.',
      );
      return;
    }

    if (!isOwnProfile && !_canViewOtherProfiles) {
      _showCapabilityMessage(
        'Your account does not currently allow viewing other profiles.',
      );
      return;
    }

    if (mounted) {
      setState(() {
        _isNavigatingToProfile = true;
      });
    }

    try {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder:
              (_) => UserProfileViewPage(
                userId: normalizedUserId,
                // Known only when the user opened is the author on screen.
                userLevel:
                    _currentVideoItem?.authorId?.trim() == normalizedUserId
                        ? _currentVideoItem?.authorUserLevel
                        : null,
              ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isNavigatingToProfile = false;
        });
      }
    }
  }

  Future<void> _openNotificationsPage() async {
    if (!mounted || _isNavigatingToNotifications) return;

    setState(() {
      _isNavigatingToNotifications = true;
    });

    try {
      await Navigator.pushNamed(context, '/notifications');
    } finally {
      if (mounted) {
        setState(() {
          _isNavigatingToNotifications = false;
        });
      }
    }
  }

  void _ensureCurrentReactionLoaded(String postId) {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) return;
    if (_currentReactionsByPostId.containsKey(normalizedPostId)) return;
    if (_loadingReactionPostIds.contains(normalizedPostId)) return;
    unawaited(_loadCurrentReactionForPost(normalizedPostId));
  }

  Future<void> _loadCurrentReactionForPost(String postId) async {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) return;
    if (_loadingReactionPostIds.contains(normalizedPostId)) return;
    _loadingReactionPostIds.add(normalizedPostId);

    try {
      final userReaction = await ReactionRepository().getUserReaction(
        contentType: 'post',
        contentId: normalizedPostId,
      );
      if (!mounted) return;

      final reactionIdRaw = userReaction?['reaction_id'];
      final reactionId = reactionIdRaw?.toString().trim();
      final normalizedReactionId =
          reactionId == null || reactionId.isEmpty ? null : reactionId;

      setState(() {
        _currentReactionsByPostId[normalizedPostId] = normalizedReactionId;
      });
    } finally {
      _loadingReactionPostIds.remove(normalizedPostId);
    }
  }

  void _ensureReactionCountLoaded(String postId) {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) return;
    if (_reactionCountsByPostId.containsKey(normalizedPostId)) return;
    if (_loadingReactionCountPostIds.contains(normalizedPostId)) return;
    unawaited(_loadReactionCountForPost(normalizedPostId));
  }

  Future<void> _loadReactionCountForPost(String postId) async {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) return;
    if (_loadingReactionCountPostIds.contains(normalizedPostId)) return;
    _loadingReactionCountPostIds.add(normalizedPostId);

    try {
      final summary = await ReactionRepository().getReactionSummary(
        'post',
        normalizedPostId,
      );
      if (!mounted) return;
      final total = _extractTotalReactionCount(summary);
      setState(() {
        _reactionCountsByPostId[normalizedPostId] = total;
      });
    } catch (_) {
      // Non-blocking for fullscreen playback.
    } finally {
      _loadingReactionCountPostIds.remove(normalizedPostId);
    }
  }

  int _parseReactionCountInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  int _sumReactionCountsFromList(List<dynamic> items) {
    var total = 0;
    for (final item in items) {
      if (item is! Map<String, dynamic>) continue;
      total += _parseReactionCountInt(
        item['count'] ?? item['reactionCount'] ?? item['reaction_count'],
      );
    }
    return total;
  }

  int _extractTotalReactionCount(dynamic data) {
    if (data is List) {
      return _sumReactionCountsFromList(data);
    }

    if (data is Map<String, dynamic>) {
      final direct =
          data['totalReactions'] ??
          data['totalReactionCount'] ??
          data['reactionCount'] ??
          data['count'];
      if (direct != null) {
        return _parseReactionCountInt(direct);
      }

      final reactions = data['reactions'];
      if (reactions is List) {
        return _sumReactionCountsFromList(reactions);
      }

      final nestedData = data['data'];
      if (nestedData is List) {
        return _sumReactionCountsFromList(nestedData);
      }
      if (nestedData is Map<String, dynamic>) {
        return _extractTotalReactionCount(nestedData);
      }
    }

    return 0;
  }

  String _formatReactionCount(int count) {
    if (count >= 1000000) {
      final value = count / 1000000;
      return '${value.toStringAsFixed(value >= 10 ? 0 : 1)}M';
    }
    if (count >= 1000) {
      final value = count / 1000;
      return '${value.toStringAsFixed(value >= 10 ? 0 : 1)}K';
    }
    return '$count';
  }

  String _stripHashtags(String text) {
    if (text.isEmpty) return text;
    final withoutTags = text.replaceAll(RegExp(r'#[A-Za-z0-9_]+'), ' ');
    return withoutTags.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  List<String> _extractHashtags(String text) {
    return HashtagUtils.extract(text, limit: 4);
  }

  Future<void> _openHashtagPage(String hashtag) async {
    final normalized = HashtagUtils.normalize(hashtag);
    if (normalized == null || !mounted) return;

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => HashtagPostsPage(hashtag: normalized)),
    );
  }

  void _showOverlayNotice(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 1200),
      ),
    );
  }

  void _trackShareEventForPost(
    String postId, {
    required String shareType,
    String? source,
  }) {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) {
      return;
    }

    _postRepository
        .trackShareEvent(normalizedPostId, shareType: shareType, source: source)
        .catchError((_) {});
  }

  Future<void> _copyPostLinkForPost(String postId) async {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) {
      return;
    }

    await Clipboard.setData(
      ClipboardData(text: 'https://veryfyd.com/posts/$normalizedPostId'),
    );
    _trackShareEventForPost(
      normalizedPostId,
      shareType: 'copy_link',
      source: 'fullscreen_video',
    );
    _showOverlayNotice('Link copied to clipboard');
  }

  int _shareCountForPost(String postId, int fallback) {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) return fallback;
    return _shareCountsByPostId[normalizedPostId] ?? fallback;
  }

  int _viewCountForPost(String postId, int fallback) {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) return fallback;
    return _viewCountsByPostId[normalizedPostId] ?? fallback;
  }

  void _incrementShareCountForPost(String postId) {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty || !mounted) return;

    final fallbackCount =
        _videoItems
            .firstWhere(
              (item) => item.postId?.trim() == normalizedPostId,
              orElse: () => const _FullscreenVideoItem(),
            )
            .shareCount ??
        0;

    setState(() {
      _shareCountsByPostId[normalizedPostId] =
          _shareCountForPost(normalizedPostId, fallbackCount) + 1;
    });
  }

  void _handleWatchProgressChanged(PostWatchProgress progress) {
    final normalizedPostId = progress.postId.trim();
    if (normalizedPostId.isEmpty || !mounted) {
      return;
    }

    final currentCount = _viewCountsByPostId[normalizedPostId];
    if (currentCount == progress.viewCount) {
      return;
    }

    setState(() {
      _viewCountsByPostId[normalizedPostId] = progress.viewCount;
    });
  }

  void _showShareOptionsForPost({
    required String postId,
    required String authorName,
    required String authorProfilePicFileId,
    required String postContent,
  }) {
    if (!_canShare) {
      _showCapabilityMessage(
        'Your account does not currently allow sharing posts.',
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: Icon(
                    Icons.repeat_rounded,
                    color: AppColors.getTextPrimary(sheetContext),
                  ),
                  title: Text(
                    'Share to Feed',
                    style: TextStyle(
                      color: AppColors.getTextPrimary(sheetContext),
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      unawaited(
                        _showShareToFeedDialogForPost(
                          postId: postId,
                          authorName: authorName,
                          authorProfilePicFileId: authorProfilePicFileId,
                          postContent: postContent,
                        ),
                      );
                    });
                  },
                ),
                ListTile(
                  leading: Icon(
                    Icons.link,
                    color: AppColors.getTextPrimary(sheetContext),
                  ),
                  title: Text(
                    'Copy Link',
                    style: TextStyle(
                      color: AppColors.getTextPrimary(sheetContext),
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_copyPostLinkForPost(postId));
                  },
                ),
                ListTile(
                  leading: Icon(
                    Icons.message,
                    color: AppColors.getTextPrimary(sheetContext),
                  ),
                  title: Text(
                    'Send in Message',
                    style: TextStyle(
                      color: AppColors.getTextPrimary(sheetContext),
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _showOverlayNotice('Feature coming soon');
                  },
                ),
                ListTile(
                  leading: Icon(
                    Icons.group,
                    color: AppColors.getTextPrimary(sheetContext),
                  ),
                  title: Text(
                    'Share to a Group',
                    style: TextStyle(
                      color: AppColors.getTextPrimary(sheetContext),
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _showOverlayNotice('Feature coming soon');
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showShareToFeedDialogForPost({
    required String postId,
    required String authorName,
    required String authorProfilePicFileId,
    required String postContent,
  }) async {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) return;

    final postBloc = context.read<PostBloc>();
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    final shareDraft = await showModalBottomSheet<ShareToFeedDraft>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder:
          (_) => ShareToFeedSheet(
            authorId: _videoItems[_currentIndex].authorId,
            authorNickname: _videoItems[_currentIndex].authorNickname ?? '',
            authorUseNickname: _videoItems[_currentIndex].authorUseNickname,
            authorName: authorName,
            authorProfilePicFileId: authorProfilePicFileId,
            postContent: postContent,
          ),
    );

    if (shareDraft == null || !mounted) return;

    postBloc.add(
      SharePostToFeedEvent(
        postId: normalizedPostId,
        content: shareDraft.caption,
        mentionedUserIds: shareDraft.mentionedUserIds,
        authorUserLevel: AuthCapabilityHelper.userLevelOf(context),
      ),
    );

    PushNotificationBanner.show(
      messenger: scaffoldMessenger,
      message: 'Sharing post to feed...',
      duration: const Duration(seconds: 2),
      position: PushNotificationBannerPosition.bottom,
    );

    final shareResult = await postBloc.stream
        .firstWhere(
          (state) =>
              (state is PostSharedState && state.postId == normalizedPostId) ||
              (state is PostShareErrorState &&
                  state.postId == normalizedPostId),
        )
        .timeout(
          const Duration(seconds: 15),
          onTimeout:
              () => PostShareErrorState(
                message: 'Share request timed out. Please try again.',
                postId: normalizedPostId,
              ),
        );

    if (!mounted) return;

    if (shareResult is PostSharedState) {
      _incrementShareCountForPost(normalizedPostId);
    }

    scaffoldMessenger
      ..hideCurrentSnackBar()
      ..hideCurrentMaterialBanner();

    PushNotificationBanner.show(
      messenger: scaffoldMessenger,
      message:
          shareResult is PostSharedState
              ? 'Post shared to your feed!'
              : 'Failed to share: ${(shareResult as PostShareErrorState).message}',
      duration: const Duration(seconds: 3),
      position: PushNotificationBannerPosition.bottom,
    );
  }

  Widget _buildTopPillIcon({
    required IconData icon,
    required VoidCallback onTap,
    int? badgeCount,
    bool enableHeartbeat = false,
  }) {
    final hasBadge = badgeCount != null && badgeCount > 0;
    final badgeLabel =
        hasBadge ? (badgeCount > 99 ? '99+' : badgeCount.toString()) : null;
    final shouldPulse = enableHeartbeat && hasBadge;
    _notificationHeartbeatController.pulseWhileAfterFrame(
      shouldPulse,
      isMounted: () => mounted,
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child:
            shouldPulse
                ? AnimatedBuilder(
                  animation: _notificationHeartbeatController,
                  builder: (context, _) {
                    final t = Curves.easeInOut.transform(
                      _notificationHeartbeatController.value,
                    );
                    final borderAlpha = 0.25 + (0.55 * t);
                    final ringAlphaBase = 0.18 + (0.45 * t);
                    final bellShakeWave = math.sin(
                      _notificationHeartbeatController.value * math.pi * 6,
                    );
                    final bellAngle = (math.pi / 180) * (5.0 * bellShakeWave);
                    final bellLift = -0.7 * t;
                    return Ink(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.34),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.redAccent.withValues(
                            alpha: borderAlpha,
                          ),
                          width: 1.2,
                        ),
                      ),
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          ...List<Widget>.generate(3, (index) {
                            final size = 44.0 - (index * 4.0) + (1.8 * t);
                            final ringAlpha = (ringAlphaBase - (index * 0.13))
                                .clamp(0.06, 1.0);
                            return Container(
                              width: size,
                              height: size,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.redAccent.withValues(
                                    alpha: ringAlpha,
                                  ),
                                  width: 1.0,
                                ),
                              ),
                            );
                          }),
                          Transform.translate(
                            offset: Offset(0, bellLift),
                            child: Transform.rotate(
                              angle: bellAngle,
                              child: Icon(icon, color: Colors.white, size: 22),
                            ),
                          ),
                          if (hasBadge)
                            Positioned(
                              top: -2,
                              right: -2,
                              child: Container(
                                constraints: const BoxConstraints(
                                  minWidth: 18,
                                  minHeight: 18,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.redAccent,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  badgeLabel!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    height: 1.1,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                )
                : Ink(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.34),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Center(child: Icon(icon, color: Colors.white, size: 22)),
                      if (hasBadge)
                        Positioned(
                          top: -2,
                          right: -2,
                          child: Container(
                            constraints: const BoxConstraints(
                              minWidth: 18,
                              minHeight: 18,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.redAccent,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.white, width: 1),
                            ),
                            child: Text(
                              badgeLabel!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                height: 1.1,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
      ),
    );
  }

  Widget _buildRailAction({
    required IconData icon,
    required VoidCallback onTap,
    String? label,
  }) {
    final hasLabel = label != null && label.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(20),
            child: Ink(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.32),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white24),
              ),
              child: Icon(icon, color: Colors.white, size: 21),
            ),
          ),
        ),
        if (hasLabel) ...[
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }

  void _showVideoPostOptions({
    required String postId,
    required String authorId,
  }) {
    if (postId.isEmpty) return;
    final isOwnPost = authorId.isNotEmpty && authorId == _currentUserId;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isOwnPost)
                ListTile(
                  leading: Icon(
                    Icons.flag_outlined,
                    color: AppColors.getTextPrimary(sheetContext),
                  ),
                  title: Text(
                    'Report Post',
                    style: TextStyle(
                      color: AppColors.getTextPrimary(sheetContext),
                    ),
                  ),
                  subtitle: Text(
                    'Let us know if this post violates community guidelines.',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(sheetContext),
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _reportVideoPost(postId);
                  },
                ),
              if (isOwnPost)
                ListTile(
                  leading: Icon(
                    Icons.info_outline,
                    color: AppColors.getTextSecondary(sheetContext),
                  ),
                  title: Text(
                    'This is your post',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(sheetContext),
                    ),
                  ),
                  onTap: () => Navigator.pop(sheetContext),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _reportVideoPost(String postId) async {
    if (!_canReportAndBlock) {
      _showCapabilityMessage(
        'Your account does not currently allow blocking or reporting.',
      );
      return;
    }

    if (!mounted) return;

    final safeContext = context;
    final reason = await showReportBottomSheet(
      safeContext,
      title: 'Report Post',
      description:
          'Reports are confidential. If you believe this post violates our guidelines, let us know.',
      submitLabel: 'Report',
    );

    if (!mounted || reason == null) return;

    final reportingUserId = _currentUserId;

    await runReportSubmissionFlow(
      context,
      contentType: 'Post',
      submit: () => _postRepository.reportPost(postId, reason: reason),
      onSuccess: () {
        ReportedContentVisibilityService.instance.hidePost(
          reportingUserId,
          postId,
        );
        if (!mounted) return;
        if (_currentUserId == reportingUserId) {
          _videoPrepareToken++;
          _removeReportedPost(postId);
        }
      },
    );
  }

  void _removeReportedPost(String postId) {
    final remainingItems =
        _videoItems.where((item) => item.postId != postId).toList();
    if (remainingItems.length == _videoItems.length) {
      return;
    }

    final nextIndex = _clampVideoIndex(_currentIndex, remainingItems.length);
    final previousController = _pageController;
    setState(() {
      _videoItems = remainingItems;
      _currentIndex = nextIndex;
      _isCaptionExpanded = false;
      _pageController =
          remainingItems.isEmpty
              ? null
              : PageController(initialPage: nextIndex);
    });
    previousController?.dispose();

    if (remainingItems.isNotEmpty) {
      _schedulePreloadUpcomingVideos(nextIndex);
    }
  }

  List<_FullscreenVideoItem> _filterReportedVideoItems(
    List<_FullscreenVideoItem> items,
  ) {
    return items
        .where(
          (item) =>
              !ReportedContentVisibilityService.instance.isPostHidden(
                _currentUserId,
                item.postId ?? '',
              ),
        )
        .toList();
  }

  Widget _buildRailConnectButton({
    required String label,
    required bool isConnecting,
    required bool isConnected,
    required VoidCallback? onTap,
  }) {
    final backgroundColor = isConnected ? Colors.white24 : Colors.white;
    final foregroundColor = isConnected ? Colors.white : Colors.black;
    final spinnerColor = isConnected ? Colors.white : Colors.black;

    return SizedBox(
      height: 40,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Ink(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white24),
            ),
            child: Center(
              child:
                  isConnecting
                      ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: spinnerColor,
                        ),
                      )
                      : Text(
                        label,
                        style: TextStyle(
                          color: foregroundColor,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
            ),
          ),
        ),
      ),
    );
  }

  String? _extractReactionIdFromToggleResult(Map<String, dynamic> result) {
    String? normalize(dynamic value) {
      final parsed = value?.toString().trim();
      if (parsed == null || parsed.isEmpty || parsed == 'null') return null;
      return parsed;
    }

    final direct =
        normalize(result['reaction_id']) ?? normalize(result['reactionId']);
    if (direct != null) {
      return direct;
    }

    final data = result['data'];
    if (data is Map<String, dynamic>) {
      final nested =
          normalize(data['reaction_id']) ?? normalize(data['reactionId']);
      if (nested != null) {
        return nested;
      }

      final reaction = data['reaction'];
      if (reaction is Map<String, dynamic>) {
        final nestedReactionId =
            normalize(reaction['id']) ??
            normalize(reaction['reaction_id']) ??
            normalize(reaction['reactionId']);
        if (nestedReactionId != null) {
          return nestedReactionId;
        }
      }
    }

    final explicitlyRemoved =
        result['is_reacted'] == false ||
        result['isReacted'] == false ||
        result['removed'] == true ||
        result['deleted'] == true;
    if (explicitlyRemoved) {
      return '';
    }

    return null;
  }

  void _toggleReactionForPost({
    required String postId,
    required String? selectedReactionId,
  }) {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) return;
    if (!_canReactAndComment) {
      _showCapabilityMessage(
        'Your account does not currently allow comments or reactions.',
      );
      return;
    }

    final previousReactionId = _currentReactionsByPostId[normalizedPostId];
    final previousCount = _reactionCountsByPostId[normalizedPostId] ?? 0;
    final hadPreviousReaction =
        previousReactionId != null && previousReactionId.isNotEmpty;
    String? reactionIdToSend = selectedReactionId;

    if (selectedReactionId == null || selectedReactionId.isEmpty) {
      reactionIdToSend = previousReactionId;
      if (reactionIdToSend == null || reactionIdToSend.isEmpty) return;
      setState(() {
        _currentReactionsByPostId[normalizedPostId] = null;
        if (hadPreviousReaction) {
          _reactionCountsByPostId[normalizedPostId] =
              previousCount > 0 ? previousCount - 1 : 0;
        }
      });
    } else {
      setState(() {
        _currentReactionsByPostId[normalizedPostId] = selectedReactionId;
        if (!hadPreviousReaction) {
          _reactionCountsByPostId[normalizedPostId] = previousCount + 1;
        }
      });
    }

    context.read<ReactionBloc>().add(
      NewToggleReactionEvent(
        contentType: 'post',
        contentId: normalizedPostId,
        reactionId: reactionIdToSend!,
      ),
    );
  }

  Widget _buildAuthorAvatar(
    String authorName,
    String profilePicFileId, {
    int? userLevel,
  }) {
    final fallbackText =
        authorName.trim().isNotEmpty ? authorName.trim()[0].toUpperCase() : '?';

    Widget fallbackAvatar() {
      return CircleAvatar(
        radius: 17,
        backgroundColor: Colors.white24,
        child: Text(
          fallbackText,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    final hasLevel = userLevel != null && userLevel > 0;
    if (profilePicFileId.isEmpty && !hasLevel) {
      return fallbackAvatar();
    }

    return CircularProfilePicture(
      key: ValueKey('fullscreen_author_avatar_$profilePicFileId'),
      imageUrl: profilePicFileId,
      radius: 17,
      useAppImage: true,
      containerName: 'user',
      userLevel: userLevel,
      backgroundColor: Colors.white24,
      fallbackChild: Text(
        fallbackText,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildExpandableCaption(String captionText) {
    const captionStyle = TextStyle(
      color: Colors.white,
      fontSize: 16,
      height: 1.24,
      fontWeight: FontWeight.w500,
    );
    final maxCaptionHeight = (MediaQuery.sizeOf(context).height * 0.30).clamp(
      120.0,
      300.0,
    );

    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.40),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hasOverflow = _captionExceedsCollapsedLines(
              caption: captionText,
              maxWidth: constraints.maxWidth,
              style: captionStyle,
              maxLines: 1,
            );
            final showExpandedScrollableCaption =
                hasOverflow && _isCaptionExpanded;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showExpandedScrollableCaption)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxCaptionHeight),
                    child: SingleChildScrollView(
                      child: Text(captionText, style: captionStyle),
                    ),
                  )
                else
                  // One line, with "See more" beside it: the video stays clear.
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          captionText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: captionStyle,
                        ),
                      ),
                      if (hasOverflow) ...[
                        const SizedBox(width: 8),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            setState(() => _isCaptionExpanded = true);
                          },
                          child: Text(
                            'See more',
                            style: TextStyle(
                              color: AppColors.getPrimary(context),
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                if (showExpandedScrollableCaption)
                  Align(
                    alignment: Alignment.centerRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        setState(() => _isCaptionExpanded = false);
                      },
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'See less',
                          style: TextStyle(
                            color: AppColors.getPrimary(context),
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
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

  bool _captionExceedsCollapsedLines({
    required String caption,
    required double maxWidth,
    required TextStyle style,
    required int maxLines,
  }) {
    if (caption.trim().isEmpty) return false;
    if (maxWidth <= 0 || maxWidth.isInfinite) {
      return caption.length > 220;
    }

    final textPainter = TextPainter(
      text: TextSpan(text: caption, style: style),
      maxLines: maxLines,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: maxWidth);

    return textPainter.didExceedMaxLines;
  }

  /// Landscape shows the video alone, so the status/navigation bars go too.
  void _syncImmersiveMode(bool landscape) {
    if (_immersiveApplied == landscape) return;
    _immersiveApplied = landscape;
    SystemChrome.setEnabledSystemUIMode(
      landscape ? SystemUiMode.immersiveSticky : SystemUiMode.manual,
      overlays: landscape ? null : SystemUiOverlay.values,
    );
  }

  @override
  void dispose() {
    if (_immersiveApplied) {
      _immersiveApplied = false;
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: SystemUiOverlay.values,
      );
    }
    _videoPrepareToken++;
    _notificationHeartbeatController.dispose();
    for (final controller in _preloadedVideoControllers.values) {
      controller.dispose();
    }
    _preloadedVideoControllers.clear();
    _preloadingVideoKeys.clear();
    _pageController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncImmersiveMode(isLandscape);
    });
    final activeItem = _currentVideoItem;
    final activeAuthorName = activeItem?.authorFullName?.trim() ?? '';
    final activeAuthorId = activeItem?.authorId?.trim() ?? '';
    final activeAuthorProfilePicFileId =
        activeItem?.authorProfilePicFileId?.trim() ?? '';
    final activeAuthorUserLevel = activeItem?.authorUserLevel;
    final activePostContent = activeItem?.postContent?.trim() ?? '';
    final activePostId = activeItem?.postId?.trim() ?? '';
    final activeReactionId = _currentReactionsByPostId[activePostId];
    final activeReactionCount = _reactionCountsByPostId[activePostId] ?? 0;
    final activeCommentCount =
        activePostId.isNotEmpty
            ? (_commentCountsByPostId[activePostId] ??
                ReportedContentVisibilityService.instance.adjustedCommentCount(
                  _currentUserId,
                  activePostId,
                  activeItem?.commentCount ?? 0,
                ))
            : (activeItem?.commentCount ?? 0);
    final activeShareCount = _shareCountForPost(
      activePostId,
      activeItem?.shareCount ?? 0,
    );
    final activeViewCount = _viewCountForPost(
      activePostId,
      activeItem?.viewCount ?? 0,
    );
    final isConnected = _connectedUserIds.contains(activeAuthorId);
    final canConnect =
        activeAuthorId.isNotEmpty &&
        activeAuthorId != _currentUserId &&
        !isConnected;
    final isConnecting = _requestingUserIds.contains(activeAuthorId);
    final isRequested = _requestedUserIds.contains(activeAuthorId);
    final canShowConnectButton =
        activeAuthorId.isNotEmpty && activeAuthorId != _currentUserId;
    final bottomOverlayRightInset = canShowConnectButton ? 12.0 : 84.0;
    // A sent request stays "Pending" until the other user accepts it; only an
    // accepted connection reads "Connected".
    final connectLabel =
        isConnected ? 'Connected' : (isRequested ? 'Pending' : 'Connect');
    final captionText = _stripHashtags(activePostContent);
    final hashtags = _extractHashtags(activePostContent);

    return Scaffold(
      backgroundColor: Colors.black,
      body: BlocListener<CommentBloc, CommentState>(
        listenWhen:
            (previous, current) => current is PostCommentCountUpdatedState,
        listener: (context, state) {
          if (state is! PostCommentCountUpdatedState) return;
          if (state.userId != null && state.userId != _currentUserId) return;
          final postId = state.postId.trim();
          if (postId.isEmpty) return;
          final isKnownPost = _videoItems.any(
            (item) => item.postId?.trim() == postId,
          );
          if (!isKnownPost) return;
          setState(() {
            _commentCountsByPostId[postId] =
                state.userId == null
                    ? ReportedContentVisibilityService.instance
                        .adjustedCommentCount(
                          _currentUserId,
                          postId,
                          state.newCount,
                        )
                    : (state.newCount < 0 ? 0 : state.newCount);
          });
        },
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: _onHorizontalDragStart,
          onHorizontalDragUpdate: _onHorizontalDragUpdate,
          onHorizontalDragEnd: _onHorizontalDragEnd,
          child: Stack(
            children: [
              if (_isPreparingFeed)
                const Center(child: _VeryfydVideoLoader())
              else if (_videoItems.isEmpty || _pageController == null)
                Center(
                  child: Text(
                    !_hasUserSwitchedTabs
                        ? 'Unable to load video'
                        : _selectedFeedTab == _FullscreenFeedTab.connection
                        ? 'No videos from your connections yet'
                        : 'No popular videos yet',
                    style: const TextStyle(color: Colors.white),
                  ),
                )
              else
                PageView.builder(
                  controller: _pageController,
                  scrollDirection: Axis.vertical,
                  physics:
                      _isCommentSheetOpen
                          ? const NeverScrollableScrollPhysics()
                          : null,
                  itemCount: _videoItems.length,
                  onPageChanged: (index) {
                    setState(() {
                      _currentIndex = index;
                      _isCaptionExpanded = false;
                    });
                    if (index >= 0 && index < _videoItems.length) {
                      _ensureCurrentReactionLoaded(
                        _videoItems[index].postId ?? '',
                      );
                      _ensureReactionCountLoaded(
                        _videoItems[index].postId ?? '',
                      );
                      _schedulePreloadUpcomingVideos(index);
                    }
                  },
                  itemBuilder: (context, index) {
                    final item = _videoItems[index];
                    final transferredController =
                        _takeInitialVideoControllerForItem(item);
                    final providedController =
                        transferredController ??
                        _takePreloadedControllerForItem(item);
                    return _FullscreenVideoPage(
                      key: ValueKey(
                        'fullscreen_video_${item.fileId ?? item.videoUrl}',
                      ),
                      videoUrl: item.videoUrl,
                      fileId: item.fileId,
                      postId: item.postId,
                      containerName: widget.containerName,
                      isActive:
                          index == _currentIndex && !_isNavigatingToProfile,
                      isMuted: false,
                      preloadedController: providedController,
                      ownsPreloadedController: transferredController == null,
                      onWatchProgressChanged: _handleWatchProgressChanged,
                      onPlaybackCompleted:
                          () => _handleVideoPlaybackCompleted(index),
                    );
                  },
                ),
              if (!isLandscape)
                IgnorePointer(
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color.fromRGBO(0, 0, 0, 0.45),
                          Color.fromRGBO(0, 0, 0, 0.08),
                          Color.fromRGBO(0, 0, 0, 0.50),
                        ],
                        stops: [0.0, 0.45, 1.0],
                      ),
                    ),
                  ),
                ),
              if (!isLandscape)
                Positioned(
                  top: topPadding + 8,
                  left: 12,
                  right: 12,
                  child: Row(
                    children: [
                      _buildTopPillIcon(
                        icon: Icons.close_rounded,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child:
                            _isCurrentCommunityVideo
                                ? const SizedBox.shrink()
                                : Center(
                                  // One feed is offered (Popular), so the pill is
                                  // only as wide as its label needs.
                                  child: FractionallySizedBox(
                                    widthFactor: 0.4,
                                    child: Container(
                                      height: 36.8,
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                          alpha: 0.34,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          18.4,
                                        ),
                                        border: Border.all(
                                          color: Colors.white24,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: GestureDetector(
                                              onTap:
                                                  () => _onFeedTabSelected(
                                                    _FullscreenFeedTab.popular,
                                                  ),
                                              child: AnimatedContainer(
                                                duration: const Duration(
                                                  milliseconds: 180,
                                                ),
                                                curve: Curves.easeOut,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color:
                                                      _selectedFeedTab ==
                                                              _FullscreenFeedTab
                                                                  .popular
                                                          ? Colors.white
                                                          : Colors.transparent,
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                ),
                                                child: Text(
                                                  'Popular',
                                                  style: TextStyle(
                                                    color:
                                                        _selectedFeedTab ==
                                                                _FullscreenFeedTab
                                                                    .popular
                                                            ? Colors.black
                                                            : Colors.white,
                                                    fontSize: 13.6,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                      ),
                      const SizedBox(width: 10),
                      BlocBuilder<NotificationBloc, NotificationState>(
                        buildWhen: (previous, current) {
                          if (previous is NotificationLoadedState &&
                              current is NotificationLoadedState) {
                            return previous.unreadCount != current.unreadCount;
                          }
                          return previous.runtimeType != current.runtimeType;
                        },
                        builder: (context, state) {
                          final unreadCount =
                              state is NotificationLoadedState
                                  ? state.unreadCount
                                  : 0;
                          return _buildTopPillIcon(
                            icon: Icons.notifications_none_rounded,
                            onTap: _openNotificationsPage,
                            badgeCount: unreadCount,
                            enableHeartbeat: unreadCount > 0,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              // The rail steps aside while the caption is expanded ("See more").
              if (!isLandscape &&
                  activePostId.isNotEmpty &&
                  !_isCaptionExpanded)
                Positioned(
                  right: 12,
                  // Above the author/caption block however tall it is, and
                  // below the top bar; the rail scales down if it must.
                  bottom: math.max(
                    170.0,
                    52 +
                        _bottomOverlayHeight +
                        12 -
                        MediaQuery.paddingOf(context).bottom,
                  ),
                  top: topPadding + 64,
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.bottomRight,
                      child: SafeArea(
                        top: false,
                        child: BlocListener<ReactionBloc, ReactionState>(
                          listenWhen: (previous, current) {
                            return current is NewReactionToggledState ||
                                current is NewReactionToggleErrorState;
                          },
                          listener: (context, state) {
                            if (state is NewReactionToggledState) {
                              final relatedPostId = state.contentId.trim();
                              if (relatedPostId.isEmpty) return;
                              final isKnownPost = _videoItems.any(
                                (item) => item.postId?.trim() == relatedPostId,
                              );
                              if (!isKnownPost) return;

                              final toggledReaction =
                                  _extractReactionIdFromToggleResult(
                                    state.result,
                                  );
                              if (toggledReaction != null) {
                                setState(() {
                                  _currentReactionsByPostId[relatedPostId] =
                                      toggledReaction.isEmpty
                                          ? null
                                          : toggledReaction;
                                });
                              }
                              unawaited(
                                _loadReactionCountForPost(relatedPostId),
                              );
                              unawaited(
                                Future<void>.delayed(
                                  const Duration(milliseconds: 250),
                                  () => _loadCurrentReactionForPost(
                                    relatedPostId,
                                  ),
                                ),
                              );
                            } else if (state is NewReactionToggleErrorState) {
                              final relatedPostId = state.contentId.trim();
                              if (relatedPostId.isEmpty) return;
                              final isKnownPost = _videoItems.any(
                                (item) => item.postId?.trim() == relatedPostId,
                              );
                              if (!isKnownPost) return;

                              unawaited(
                                _loadCurrentReactionForPost(relatedPostId),
                              );
                              unawaited(
                                _loadReactionCountForPost(relatedPostId),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(state.message)),
                              );
                            }
                          },
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              NewAnimatedReactionButton(
                                key: ValueKey(
                                  'fullscreen_reaction_$activePostId',
                                ),
                                contentId: activePostId,
                                contentType: 'post',
                                currentReactionId: activeReactionId,
                                compact: true,
                                alignPopupRight: true,
                                label: '',
                                canSelectReaction:
                                    (_, __) => _canReactAndComment,
                                onReactionSelected: (contentId, reactionId) {
                                  _toggleReactionForPost(
                                    postId: contentId,
                                    selectedReactionId: reactionId,
                                  );
                                },
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _formatReactionCount(activeReactionCount),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 16),
                              _buildRailAction(
                                icon: Icons.chat_bubble_outline_rounded,
                                onTap: () => _openCommentsForPost(activePostId),
                                label: _formatReactionCount(activeCommentCount),
                              ),
                              const SizedBox(height: 16),
                              _buildRailAction(
                                icon: Icons.visibility_outlined,
                                onTap: () {},
                                label: _formatReactionCount(activeViewCount),
                              ),
                              const SizedBox(height: 16),
                              _buildRailAction(
                                icon: Icons.send_rounded,
                                onTap:
                                    () => _showShareOptionsForPost(
                                      postId: activePostId,
                                      authorName: activeAuthorName,
                                      authorProfilePicFileId:
                                          activeAuthorProfilePicFileId,
                                      postContent: activePostContent,
                                    ),
                                label: _formatReactionCount(activeShareCount),
                              ),
                              const SizedBox(height: 16),
                              _buildRailAction(
                                icon: Icons.more_vert,
                                onTap:
                                    () => _showVideoPostOptions(
                                      postId: activePostId,
                                      authorId: activeAuthorId,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (!isLandscape &&
                  (activeAuthorName.isNotEmpty || activePostContent.isNotEmpty))
                Positioned(
                  left: 12,
                  right: bottomOverlayRightInset,
                  bottom: 52,
                  child: _MeasureHeight(
                    onHeight: (height) {
                      if ((height - _bottomOverlayHeight).abs() < 0.5) return;
                      setState(() => _bottomOverlayHeight = height);
                    },
                    child: SafeArea(
                      top: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (activeAuthorName.isNotEmpty)
                            Row(
                              children: [
                                if (activeAuthorName.isNotEmpty)
                                  _buildAuthorAvatar(
                                    activeAuthorName,
                                    activeAuthorProfilePicFileId,
                                    userLevel: activeAuthorUserLevel,
                                  ),
                                if (activeAuthorName.isNotEmpty)
                                  const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (activeAuthorName.isNotEmpty)
                                        GestureDetector(
                                          onTap:
                                              activeAuthorId.isNotEmpty
                                                  ? () => _openUserProfile(
                                                    activeAuthorId,
                                                  )
                                                  : null,
                                          behavior: HitTestBehavior.opaque,
                                          child: AccountDisplayName(
                                            realName: activeAuthorName,
                                            nickname:
                                                activeItem?.authorNickname ??
                                                '',
                                            useNickname:
                                                activeItem?.authorUseNickname ??
                                                false,
                                            authorId: activeAuthorId,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 17,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (canShowConnectButton) ...[
                                  const SizedBox(width: 10),
                                  _buildRailConnectButton(
                                    label: connectLabel,
                                    isConnecting: isConnecting,
                                    isConnected: isConnected || isRequested,
                                    // Pending: tapping it again cancels the request.
                                    onTap:
                                        isConnecting
                                            ? null
                                            : isRequested
                                            ? () => _cancelConnectionRequest(
                                              activeAuthorId,
                                            )
                                            : !canConnect
                                            ? null
                                            : () => _sendConnectionRequest(
                                              activeAuthorId,
                                            ),
                                  ),
                                ],
                              ],
                            ),
                          if (captionText.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            _buildExpandableCaption(captionText),
                          ],
                          if (hashtags.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 10,
                              runSpacing: 4,
                              children: [
                                for (final hashtag in hashtags)
                                  GestureDetector(
                                    onTap: () => _openHashtagPage(hashtag),
                                    behavior: HitTestBehavior.opaque,
                                    child: Text(
                                      hashtag,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FullscreenVideoItem {
  final String? fileId;
  final String? videoUrl;
  final String? postId;
  final String? groupId;
  final String? authorId;
  final String? authorFullName;
  final String? authorNickname;
  final bool authorUseNickname;
  final String? authorProfilePicFileId;
  final int? authorUserLevel;
  final String? postContent;
  final int? commentCount;
  final int? shareCount;
  final int? viewCount;

  const _FullscreenVideoItem({
    this.videoUrl,
    this.fileId,
    this.postId,
    this.groupId,
    this.authorId,
    this.authorFullName,
    this.authorNickname,
    this.authorUseNickname = false,
    this.authorProfilePicFileId,
    this.authorUserLevel,
    this.postContent,
    this.commentCount,
    this.shareCount,
    this.viewCount,
  });
}

class _FullscreenVideoPage extends StatefulWidget {
  final String? videoUrl;
  final String? fileId;
  final String? postId;
  final String containerName;
  final bool isActive;
  final bool isMuted;
  final VideoPlayerController? preloadedController;
  final bool ownsPreloadedController;
  final ValueChanged<PostWatchProgress>? onWatchProgressChanged;
  final VoidCallback? onPlaybackCompleted;

  const _FullscreenVideoPage({
    super.key,
    this.videoUrl,
    this.fileId,
    this.postId,
    required this.containerName,
    required this.isActive,
    required this.isMuted,
    this.preloadedController,
    this.ownsPreloadedController = true,
    this.onWatchProgressChanged,
    this.onPlaybackCompleted,
  });

  @override
  State<_FullscreenVideoPage> createState() => _FullscreenVideoPageState();
}

class _FullscreenVideoPageState extends State<_FullscreenVideoPage>
    with RouteAware {
  VideoPlayerController? _videoController;
  Timer? _playbackIconTimer;
  Timer? _playbackUpgradeTimer;
  final PlaybackPollSchedule _playbackPollSchedule = PlaybackPollSchedule();
  Timer? _watchProgressTimer;
  final MultimediaRepository _multimediaRepository = MultimediaRepository();
  final PostRepository _postRepository = PostRepository();
  static const Duration _completionThreshold = Duration(milliseconds: 220);
  // Progress is also sent when playback stops or ends, so a longer wait only
  // coarsens it while the video plays: 20 s instead of 5 s is a quarter of the
  // requests per viewer.
  static const Duration _watchProgressSyncInterval = Duration(seconds: 20);
  PageRoute<dynamic>? _subscribedRoute;

  bool _loading = false;
  bool _hasError = false;
  bool _showPlaybackIcon = false;
  bool _showPauseIcon = false;
  bool _isInitializing = false;
  bool _isFastForwarding = false;
  // Position (0..1) while the user drags the progress bar.
  double? _scrubFraction;
  // Landscape: buttons (rewind, play/pause, forward) show on tap and auto-hide.
  bool _landscapeControlsVisible = true;
  Timer? _landscapeControlsTimer;
  bool _wasPlayingBeforeScrub = false;
  bool _wasPlayingBeforeFastForward = true;
  bool _completionNotified = false;
  int _initToken = 0;
  bool _isCurrentSourceLikelyHls = false;
  bool _ownsCurrentController = true;
  bool _isSyncingWatchProgress = false;
  bool _canAutoInitializePlayer = true;
  double _lastSyncedPositionSeconds = 0;
  int _playbackUpgradeToken = 0;
  VideoPlaybackState _videoPlaybackState = VideoPlaybackState.unavailable;

  String get _controllerCacheKey {
    return _buildFullscreenVideoControllerCacheKey(
      containerName: widget.containerName,
      fileId: widget.fileId,
      videoUrl: widget.videoUrl,
    );
  }

  @override
  void initState() {
    super.initState();
    _setSourceDiagnostics(widget.videoUrl ?? widget.fileId ?? '');
    final preloaded = widget.preloadedController;
    if (preloaded != null &&
        preloaded.value.isInitialized &&
        _isAcceptableHlsController(preloaded)) {
      _adoptInitializedController(
        preloaded,
        ownsController: widget.ownsPreloadedController,
      );
      return;
    }
    if (preloaded != null &&
        widget.ownsPreloadedController &&
        !_isAcceptableHlsController(preloaded)) {
      preloaded.dispose();
    }
    if (preloaded != null &&
        !preloaded.value.isInitialized &&
        widget.ownsPreloadedController) {
      preloaded.dispose();
    }

    if (widget.isActive || _hasImmediateVideoUrl) {
      _initializePlayer();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is! PageRoute<dynamic>) return;
    if (_subscribedRoute == route) return;

    if (_subscribedRoute != null) {
      globalRouteObserver.unsubscribe(this);
    }

    _subscribedRoute = route;
    globalRouteObserver.subscribe(this, route);
  }

  bool get _hasImmediateVideoUrl {
    final url = widget.videoUrl?.trim();
    return url != null &&
        url.isNotEmpty &&
        VideoStreamSupport.tryParsePlayableVideoUri(url) != null;
  }

  String get _normalizedPostId => widget.postId?.trim() ?? '';

  bool get _canTrackWatchProgress => _normalizedPostId.isNotEmpty;

  /// Whether an already created controller can be adopted by this page. Any
  /// source qualifies: HLS, or the direct preview that plays while HLS is
  /// still being prepared (the page upgrades it once HLS is ready).
  bool _isAcceptableHlsController(VideoPlayerController? controller) {
    if (controller == null) return false;
    return controller.dataSource.trim().isNotEmpty;
  }

  Uri? _tryParsePlayableVideoUri(String value) {
    return VideoStreamSupport.tryParsePlayableVideoUri(value);
  }

  String _sanitizePlayableVideoUrl(String value) {
    final sanitized = value.trim();
    if (sanitized.isEmpty) {
      return '';
    }
    final videoUri = _tryParsePlayableVideoUri(sanitized);
    return videoUri?.toString() ?? '';
  }

  String _resolveBootstrapPlaybackUrl(VideoPlaybackState playbackState) {
    if (!playbackState.isProcessing) {
      return '';
    }
    return _resolveDirectFallbackPlaybackUrl(playbackState);
  }

  String _resolveDirectFallbackPlaybackUrl(
    VideoPlaybackState playbackState, {
    String excludeUrl = '',
  }) {
    final normalizedExcludedUrl = _sanitizePlayableVideoUrl(excludeUrl);
    final candidates = <String>[
      playbackState.previewUrl,
      widget.videoUrl ?? '',
      playbackState.playbackUrl,
    ];
    for (final candidate in candidates) {
      final normalizedCandidate = _sanitizePlayableVideoUrl(candidate);
      if (normalizedCandidate.isEmpty ||
          normalizedCandidate == normalizedExcludedUrl ||
          VideoStreamSupport.isHlsReference(normalizedCandidate)) {
        continue;
      }
      return normalizedCandidate;
    }
    return '';
  }

  VideoPlaybackState _playbackStateForControllerDataSource(String dataSource) {
    final normalizedDataSource = _sanitizePlayableVideoUrl(dataSource);
    if (normalizedDataSource.isEmpty) {
      return VideoPlaybackState.unavailable;
    }

    if (VideoStreamSupport.isHlsReference(normalizedDataSource)) {
      return _videoPlaybackState.copyWith(
        status: VideoPlaybackStatus.ready,
        playbackUrl: normalizedDataSource,
        streamMode: 'hls',
        shouldPoll: false,
        pollInterval: Duration.zero,
      );
    }

    if (_videoPlaybackState.isProcessing) {
      return _videoPlaybackState.copyWith(
        previewUrl: normalizedDataSource,
        streamMode: 'direct-preview',
      );
    }

    return _videoPlaybackState.copyWith(
      status: VideoPlaybackStatus.ready,
      playbackUrl: normalizedDataSource,
      previewUrl: normalizedDataSource,
      streamMode: 'direct-preview',
      shouldPoll: false,
      pollInterval: Duration.zero,
    );
  }

  bool get _shouldAutoUpgradeToHls {
    final fileId = widget.fileId?.trim() ?? '';
    return fileId.isNotEmpty &&
        _videoPlaybackState.isProcessing &&
        _videoPlaybackState.shouldPoll &&
        _resolveBootstrapPlaybackUrl(_videoPlaybackState).isNotEmpty;
  }

  void _cancelPlaybackUpgradePoll() {
    _playbackUpgradeTimer?.cancel();
    _playbackUpgradeTimer = null;
    _playbackUpgradeToken++;
    _playbackPollSchedule.reset();
  }

  void _schedulePlaybackUpgradePollIfNeeded() {
    if (!widget.isActive ||
        !_shouldAutoUpgradeToHls ||
        !RuntimeFlags.isEnabled(RuntimeFlags.playbackPoll)) {
      return;
    }

    // A poll already waiting for its turn is left alone: this is called on
    // every visibility change, and each call would restart the wait and move
    // the backoff on without anything having been asked.
    if (_playbackUpgradeTimer?.isActive ?? false) return;
    _playbackUpgradeTimer?.cancel();
    _playbackUpgradeToken++;
    final token = _playbackUpgradeToken;
    final delay = _playbackPollSchedule.next(_videoPlaybackState.pollInterval);
    // Prepared for too long: it is looked at again the next time it is shown.
    if (delay == null) return;
    _playbackUpgradeTimer = Timer(delay, () {
      unawaited(_pollForHlsUpgrade(token));
    });
  }

  Future<void> _pollForHlsUpgrade(int token) async {
    final fileId = widget.fileId?.trim() ?? '';
    if (!mounted ||
        token != _playbackUpgradeToken ||
        !widget.isActive ||
        fileId.isEmpty ||
        !_shouldAutoUpgradeToHls) {
      return;
    }

    VideoPlaybackState latestState;
    try {
      latestState = await _multimediaRepository
          .getVideoPlaybackState(widget.containerName, fileId)
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      if (mounted &&
          token == _playbackUpgradeToken &&
          _shouldAutoUpgradeToHls) {
        _schedulePlaybackUpgradePollIfNeeded();
      }
      return;
    }

    if (!mounted || token != _playbackUpgradeToken) {
      return;
    }

    if (!latestState.isReady) {
      final directUrl = widget.videoUrl?.trim() ?? '';
      final directVideoUri = _tryParsePlayableVideoUri(directUrl);
      if (latestState.isProcessing &&
          !latestState.hasPreviewPlayback &&
          directVideoUri != null &&
          !VideoStreamSupport.isHlsReference(directUrl)) {
        latestState = latestState.copyWith(
          previewUrl: directVideoUri.toString(),
        );
      }
      setState(() {
        _videoPlaybackState = latestState;
      });
      if (_shouldAutoUpgradeToHls) {
        _schedulePlaybackUpgradePollIfNeeded();
      }
      return;
    }

    final resolvedHlsUrl = _sanitizePlayableVideoUrl(latestState.playbackUrl);
    if (resolvedHlsUrl.isEmpty ||
        !VideoStreamSupport.isHlsReference(resolvedHlsUrl)) {
      setState(() {
        _videoPlaybackState = latestState;
      });
      return;
    }

    final activeController = _videoController;
    if (activeController != null &&
        activeController.value.isInitialized &&
        _sanitizePlayableVideoUrl(activeController.dataSource) ==
            resolvedHlsUrl) {
      setState(() {
        _videoPlaybackState = latestState;
      });
      return;
    }

    final hlsUri = _tryParsePlayableVideoUri(resolvedHlsUrl);
    if (hlsUri == null) {
      setState(() {
        _videoPlaybackState = latestState;
      });
      return;
    }

    try {
      final candidateController =
          await VideoStreamSupport.createAndInitializeNetworkController(
            hlsUri,
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
          );
      if (!mounted || token != _playbackUpgradeToken) {
        candidateController.dispose();
        return;
      }

      final previousController = _videoController;
      final shouldResumePlayback =
          previousController?.value.isPlaying ?? widget.isActive;
      final previousPosition =
          previousController?.value.position ?? Duration.zero;
      final candidateDuration = candidateController.value.duration;
      if (previousPosition > Duration.zero &&
          candidateDuration > Duration.zero) {
        final maxSeek =
            candidateDuration > const Duration(milliseconds: 250)
                ? candidateDuration - const Duration(milliseconds: 250)
                : candidateDuration;
        final safeTarget =
            previousPosition < maxSeek ? previousPosition : maxSeek;
        if (safeTarget > Duration.zero) {
          await candidateController.seekTo(safeTarget);
        }
      }

      _videoPlaybackState = latestState;
      _adoptInitializedController(
        candidateController,
        ownsController: true,
        autoPlay: shouldResumePlayback,
      );
      if (!shouldResumePlayback) {
        await candidateController.pause();
      }
    } catch (_) {
      if (mounted &&
          token == _playbackUpgradeToken &&
          _shouldAutoUpgradeToHls) {
        _schedulePlaybackUpgradePollIfNeeded();
      }
    }
  }

  void _setSourceDiagnostics(String rawSource) {
    _isCurrentSourceLikelyHls = VideoStreamSupport.isHlsReference(rawSource);
  }

  Future<VideoPlaybackState> _resolveVideoPlaybackState() async {
    final directUrl = widget.videoUrl?.trim() ?? '';
    final fileId = widget.fileId?.trim() ?? '';
    if (fileId.isNotEmpty) {
      var fileState = await _multimediaRepository.getVideoPlaybackState(
        widget.containerName,
        fileId,
      );
      final directVideoUri = _tryParsePlayableVideoUri(directUrl);
      if (fileState.isProcessing &&
          !fileState.hasPreviewPlayback &&
          directVideoUri != null &&
          !VideoStreamSupport.isHlsReference(directUrl)) {
        fileState = fileState.copyWith(previewUrl: directVideoUri.toString());
      }
      if (fileState.isReady || fileState.isProcessing || fileState.isFailed) {
        return fileState;
      }
    }

    if (directUrl.isNotEmpty) {
      final directVideoUri = _tryParsePlayableVideoUri(directUrl);
      if (directVideoUri != null &&
          !VideoStreamSupport.isHlsReference(directUrl)) {
        return VideoPlaybackState(
          status: VideoPlaybackStatus.ready,
          playbackUrl: directVideoUri.toString(),
          streamMode: 'direct-preview',
        );
      }
      final directState = await _multimediaRepository.getVideoPlaybackState(
        widget.containerName,
        directUrl,
      );
      if (directState.isReady ||
          directState.isProcessing ||
          directState.isFailed) {
        return directState;
      }
    }

    if (directUrl.isNotEmpty) {
      return _multimediaRepository.getVideoPlaybackState(
        widget.containerName,
        directUrl,
      );
    }

    return VideoPlaybackState.unavailable;
  }

  String _videoPlaybackMessage({bool preferFailureMessage = false}) {
    final explicitMessage = _videoPlaybackState.message.trim();
    if (explicitMessage.isNotEmpty) {
      return explicitMessage;
    }

    if (_videoPlaybackState.isProcessing) {
      return 'Video is still processing for streaming.';
    }
    if (preferFailureMessage || _videoPlaybackState.isFailed || _hasError) {
      return 'Unable to start the HLS video stream.';
    }
    return 'Video is not available for HLS playback yet.';
  }

  void _disposeController() {
    PlaybackBufferingGate.release(this);
    final controller = _videoController;
    controller?.removeListener(_onControllerTick);
    if (_ownsCurrentController && _canCacheController(controller)) {
      _storeControllerInCache(controller);
    } else if (_ownsCurrentController) {
      controller?.dispose();
    }
    _videoController = null;
    _ownsCurrentController = true;
  }

  bool _canCacheController(VideoPlayerController? controller) {
    if (controller == null || _controllerCacheKey.isEmpty) return false;
    try {
      return controller.value.isInitialized;
    } catch (_) {
      return false;
    }
  }

  void _storeControllerInCache(VideoPlayerController? controller) {
    if (controller == null) return;
    final key = _controllerCacheKey;
    if (isWidgetTreeBusy) {
      // Pausing notifies every listener of the controller at once. This runs
      // while a page is torn down (tab switch, leaving the video), when a
      // listener that calls setState would throw "widget tree was locked".
      runAfterFrame(() => _parkController(controller, key));
      return;
    }
    _parkController(controller, key);
  }

  void _parkController(VideoPlayerController controller, String key) {
    try {
      controller.pause();
    } catch (_) {
      controller.dispose();
      return;
    }
    _FullscreenVideoControllerCache.store(key, controller);
  }

  void _startWatchProgressSync() {
    if (!_canTrackWatchProgress || !widget.isActive) {
      return;
    }
    _watchProgressTimer ??= Timer.periodic(_watchProgressSyncInterval, (_) {
      unawaited(_syncWatchProgress());
    });
  }

  Future<void> _stopWatchProgressSync({
    bool flush = false,
    bool completed = false,
  }) async {
    _watchProgressTimer?.cancel();
    _watchProgressTimer = null;
    if (flush) {
      await _syncWatchProgress(force: true, completed: completed);
    }
  }

  /// Videos always start from the beginning, so the saved position is not
  /// restored; progress is still reported while watching.
  Future<void> _restoreWatchProgressIfNeeded(
    VideoPlayerController controller,
  ) async {
    _startWatchProgressSync();
  }

  Future<void> _syncWatchProgress({
    bool force = false,
    bool completed = false,
  }) async {
    if (!_canTrackWatchProgress || _isSyncingWatchProgress) {
      return;
    }

    final controller = _videoController;
    if (controller == null || !controller.value.isInitialized) {
      return;
    }

    if (!force && !widget.isActive) {
      return;
    }

    final durationSeconds = controller.value.duration.inMilliseconds / 1000;
    if (durationSeconds <= 0) {
      return;
    }

    final positionSeconds = controller.value.position.inMilliseconds / 1000;
    if (!force && positionSeconds <= 0.5) {
      return;
    }

    if (!force && (positionSeconds - _lastSyncedPositionSeconds).abs() < 2.0) {
      return;
    }

    _isSyncingWatchProgress = true;
    try {
      final progress = await _postRepository.updateWatchProgress(
        _normalizedPostId,
        mediaFileId: widget.fileId?.trim(),
        positionSeconds: positionSeconds,
        durationSeconds: durationSeconds,
        completed: completed,
      );
      _lastSyncedPositionSeconds = progress.positionSeconds;
      _emitWatchProgressChanged(progress);
    } catch (_) {
      // Non-blocking for playback.
    } finally {
      _isSyncingWatchProgress = false;
    }
  }

  void _emitWatchProgressChanged(PostWatchProgress progress) {
    if (!mounted) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onWatchProgressChanged?.call(progress);
    });
  }

  bool _isPlaybackAtEnd(VideoPlayerValue value) {
    if (!value.isInitialized) return false;
    if (value.isCompleted) return true;
    final duration = value.duration;
    if (duration <= Duration.zero) return false;
    final reachedEnd = value.position >= duration - _completionThreshold;
    return reachedEnd && !value.isPlaying;
  }

  void _onControllerTick() {
    if (isWidgetTreeBusy) {
      runAfterFrame(() {
        if (mounted) _onControllerTick();
      });
      return;
    }
    final controller = _videoController;
    if (controller == null || !controller.value.isInitialized) return;
    final value = controller.value;
    PlaybackBufferingGate.report(
      this,
      widget.isActive && value.isPlaying && value.isBuffering,
    );

    final atEnd = _isPlaybackAtEnd(value);
    if (!atEnd) {
      _completionNotified = false;
      return;
    }

    if (widget.isActive && !_completionNotified) {
      _completionNotified = true;
      unawaited(_syncWatchProgress(force: true, completed: true));
      widget.onPlaybackCompleted?.call();
    }
  }

  void _adoptInitializedController(
    VideoPlayerController controller, {
    required bool ownsController,
    bool? autoPlay,
  }) {
    _setSourceDiagnostics(controller.dataSource);

    controller
      ..setLooping(false)
      ..setVolume(widget.isMuted ? 0 : 1);

    controller.removeListener(_onControllerTick);
    controller.addListener(_onControllerTick);

    final shouldPlay = autoPlay ?? widget.isActive;
    if (shouldPlay) {
      unawaited(controller.play());
    } else {
      controller.pause();
    }

    unawaited(_restoreWatchProgressIfNeeded(controller));

    _completionNotified = false;
    _disposeController();

    if (!mounted) {
      _videoController = controller;
      _ownsCurrentController = ownsController;
      _loading = false;
      _hasError = false;
      _canAutoInitializePlayer = true;
      _videoPlaybackState = _playbackStateForControllerDataSource(
        controller.dataSource,
      );
      if (_isCurrentSourceLikelyHls) {
        _cancelPlaybackUpgradePoll();
      } else if (_shouldAutoUpgradeToHls) {
        _schedulePlaybackUpgradePollIfNeeded();
      }
      return;
    }

    setState(() {
      _videoController = controller;
      _ownsCurrentController = ownsController;
      _loading = false;
      _hasError = false;
      _canAutoInitializePlayer = true;
      _videoPlaybackState = _playbackStateForControllerDataSource(
        controller.dataSource,
      );
    });
    if (_isCurrentSourceLikelyHls) {
      _cancelPlaybackUpgradePoll();
    } else if (_shouldAutoUpgradeToHls) {
      _schedulePlaybackUpgradePollIfNeeded();
    }
  }

  Future<void> _initializePlayer() async {
    if (_isInitializing) return;
    // The video being opened has the network to itself until it is ready:
    // saving or preloading upcoming videos waits meanwhile.
    if (widget.isActive) PlaybackBufferingGate.report(this, true);
    try {
      await _initializePlayerInternal();
    } finally {
      PlaybackBufferingGate.report(this, false);
    }
  }

  Future<void> _initializePlayerInternal() async {
    if (_isInitializing) return;
    _isInitializing = true;
    final initToken = ++_initToken;

    final cachedController = _FullscreenVideoControllerCache.take(
      _controllerCacheKey,
    );
    if (cachedController != null) {
      if (!mounted || initToken != _initToken) {
        _FullscreenVideoControllerCache.store(
          _controllerCacheKey,
          cachedController,
        );
        _isInitializing = false;
        return;
      }
      _adoptInitializedController(cachedController, ownsController: true);
      _isInitializing = false;
      return;
    }

    if (_controllerCacheKey.isNotEmpty) {
      await _FullscreenVideoControllerCache.waitForWarmup(_controllerCacheKey);
      if (!mounted || initToken != _initToken) {
        _isInitializing = false;
        return;
      }

      final warmedController = _FullscreenVideoControllerCache.take(
        _controllerCacheKey,
      );
      if (warmedController != null) {
        _adoptInitializedController(warmedController, ownsController: true);
        _isInitializing = false;
        return;
      }
    }

    if (mounted) {
      setState(() {
        _loading = true;
        _hasError = false;
      });
    }

    _canAutoInitializePlayer = false;
    late final VideoPlaybackState playbackState;
    try {
      playbackState = await _resolveVideoPlaybackState().timeout(
        const Duration(seconds: 35),
      );
    } catch (_) {
      if (!mounted || initToken != _initToken) {
        _isInitializing = false;
        return;
      }
      _videoPlaybackState = const VideoPlaybackState(
        status: VideoPlaybackStatus.failed,
        message: 'Unable to load HLS playback state.',
      );
      setState(() {
        _loading = false;
        _hasError = true;
      });
      _isInitializing = false;
      return;
    }
    if (!mounted || initToken != _initToken) {
      _isInitializing = false;
      return;
    }

    _videoPlaybackState = playbackState;
    final readyPlaybackUrl =
        playbackState.isReady
            ? _sanitizePlayableVideoUrl(playbackState.playbackUrl)
            : '';
    final resolvedUrl =
        readyPlaybackUrl.isNotEmpty
            ? readyPlaybackUrl
            : _resolveDirectFallbackPlaybackUrl(playbackState);
    if (resolvedUrl.isEmpty) {
      setState(() {
        _loading = false;
        _hasError =
            playbackState.isFailed ||
            playbackState.status == VideoPlaybackStatus.unavailable;
      });
      _isInitializing = false;
      return;
    }
    final videoUri = _tryParsePlayableVideoUri(resolvedUrl);
    if (videoUri == null) {
      _videoPlaybackState = const VideoPlaybackState(
        status: VideoPlaybackStatus.failed,
        message: 'Invalid HLS playback URL.',
      );
      setState(() {
        _loading = false;
        _hasError = true;
      });
      _isInitializing = false;
      return;
    }
    _setSourceDiagnostics(videoUri.toString());

    try {
      final controller =
          await VideoStreamSupport.createAndInitializeNetworkController(
            videoUri,
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
          );
      if (!mounted || initToken != _initToken) {
        controller.dispose();
        _isInitializing = false;
        return;
      }

      _adoptInitializedController(
        controller,
        ownsController: true,
        autoPlay: widget.isActive,
      );
    } catch (error) {
      final recoveredWithFallback =
          await _tryInitializeDirectFallbackController(
            initToken,
            failedSource: resolvedUrl,
            autoPlay: widget.isActive,
          );
      if (recoveredWithFallback) {
        return;
      }
      if (!mounted || initToken != _initToken) {
        _isInitializing = false;
        return;
      }
      _videoPlaybackState = const VideoPlaybackState(
        status: VideoPlaybackStatus.failed,
        message: 'Unable to start HLS playback.',
      );
      setState(() {
        _hasError = true;
        _loading = false;
      });
    } finally {
      _isInitializing = false;
    }
  }

  Future<bool> _tryInitializeDirectFallbackController(
    int initToken, {
    required String failedSource,
    required bool autoPlay,
  }) async {
    final fallbackUrl = _resolveDirectFallbackPlaybackUrl(
      _videoPlaybackState,
      excludeUrl: failedSource,
    );
    if (fallbackUrl.isEmpty) {
      return false;
    }

    final fallbackUri = _tryParsePlayableVideoUri(fallbackUrl);
    if (fallbackUri == null) {
      return false;
    }

    try {
      final fallbackController =
          await VideoStreamSupport.createAndInitializeNetworkController(
            fallbackUri,
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
          );
      if (!mounted || initToken != _initToken) {
        fallbackController.dispose();
        return true;
      }
      _adoptInitializedController(
        fallbackController,
        ownsController: true,
        autoPlay: autoPlay,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  void _togglePlayback() {
    final controller = _videoController;
    if (controller == null || !controller.value.isInitialized) return;
    if (_isFastForwarding) return;

    final shouldPlay = !controller.value.isPlaying;
    if (shouldPlay) {
      controller.play();
    } else {
      controller.pause();
    }

    _playbackIconTimer?.cancel();
    setState(() {
      _showPlaybackIcon = true;
      _showPauseIcon = !shouldPlay;
    });
    _playbackIconTimer = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      setState(() => _showPlaybackIcon = false);
    });
  }

  static const Duration _seekStep = Duration(seconds: 10);
  static const Duration _landscapeControlsHideDelay = Duration(seconds: 3);

  /// Shows the landscape buttons; while playing they hide again after a few
  /// seconds, and they stay while paused.
  void _showLandscapeControls() {
    _landscapeControlsTimer?.cancel();
    if (!_landscapeControlsVisible && mounted) {
      setState(() => _landscapeControlsVisible = true);
    }
    final controller = _videoController;
    if (controller == null || !controller.value.isPlaying) return;
    _landscapeControlsTimer = Timer(_landscapeControlsHideDelay, () {
      if (!mounted) return;
      final current = _videoController;
      if (current == null || !current.value.isPlaying) return;
      setState(() => _landscapeControlsVisible = false);
    });
  }

  void _toggleLandscapeControls() {
    if (_landscapeControlsVisible) {
      _landscapeControlsTimer?.cancel();
      setState(() => _landscapeControlsVisible = false);
    } else {
      _showLandscapeControls();
    }
  }

  void _seekBy(Duration delta) {
    final controller = _videoController;
    if (controller == null || !controller.value.isInitialized) return;
    final target = _clampPosition(
      controller.value.position + delta,
      controller.value.duration,
    );
    unawaited(controller.seekTo(target));
    _showLandscapeControls();
  }

  void _togglePlayPauseButton() {
    final controller = _videoController;
    if (controller == null || !controller.value.isInitialized) return;
    if (_isFastForwarding) return;
    if (controller.value.isPlaying) {
      unawaited(controller.pause());
    } else {
      unawaited(controller.play());
    }
    // Shown now; the auto-hide is armed once the state change lands.
    _landscapeControlsTimer?.cancel();
    if (!_landscapeControlsVisible) {
      setState(() => _landscapeControlsVisible = true);
    }
    Timer(const Duration(milliseconds: 120), () {
      if (mounted) _showLandscapeControls();
    });
  }

  Widget _buildLandscapeControls(VideoPlayerController controller) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        return VideoTransportControls(
          isPlaying: value.isPlaying,
          visible: _landscapeControlsVisible,
          onRewind: () => _seekBy(-_seekStep),
          onTogglePlay: _togglePlayPauseButton,
          onForward: () => _seekBy(_seekStep),
        );
      },
    );
  }

  void _startFastForward() {
    final controller = _videoController;
    if (controller == null || !controller.value.isInitialized) return;
    if (_isFastForwarding) return;

    _wasPlayingBeforeFastForward = controller.value.isPlaying;
    if (!_wasPlayingBeforeFastForward) {
      unawaited(controller.play());
    }
    unawaited(controller.setPlaybackSpeed(2.0));

    if (mounted) {
      setState(() => _isFastForwarding = true);
    }
  }

  void _stopFastForward({bool restorePlayback = true}) {
    final wasFastForwarding = _isFastForwarding;
    final controller = _videoController;

    if (controller != null && controller.value.isInitialized) {
      unawaited(controller.setPlaybackSpeed(1.0));
      if (restorePlayback && !_wasPlayingBeforeFastForward) {
        controller.pause();
      }
    }

    _wasPlayingBeforeFastForward = true;
    // Also called from dispose, where the tree is locked and setState throws.
    if (wasFastForwarding && mounted && !isWidgetTreeBusy) {
      setState(() => _isFastForwarding = false);
    } else {
      _isFastForwarding = false;
    }
  }

  Duration _clampPosition(Duration position, Duration duration) {
    if (duration <= Duration.zero) return Duration.zero;
    if (position <= Duration.zero) return Duration.zero;
    if (position >= duration) return duration;
    return position;
  }

  Widget _buildPlaybackControl(VideoPlayerValue value, IconData iconData) {
    final duration = value.duration;
    final hasDuration = duration > Duration.zero;
    final currentPosition = value.position;
    final progress =
        hasDuration
            ? (_clampPosition(currentPosition, duration).inMilliseconds /
                    duration.inMilliseconds)
                .clamp(0.0, 1.0)
            : 0.0;

    final showProgress = !value.isPlaying && hasDuration;

    return SizedBox(
      width: 82,
      height: 82,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (showProgress)
            SizedBox.expand(
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 3.2,
                  backgroundColor: Colors.white24,
                  valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              ),
            ),
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.45),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white24),
            ),
            alignment: Alignment.center,
            child: Icon(iconData, color: Colors.white, size: 44),
          ),
        ],
      ),
    );
  }

  Widget _buildCenterPlaybackOverlay(VideoPlayerValue value) {
    final isPaused = !value.isPlaying;
    final showOverlay = isPaused || _showPlaybackIcon;
    if (!showOverlay || _isFastForwarding) {
      return const SizedBox.shrink();
    }

    final iconData =
        isPaused && !(_showPlaybackIcon && _showPauseIcon)
            ? Icons.play_arrow
            : (_showPauseIcon ? Icons.pause : Icons.play_arrow);

    return IgnorePointer(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: showOverlay ? 1 : 0,
        child: Center(child: _buildPlaybackControl(value, iconData)),
      ),
    );
  }

  Widget _buildBottomSeekBar(VideoPlayerController controller) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(14, 0, 14, 6),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            final totalMs = value.duration.inMilliseconds;
            final scrubbing = _scrubFraction != null;
            final progress =
                scrubbing
                    ? _scrubFraction!
                    : (totalMs > 0
                        ? value.position.inMilliseconds / totalMs
                        : 0.0);
            var buffered = 0.0;
            if (totalMs > 0 && value.buffered.isNotEmpty) {
              buffered = value.buffered.last.end.inMilliseconds / totalMs;
            }

            final hasDuration = totalMs > 0;
            final shownPosition =
                scrubbing
                    ? Duration(
                      milliseconds: (totalMs * _scrubFraction!).round(),
                    )
                    : value.position;

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasDuration)
                  IgnorePointer(
                    child: _buildPlaybackTimes(
                      shownPosition,
                      value.duration,
                      emphasized: scrubbing,
                    ),
                  ),
                GoldProgressBar(
                  progress: progress,
                  buffered: buffered,
                  onScrubStart: () => _startScrub(controller),
                  onScrub: (fraction) => _scrubTo(controller, fraction),
                  onScrubEnd: (fraction) => _endScrub(controller, fraction),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Elapsed and total time above the progress bar, as `0:42 / 12:45`.
  Widget _buildPlaybackTimes(
    Duration position,
    Duration duration, {
    required bool emphasized,
  }) {
    final style = TextStyle(
      color: Colors.white.withValues(alpha: emphasized ? 1 : 0.85),
      fontSize: emphasized ? 14 : 12,
      fontWeight: emphasized ? FontWeight.w700 : FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
      shadows: const [Shadow(color: Colors.black54, blurRadius: 4)],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(formatVideoTime(position), style: style),
          Text(formatVideoTime(duration), style: style),
        ],
      ),
    );
  }

  void _startScrub(VideoPlayerController controller) {
    if (_scrubFraction != null) return;
    _wasPlayingBeforeScrub = controller.value.isPlaying;
    if (_wasPlayingBeforeScrub) controller.pause();
    setState(() => _scrubFraction = _currentFraction(controller));
  }

  double _currentFraction(VideoPlayerController controller) {
    final totalMs = controller.value.duration.inMilliseconds;
    if (totalMs <= 0) return 0;
    return (controller.value.position.inMilliseconds / totalMs)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  void _scrubTo(VideoPlayerController controller, double fraction) {
    final totalMs = controller.value.duration.inMilliseconds;
    if (totalMs <= 0) return;
    setState(() => _scrubFraction = fraction);
    unawaited(
      controller.seekTo(Duration(milliseconds: (totalMs * fraction).round())),
    );
  }

  void _endScrub(VideoPlayerController controller, double fraction) {
    if (_scrubFraction == null) return;
    final totalMs = controller.value.duration.inMilliseconds;
    if (totalMs > 0) {
      unawaited(
        controller.seekTo(Duration(milliseconds: (totalMs * fraction).round())),
      );
    }
    setState(() => _scrubFraction = null);
    if (_wasPlayingBeforeScrub && mounted) {
      unawaited(controller.play());
    }
    _wasPlayingBeforeScrub = false;
  }

  void _pauseForCoveredRoute() {
    _cancelPlaybackUpgradePoll();
    _stopFastForward(restorePlayback: false);
    _videoController?.pause();
    unawaited(_stopWatchProgressSync(flush: true));
  }

  void _resumeAfterRouteReveal() {
    if (!widget.isActive) return;
    final controller = _videoController;
    if (controller != null && controller.value.isInitialized) {
      unawaited(controller.play());
      _startWatchProgressSync();
      _schedulePlaybackUpgradePollIfNeeded();
      return;
    }
    if (!_isInitializing && _canAutoInitializePlayer) {
      _initializePlayer();
    }
  }

  @override
  void didPushNext() {
    _pauseForCoveredRoute();
  }

  @override
  void didPopNext() {
    _resumeAfterRouteReveal();
  }

  @override
  void didUpdateWidget(covariant _FullscreenVideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);

    final sourceChanged =
        oldWidget.videoUrl != widget.videoUrl ||
        oldWidget.fileId != widget.fileId ||
        oldWidget.containerName != widget.containerName;

    if (sourceChanged) {
      _cancelPlaybackUpgradePoll();
      _stopFastForward(restorePlayback: false);
      _lastSyncedPositionSeconds = 0;
      _canAutoInitializePlayer = true;
      _videoPlaybackState = VideoPlaybackState.unavailable;
      _setSourceDiagnostics(widget.videoUrl ?? widget.fileId ?? '');
      _initToken++;
      unawaited(_stopWatchProgressSync(flush: true));
      _disposeController();
      _loading = false;
      _hasError = false;
      _completionNotified = false;
      final preloaded = widget.preloadedController;
      if (preloaded != null &&
          preloaded.value.isInitialized &&
          _isAcceptableHlsController(preloaded)) {
        _adoptInitializedController(
          preloaded,
          ownsController: widget.ownsPreloadedController,
        );
      } else if (preloaded != null &&
          widget.ownsPreloadedController &&
          !_isAcceptableHlsController(preloaded)) {
        preloaded.dispose();
      } else if (widget.isActive || _hasImmediateVideoUrl) {
        _initializePlayer();
      }
      return;
    }

    if (_videoController == null &&
        widget.preloadedController != null &&
        widget.preloadedController!.value.isInitialized &&
        _isAcceptableHlsController(widget.preloadedController)) {
      _adoptInitializedController(
        widget.preloadedController!,
        ownsController: widget.ownsPreloadedController,
      );
    }

    final controller = _videoController;

    if (controller != null && oldWidget.isMuted != widget.isMuted) {
      controller.setVolume(widget.isMuted ? 0 : 1);
    }

    if (oldWidget.isActive != widget.isActive) {
      if (widget.isActive) {
        if (controller != null) {
          unawaited(controller.play());
          _startWatchProgressSync();
          _schedulePlaybackUpgradePollIfNeeded();
        } else if (widget.preloadedController != null &&
            widget.preloadedController!.value.isInitialized &&
            _isAcceptableHlsController(widget.preloadedController)) {
          _adoptInitializedController(
            widget.preloadedController!,
            ownsController: widget.ownsPreloadedController,
          );
        } else if (!_isInitializing && _canAutoInitializePlayer) {
          _initializePlayer();
        }
      } else {
        _cancelPlaybackUpgradePoll();
        _stopFastForward(restorePlayback: false);
        controller?.pause();
        unawaited(_stopWatchProgressSync(flush: true));
      }
    } else if (widget.isActive &&
        controller == null &&
        !_isInitializing &&
        _canAutoInitializePlayer) {
      if (widget.preloadedController != null &&
          widget.preloadedController!.value.isInitialized &&
          _isAcceptableHlsController(widget.preloadedController)) {
        _adoptInitializedController(
          widget.preloadedController!,
          ownsController: widget.ownsPreloadedController,
        );
      } else {
        _initializePlayer();
      }
    }

    final incomingPreloaded = widget.preloadedController;
    if (incomingPreloaded != null &&
        incomingPreloaded != _videoController &&
        incomingPreloaded != oldWidget.preloadedController &&
        widget.ownsPreloadedController) {
      incomingPreloaded.removeListener(_onControllerTick);
      incomingPreloaded.dispose();
    }
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      globalRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    _cancelPlaybackUpgradePoll();
    _stopFastForward(restorePlayback: false);
    _initToken++;
    _playbackIconTimer?.cancel();
    _landscapeControlsTimer?.cancel();
    unawaited(_stopWatchProgressSync(flush: true));
    _disposeController();
    super.dispose();
  }

  Widget _buildVideoContent() {
    if (_loading) {
      return _loadingPlaceholder();
    }

    if (_videoPlaybackState.isProcessing &&
        _videoController == null &&
        _resolveBootstrapPlaybackUrl(_videoPlaybackState).isEmpty) {
      return _processingPlaceholder();
    }

    if (_hasError) {
      return _errorPlaceholder();
    }

    if (_videoController == null) {
      if (widget.isActive &&
          _isInitializing &&
          _videoPlaybackState.status != VideoPlaybackStatus.unavailable) {
        return _loadingPlaceholder();
      }
      // Not started yet (for example the next video while swiping): show its
      // poster rather than black.
      return _poster(BoxFit.contain);
    }

    final controller = _videoController!;
    final videoSize = controller.value.size;
    // The video is shown as it is, whole and at its own aspect ratio, never
    // cropped to fill the screen. In landscape only the video is drawn.
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    const videoFit = BoxFit.contain;

    return GestureDetector(
      // Landscape has buttons for play/pause, so a tap only shows or hides them.
      onTap: isLandscape ? _toggleLandscapeControls : _togglePlayback,
      onLongPressStart: (_) => _startFastForward(),
      onLongPressEnd: (_) => _stopFastForward(),
      onLongPressCancel: () => _stopFastForward(),
      behavior: HitTestBehavior.opaque,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRect(
            child: FittedBox(
              fit: videoFit,
              alignment: Alignment.center,
              child: SizedBox(
                width: videoSize.width,
                height: videoSize.height,
                child: VideoPlayer(controller),
              ),
            ),
          ),
          // Keeps the poster up until the first frame is on screen, so the
          // texture's initial black frame is never visible.
          ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              if (value.position != Duration.zero) {
                return const SizedBox.shrink();
              }
              return IgnorePointer(
                child: _poster(videoFit, backgroundColor: Colors.transparent),
              );
            },
          ),
          if (!isLandscape)
            ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                return Stack(
                  fit: StackFit.expand,
                  children: [_buildCenterPlaybackOverlay(value)],
                );
              },
            ),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 150),
            opacity: _isFastForwarding ? 1 : 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white30),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.fast_forward_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                    SizedBox(width: 6),
                    Text(
                      '2x',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              if (!value.isBuffering || _isFastForwarding) {
                return const SizedBox.shrink();
              }
              return const Center(
                child: _VeryfydVideoLoader(
                  size: 50,
                  logoSize: 22,
                  strokeWidth: 2.6,
                ),
              );
            },
          ),
          if (isLandscape) _buildLandscapeControls(controller),
          // In landscape the bar hides and shows together with the buttons.
          if (isLandscape)
            IgnorePointer(
              ignoring: !_landscapeControlsVisible,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: _landscapeControlsVisible ? 1 : 0,
                child: _buildBottomSeekBar(controller),
              ),
            )
          else
            _buildBottomSeekBar(controller),
        ],
      ),
    );
  }

  Widget _statusPlaceholder({
    required IconData icon,
    required String title,
    required String message,
    bool showSpinner = false,
  }) {
    final normalizedTitle = title.trim();
    final normalizedMessage = message.trim();
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showSpinner)
              const _VeryfydVideoLoader()
            else
              Icon(icon, color: Colors.white70, size: 34),
            if (normalizedTitle.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                normalizedTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            if (normalizedMessage.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                normalizedMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Source for the poster frame: the direct file when the API gave one, else
  /// the URL this page was opened with, else the playback URL.
  String get _posterSourceUrl {
    final candidates = <String>[
      _videoPlaybackState.previewUrl,
      widget.videoUrl ?? '',
      _videoPlaybackState.playbackUrl,
    ];
    for (final candidate in candidates) {
      final sanitized = _sanitizePlayableVideoUrl(candidate);
      if (sanitized.isNotEmpty) return sanitized;
    }
    return '';
  }

  Widget _poster(BoxFit fit, {Color backgroundColor = Colors.black}) {
    return VideoPoster(
      containerName: widget.containerName,
      fileId: widget.fileId,
      videoUrl: _posterSourceUrl,
      fit: fit,
      backgroundColor: backgroundColor,
    );
  }

  /// Poster frame with a loader on top (Facebook/TikTok style) instead of a
  /// black screen with text while the video is still loading.
  Widget _loadingPlaceholder() {
    return Stack(
      fit: StackFit.expand,
      children: [
        _poster(BoxFit.contain),
        const Center(child: _VeryfydVideoLoader()),
      ],
    );
  }

  Widget _processingPlaceholder() => _loadingPlaceholder();

  Widget _errorPlaceholder() {
    return _statusPlaceholder(
      icon: Icons.error_outline,
      title: 'Video unavailable',
      message: _videoPlaybackMessage(preferFailureMessage: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: SizedBox.expand(child: _buildVideoContent()),
    );
  }
}

class _VeryfydVideoLoader extends StatefulWidget {
  const _VeryfydVideoLoader({
    this.size = 54,
    this.logoSize = 26,
    this.strokeWidth = 2.8,
  });

  final double size;
  final double logoSize;
  final double strokeWidth;

  @override
  State<_VeryfydVideoLoader> createState() => _VeryfydVideoLoaderState();
}

class _VeryfydVideoLoaderState extends State<_VeryfydVideoLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotationController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat();

  @override
  void dispose() {
    _rotationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final surfaceSize = math.max(
      widget.size - (widget.strokeWidth * 5.5),
      widget.logoSize + 14,
    );
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Center(
        child: Container(
          width: surfaceSize,
          height: surfaceSize,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.88),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: AnimatedBuilder(
            animation: _rotationController,
            child: Image.asset(
              AppColors.logoPath,
              width: widget.logoSize,
              height: widget.logoSize,
              fit: BoxFit.contain,
            ),
            builder: (context, child) {
              final angle = _rotationController.value * 2 * math.pi;
              return Transform(
                alignment: Alignment.center,
                transform:
                    Matrix4.identity()
                      ..setEntry(3, 2, 0.0012)
                      ..rotateY(angle),
                child: child,
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Reports the height of [child] after layout and whenever it changes, so
/// overlays placed relative to it can follow its size.
class _MeasureHeight extends StatefulWidget {
  const _MeasureHeight({required this.onHeight, required this.child});

  final ValueChanged<double> onHeight;
  final Widget child;

  @override
  State<_MeasureHeight> createState() => _MeasureHeightState();
}

class _MeasureHeightState extends State<_MeasureHeight> {
  void _measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final size = context.size;
      if (size != null) widget.onHeight(size.height);
    });
  }

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(covariant _MeasureHeight oldWidget) {
    super.didUpdateWidget(oldWidget);
    _measure();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _measure();
        return false;
      },
      child: SizeChangedLayoutNotifier(child: widget.child),
    );
  }
}
