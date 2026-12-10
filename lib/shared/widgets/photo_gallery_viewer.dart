import 'package:veryfyd/core/utils/pulse_animation.dart';
import 'package:veryfyd/shared/widgets/account_display_name.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_gallery_saver_plus/image_gallery_saver_plus.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/connection/services/connections_cache.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/services/reported_content_visibility_service.dart';
import 'package:veryfyd/core/utils/android_storage_utils.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_state.dart';
import 'package:veryfyd/features/comment/widgets/comments_bottom_sheet.dart';
import 'package:veryfyd/features/notification/bloc/notification_bloc.dart';
import 'package:veryfyd/features/notification/bloc/notification_state.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';
import 'package:veryfyd/features/reaction/widgets/new_animated_reaction/new_animated_reaction_button.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';

class _GalleryConstants {
  static const Duration fadeAnimationDuration = Duration(milliseconds: 300);
  static const Duration zoomAnimationDuration = Duration(milliseconds: 280);
  static const Curve zoomAnimationCurve = Curves.fastOutSlowIn;
  static const int preloadCount = 2;
}

class PhotoGalleryViewer extends StatefulWidget {
  final List<String> imageFileIds;
  final int initialIndex;
  final String containerName;
  final String? content;
  final bool enableDownload;
  final String? postId;
  final String? initialReactionId;
  final int initialReactionCount;
  final int initialCommentCount;
  final int initialShareCount;
  final int initialViewCount;
  final bool isVerifiedUser;
  final String? authorId;
  final String? authorName;
  final String? authorUsername;
  final bool authorUseNickname;
  final String? authorProfilePicFileId;
  final int? authorUserLevel;

  const PhotoGalleryViewer({
    super.key,
    required this.imageFileIds,
    this.initialIndex = 0,
    this.containerName = 'user',
    this.content,
    this.enableDownload = true,
    this.postId,
    this.initialReactionId,
    this.initialReactionCount = 0,
    this.initialCommentCount = 0,
    this.initialShareCount = 0,
    this.initialViewCount = 0,
    this.isVerifiedUser = false,
    this.authorId,
    this.authorName,
    this.authorUsername,
    this.authorUseNickname = false,
    this.authorProfilePicFileId,
    this.authorUserLevel,
  }) : assert(initialIndex >= 0 && initialIndex < imageFileIds.length);

  @override
  State<PhotoGalleryViewer> createState() => _PhotoGalleryViewerState();
}

class _PhotoGalleryViewerState extends State<PhotoGalleryViewer>
    with TickerProviderStateMixin {
  static const double _maxZoomScale = 3.5;
  static const double _zoomedInScale =
      1.0; // 1.0 = contained scale, comfortable for viewing details
  static const double _zoomThreshold =
      0.8; // Threshold to determine if zoomed in

  late PageController _pageController;
  int _currentIndex = 0;
  bool _showUI = true;
  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;

  bool _isDownloading = false;

  final ImageRepository _imageRepository = ImageRepository();
  final Map<int, String> _preloadedUrls = {};
  final Set<int> _loadingIndices = {};

  final Map<int, PhotoViewController> _photoViewControllers = {};
  final Map<int, double> _currentZoomLevels = {};
  final Map<int, bool> _isZoomedIn = {};
  final Map<int, double> _initialScales =
      {}; // Store initial scales for each image
  AnimationController? _zoomAnimationController;
  Animation<double>? _zoomAnimation;

  // Drag-to-dismiss constants
  static const double _dragDismissThreshold =
      150.0; // Minimum drag distance to trigger dismiss
  static const double _dragVelocityThreshold =
      700.0; // Minimum velocity to trigger dismiss (pixels/second)
  static const double _dragFullOpacityDistance =
      300.0; // Distance at which background becomes fully transparent
  static const Duration _dragAnimationDuration = Duration(
    milliseconds: 300,
  ); // Spring-back animation duration
  static const Curve _dragAnimationCurve =
      Curves.easeOutCubic; // Spring-back animation curve

  // Drag-to-dismiss state
  Offset _dragOffset = Offset.zero;
  double _dragOpacity = 1.0;
  bool _isDragging = false;
  AnimationController? _dragAnimationController;
  String _mediaId = '';
  String? _currentReactionId;
  int _reactionCount = 0;
  int _commentCount = 0;
  int _shareCount = 0;
  bool _isNavigatingToNotifications = false;
  late final AnimationController _notificationHeartbeatController;
  final Set<String> _loadingReactionPostIds = <String>{};
  final Set<String> _loadingReactionCountPostIds = <String>{};
  final Set<String> _loadingFollowerUserIds = <String>{};
  final Set<String> _requestingUserIds = <String>{};
  final Set<String> _requestedUserIds = <String>{};
  final Set<String> _connectedUserIds = <String>{};
  bool _isLoadingConnectedUsers = false;
  String _currentUserId = '';
  int _followerCount = 0;
  bool _isCaptionExpanded = false;

  String get _normalizedPostId => widget.postId?.trim() ?? '';
  bool get _hasPostContext => _normalizedPostId.isNotEmpty;
  String get _normalizedAuthorId => widget.authorId?.trim() ?? '';
  bool get _hasAuthorContext => _normalizedAuthorId.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);

    _fadeController = AnimationController(
      duration: _GalleryConstants.fadeAnimationDuration,
      vsync: this,
    );
    _notificationHeartbeatController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _fadeAnimation = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(parent: _fadeController, curve: Curves.easeInOut),
    );

    _currentReactionId =
        widget.initialReactionId?.trim().isNotEmpty == true
            ? widget.initialReactionId!.trim()
            : null;
    _reactionCount = widget.initialReactionCount;
    _commentCount = widget.initialCommentCount;
    _shareCount = widget.initialShareCount;

    if (_hasPostContext) {
      unawaited(_loadCurrentReactionForPost(_normalizedPostId));
      unawaited(_loadReactionCountForPost(_normalizedPostId));
    }
    if (_hasAuthorContext) {
      unawaited(_loadFollowerCountForUser(_normalizedAuthorId));
    }
    unawaited(_loadConnectedUserIds());

    _preloadImages();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final user = Provider.of<UserProvider>(context).user;
    final nextUserId = user.id?.trim() ?? '';
    if (_currentUserId != nextUserId) {
      _currentUserId = nextUserId;
      _commentCount = ReportedContentVisibilityService.instance
          .adjustedCommentCount(
            _currentUserId,
            _normalizedPostId,
            widget.initialCommentCount,
          );
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _fadeController.dispose();
    _notificationHeartbeatController.dispose();
    _zoomAnimationController?.dispose();
    _dragAnimationController?.dispose();
    for (final controller in _photoViewControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  bool _isAtMinimumZoom() {
    final controller = _photoViewControllers[_currentIndex];
    if (controller == null) return true;

    final currentScale = controller.scale ?? 1.0;
    final minScale = _initialScales[_currentIndex] ?? 1.0;
    return (currentScale - minScale).abs() <
        0.01; // Allow small floating point tolerance
  }

  void _handleVerticalDragStart(DragStartDetails details) {
    // Only allow drag if not zoomed
    if (_isAtMinimumZoom()) {
      setState(() {
        _isDragging = true;
      });
    }
  }

  void _handleVerticalDragUpdate(DragUpdateDetails details) {
    if (!_isDragging) return;

    // Require primarily vertical movement (abs(dy) > abs(dx) * 2)
    if (details.primaryDelta != null &&
        (details.primaryDelta!.abs() < details.delta.dx.abs() * 2)) {
      return;
    }

    setState(() {
      _dragOffset += Offset(0, details.primaryDelta ?? details.delta.dy);
      _dragOpacity = _calculateOpacity(_dragOffset.dy);
    });
  }

  void _handleVerticalDragEnd(DragEndDetails details) {
    if (!_isDragging) return;

    setState(() {
      _isDragging = false;
    });

    if (_shouldDismiss(_dragOffset.dy, details.velocity.pixelsPerSecond.dy)) {
      _dismiss();
    } else {
      _resetDrag();
    }
  }

  double _calculateOpacity(double dragDistance) {
    final distance = dragDistance.abs();
    if (distance >= _dragFullOpacityDistance) {
      return 0.0;
    }
    return 1.0 - (distance / _dragFullOpacityDistance);
  }

  bool _shouldDismiss(double dragDistance, double velocity) {
    return dragDistance.abs() >= _dragDismissThreshold ||
        velocity.abs() >= _dragVelocityThreshold;
  }

  void _dismiss() {
    HapticFeedback.lightImpact();
    Navigator.of(context).pop();
  }

  void _resetDrag() {
    _dragAnimationController?.dispose();
    _dragAnimationController = AnimationController(
      duration: _dragAnimationDuration,
      vsync: this,
    );

    final animation = Tween<double>(begin: _dragOffset.dy, end: 0.0).animate(
      CurvedAnimation(
        parent: _dragAnimationController!,
        curve: _dragAnimationCurve,
      ),
    );

    animation.addListener(() {
      setState(() {
        _dragOffset = Offset(0, animation.value);
        _dragOpacity = _calculateOpacity(animation.value);
      });
    });

    _dragAnimationController!.forward();
  }

  Future<void> _preloadImages() async {
    final startIndex = (_currentIndex - _GalleryConstants.preloadCount).clamp(
      0,
      widget.imageFileIds.length - 1,
    );
    final endIndex = (_currentIndex + _GalleryConstants.preloadCount).clamp(
      0,
      widget.imageFileIds.length - 1,
    );

    final keysToRemove = <int>[];
    for (final key in _preloadedUrls.keys) {
      if (key < startIndex - 2 || key > endIndex + 2) {
        keysToRemove.add(key);
      }
    }

    for (final key in keysToRemove) {
      _preloadedUrls.remove(key);
    }

    for (int i = startIndex; i <= endIndex; i++) {
      if (!_preloadedUrls.containsKey(i) && !_loadingIndices.contains(i)) {
        _loadingIndices.add(i);
        _preloadImage(i);
      }
    }
  }

  Future<void> _preloadImage(int index) async {
    _mediaId = ImageRepository.normalizeFileId(widget.imageFileIds[index]);
    if (_mediaId.isEmpty) {
      if (mounted) {
        setState(() {
          _loadingIndices.remove(index);
        });
      }
      return;
    }

    try {
      final imageModel = await _imageRepository.getImageFileUrl(
        widget.containerName,
        _mediaId,
      );
      if (mounted) {
        setState(() {
          _preloadedUrls[index] = imageModel.imageUrl;
        });
      }
    } catch (e) {
      // Silently fail preload
    } finally {
      if (mounted) {
        setState(() {
          _loadingIndices.remove(index);
        });
      }
    }
  }

  String? _getPreloadedUrl(int index) {
    return _preloadedUrls[index];
  }

  void _toggleUI() {
    if (!_showUI) {
      setState(() {
        _showUI = true;
      });
      _fadeController.reverse();
    } else {
      setState(() {
        _showUI = false;
      });
      _fadeController.forward();
    }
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

  Future<void> _openCommentsForPost() async {
    if (!_hasPostContext) {
      _showOverlayNotice('Comments unavailable');
      return;
    }
    await CommentsBottomSheet.show(
      context,
      _normalizedPostId,
      isVerified: widget.isVerifiedUser,
    );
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
      setState(() {
        _currentReactionId =
            reactionId == null || reactionId.isEmpty ? null : reactionId;
      });
    } finally {
      _loadingReactionPostIds.remove(normalizedPostId);
    }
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
        _reactionCount = total;
      });
    } catch (_) {
      // Keep initial count if request fails.
    } finally {
      _loadingReactionCountPostIds.remove(normalizedPostId);
    }
  }

  Future<void> _loadFollowerCountForUser(String userId) async {
    final normalizedUserId = userId.trim();
    if (normalizedUserId.isEmpty) return;
    if (_loadingFollowerUserIds.contains(normalizedUserId)) return;
    _loadingFollowerUserIds.add(normalizedUserId);

    try {
      final data = await ConnectionCountCache.instance.get(normalizedUserId);
      if (!mounted) return;
      final total = _extractFollowerCount(data);
      setState(() {
        _followerCount = total;
      });
    } catch (_) {
      // Keep initial count if request fails.
    } finally {
      _loadingFollowerUserIds.remove(normalizedUserId);
    }
  }

  Future<void> _sendConnectionRequest(String userId) async {
    final normalizedUserId = userId.trim();
    if (normalizedUserId.isEmpty) return;
    if (_requestingUserIds.contains(normalizedUserId)) return;
    if (_connectedUserIds.contains(normalizedUserId)) return;
    if (_requestedUserIds.contains(normalizedUserId)) return;

    setState(() => _requestingUserIds.add(normalizedUserId));
    try {
      await ApiClient.shared().post(
        '/connection/connection-requests/create-connection',
        data: {'receiverId': normalizedUserId},
      );
      PendingRequestsCache.instance
        ..markPending(normalizedUserId)
        ..invalidate();

      if (!mounted) return;
      setState(() {
        _requestingUserIds.remove(normalizedUserId);
        _requestedUserIds.add(normalizedUserId);
      });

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
        } else if (isAlreadyRequested) {
          _requestedUserIds.add(normalizedUserId);
        }
      });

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

  int _extractFollowerCount(dynamic data) {
    if (data is Map<String, dynamic>) {
      final direct =
          data['connections'] ??
          data['followers'] ??
          data['followersCount'] ??
          data['followerCount'] ??
          data['count'];
      if (direct != null) {
        final parsed = int.tryParse(direct.toString());
        if (parsed != null && parsed >= 0) return parsed;
      }

      final nestedData = data['data'];
      if (nestedData is Map<String, dynamic>) {
        return _extractFollowerCount(nestedData);
      }
    }
    return 0;
  }

  String _formatMetricCount(int count) {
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

  String? _extractReactionIdFromToggleResult(Map<String, dynamic> result) {
    String? normalize(dynamic value) {
      final parsed = value?.toString().trim();
      if (parsed == null || parsed.isEmpty || parsed == 'null') return null;
      return parsed;
    }

    final direct =
        normalize(result['reaction_id']) ?? normalize(result['reactionId']);
    if (direct != null) return direct;

    final data = result['data'];
    if (data is Map<String, dynamic>) {
      final nested =
          normalize(data['reaction_id']) ?? normalize(data['reactionId']);
      if (nested != null) return nested;

      final reaction = data['reaction'];
      if (reaction is Map<String, dynamic>) {
        final nestedReactionId =
            normalize(reaction['id']) ??
            normalize(reaction['reaction_id']) ??
            normalize(reaction['reactionId']);
        if (nestedReactionId != null) return nestedReactionId;
      }
    }

    final explicitlyRemoved =
        result['is_reacted'] == false ||
        result['isReacted'] == false ||
        result['removed'] == true ||
        result['deleted'] == true;
    if (explicitlyRemoved) return '';

    return null;
  }

  void _toggleReactionForPost(String? selectedReactionId) {
    if (!_hasPostContext) {
      _showOverlayNotice('Reaction unavailable');
      return;
    }

    final previousReactionId = _currentReactionId;
    final previousCount = _reactionCount;
    final hadPreviousReaction =
        previousReactionId != null && previousReactionId.isNotEmpty;
    String? reactionIdToSend = selectedReactionId;

    if (selectedReactionId == null || selectedReactionId.isEmpty) {
      reactionIdToSend = previousReactionId;
      if (reactionIdToSend == null || reactionIdToSend.isEmpty) return;
      setState(() {
        _currentReactionId = null;
        if (hadPreviousReaction) {
          _reactionCount = previousCount > 0 ? previousCount - 1 : 0;
        }
      });
    } else {
      setState(() {
        _currentReactionId = selectedReactionId;
        if (!hadPreviousReaction) {
          _reactionCount = previousCount + 1;
        }
      });
    }

    context.read<ReactionBloc>().add(
      NewToggleReactionEvent(
        contentType: 'post',
        contentId: _normalizedPostId,
        reactionId: reactionIdToSend!,
      ),
    );
  }

  void _onPageChanged(int index) {
    setState(() {
      _currentIndex = index;
      _isCaptionExpanded = false;
    });
    _preloadImages();
  }

  PhotoViewController _getOrCreateController(int index) {
    if (!_photoViewControllers.containsKey(index)) {
      final controller = PhotoViewController();
      _photoViewControllers[index] = controller;

      // Listen to scale changes to capture the initial scale
      controller.outputStateStream.listen((state) {
        if (!_initialScales.containsKey(index) && state.scale != null) {
          _initialScales[index] = state.scale!;
        }
      });
    }
    return _photoViewControllers[index]!;
  }

  void _goToPrevious() {
    if (_currentIndex > 0) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _goToNext() {
    if (_currentIndex < widget.imageFileIds.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _handleDoubleTapZoom() {
    HapticFeedback.lightImpact();

    final controller = _getOrCreateController(_currentIndex);

    // Stop any existing animation immediately
    if (_zoomAnimationController != null &&
        _zoomAnimationController!.isAnimating) {
      _zoomAnimationController!.stop();
      _zoomAnimationController!.dispose();
      _zoomAnimationController = null;
    }

    // Determine zoom direction based on current state
    final currentScale = controller.scale ?? 1.0;
    final isCurrentlyZoomedIn = _isZoomedIn[_currentIndex] ?? false;
    final shouldZoomIn = !isCurrentlyZoomedIn && currentScale < _zoomThreshold;

    if (shouldZoomIn) {
      // Zoom in to fixed scale
      _isZoomedIn[_currentIndex] = true;
      _animateToScale(controller, _zoomedInScale);
    } else {
      // Zoom out to contained scale
      _isZoomedIn[_currentIndex] = false;
      _animateToContained(controller);
    }
  }

  void _animateToScale(PhotoViewController controller, double targetScale) {
    final currentScale = controller.scale ?? 1.0;

    _zoomAnimationController = AnimationController(
      duration: _GalleryConstants.zoomAnimationDuration,
      vsync: this,
    );

    _zoomAnimation = Tween<double>(
      begin: currentScale,
      end: targetScale,
    ).animate(
      CurvedAnimation(
        parent: _zoomAnimationController!,
        curve: _GalleryConstants.zoomAnimationCurve,
      ),
    );

    _zoomAnimation!.addListener(() {
      if (mounted) {
        controller.scale = _zoomAnimation!.value;
        _currentZoomLevels[_currentIndex] = _zoomAnimation!.value;
      }
    });

    _zoomAnimationController!.forward();
  }

  void _animateToContained(PhotoViewController controller) {
    final currentScale = controller.scale ?? 1.0;
    final targetScale = _initialScales[_currentIndex] ?? 1.0;

    // If we don't have a valid initial scale captured, reset immediately
    if (!_initialScales.containsKey(_currentIndex)) {
      controller.reset();
      controller.position = Offset.zero;
      _currentZoomLevels[_currentIndex] = 1.0;
      return;
    }

    _zoomAnimationController = AnimationController(
      duration: _GalleryConstants.zoomAnimationDuration,
      vsync: this,
    );

    _zoomAnimation = Tween<double>(
      begin: currentScale,
      end: targetScale,
    ).animate(
      CurvedAnimation(
        parent: _zoomAnimationController!,
        curve: _GalleryConstants.zoomAnimationCurve,
      ),
    );

    _zoomAnimation!.addListener(() {
      if (mounted) {
        controller.scale = _zoomAnimation!.value;
        _currentZoomLevels[_currentIndex] = _zoomAnimation!.value;
      }
    });

    // Center and reset position when zoom-out completes
    _zoomAnimationController!.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        controller.position = Offset.zero;
        _currentZoomLevels[_currentIndex] = targetScale;
      }
    });

    _zoomAnimationController!.forward();
  }

  Future<bool> _checkStoragePermission() async {
    return await AndroidStorageUtils.requestImageDownloadPermission();
  }

  Future<void> _downloadImage() async {
    if (_isDownloading) return;

    if (!await _checkStoragePermission()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Storage permission is required to download images'),
            backgroundColor: AppColors.error,
            duration: Duration(seconds: 4),
          ),
        );
      }
      return;
    }

    setState(() {
      _isDownloading = true;
    });

    try {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Downloading image...',
            style: TextStyle(color: AppColors.snackBarTextOnYellow),
          ),
          backgroundColor: AppColors.primary,
          duration: Duration(seconds: 2),
        ),
      );

      final currentImageId = widget.imageFileIds[_currentIndex];
      final imageModel = await _imageRepository.getImageFileUrl(
        widget.containerName,
        currentImageId,
      );

      final response = await http.get(Uri.parse(imageModel.imageUrl));
      if (response.statusCode != 200) {
        throw Exception(
          'Failed to download image: HTTP ${response.statusCode}',
        );
      }

      // Save to Photos/Gallery on all platforms
      final result = await ImageGallerySaverPlus.saveImage(
        response.bodyBytes,
        name: 'veryfyd_${DateTime.now().millisecondsSinceEpoch}',
      );

      if (result['isSuccess'] != true) {
        throw Exception('Failed to save image to Photos');
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Image saved to Photos',
            style: TextStyle(color: AppColors.snackBarTextOnYellow),
          ),
          backgroundColor: AppColors.primary,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save image: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isDownloading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = Transform.translate(
      offset: _dragOffset,
      child: Scaffold(
        backgroundColor: Colors.black.withValues(alpha: _dragOpacity),
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragStart: _handleVerticalDragStart,
          onVerticalDragUpdate: _handleVerticalDragUpdate,
          onVerticalDragEnd: _handleVerticalDragEnd,
          child: Stack(
            children: [
              _buildPhotoViewGallery(),
              IgnorePointer(child: _buildOverlayGradient()),
              _buildUIOverlay(),
            ],
          ),
        ),
      ),
    );

    if (!_hasPostContext) {
      return content;
    }

    return MultiBlocListener(
      listeners: [
        BlocListener<CommentBloc, CommentState>(
          listenWhen: (previous, current) {
            return current is PostCommentCountUpdatedState &&
                current.postId.trim() == _normalizedPostId;
          },
          listener: (context, state) {
            if (state is! PostCommentCountUpdatedState) return;
            final viewingUserId =
                Provider.of<UserProvider>(
                  context,
                  listen: false,
                ).user.id?.trim() ??
                '';
            if (state.userId != null && state.userId != viewingUserId) return;
            setState(() {
              _commentCount =
                  state.userId == null
                      ? ReportedContentVisibilityService.instance
                          .adjustedCommentCount(
                            viewingUserId,
                            _normalizedPostId,
                            state.newCount,
                          )
                      : (state.newCount < 0 ? 0 : state.newCount);
            });
          },
        ),
        BlocListener<ReactionBloc, ReactionState>(
          listenWhen: (previous, current) {
            return current is NewReactionToggledState ||
                current is NewReactionToggleErrorState;
          },
          listener: (context, state) {
            if (state is NewReactionToggledState &&
                state.contentId.trim() == _normalizedPostId) {
              final toggledReaction = _extractReactionIdFromToggleResult(
                state.result,
              );
              if (toggledReaction != null) {
                setState(() {
                  _currentReactionId =
                      toggledReaction.isEmpty ? null : toggledReaction;
                });
              }
              unawaited(_loadReactionCountForPost(_normalizedPostId));
            } else if (state is NewReactionToggleErrorState &&
                state.contentId.trim() == _normalizedPostId) {
              unawaited(_loadCurrentReactionForPost(_normalizedPostId));
              unawaited(_loadReactionCountForPost(_normalizedPostId));
              _showOverlayNotice('Failed to update reaction');
            }
          },
        ),
      ],
      child: content,
    );
  }

  Widget _buildOverlayGradient() {
    return Container(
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
    );
  }

  Widget _buildPhotoViewGallery() {
    return Stack(
      children: [
        PhotoViewGallery.builder(
          scrollPhysics: const BouncingScrollPhysics(),
          pageController: _pageController,
          onPageChanged: _onPageChanged,
          itemCount: widget.imageFileIds.length,
          builder: (context, index) {
            final controller = _getOrCreateController(index);
            final preloadedUrl = _getPreloadedUrl(index);

            // Use preloaded URL if available, otherwise fetch on demand
            return _buildGalleryItem(index, controller, preloadedUrl);
          },
          loadingBuilder:
              (context, event) => const Center(
                child: CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              ),
          backgroundDecoration: const BoxDecoration(color: Colors.black),
        ),
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              _toggleUI();
            },
            onDoubleTap: _handleDoubleTapZoom,
          ),
        ),
      ],
    );
  }

  PhotoViewGalleryPageOptions _buildGalleryItem(
    int index,
    PhotoViewController controller,
    String? preloadedUrl,
  ) {
    // Always use PhotoViewGalleryPageOptions with image provider for consistent behavior
    if (preloadedUrl != null) {
      // Use preloaded URL directly
      return PhotoViewGalleryPageOptions(
        imageProvider: CachedNetworkImageProvider(
          preloadedUrl,
          cacheKey: stableImageCacheKey(preloadedUrl),
        ),
        initialScale: PhotoViewComputedScale.contained,
        minScale: PhotoViewComputedScale.contained,
        maxScale: PhotoViewComputedScale.covered * _maxZoomScale,
        basePosition: Alignment.center,
        tightMode: false,
        filterQuality: FilterQuality.high,
        heroAttributes: PhotoViewHeroAttributes(
          tag: widget.imageFileIds[index],
        ),
        controller: controller,
        onTapUp: (context, details, controllerValue) => _toggleUI(),
      );
    }

    // For non-preloaded images, trigger loading if not already loading
    // This handles cases where images outside the preload range are accessed
    if (!_loadingIndices.contains(index)) {
      _loadingIndices.add(index);
      _preloadImage(index);
    }

    // While loading, show a placeholder with loading indicator
    return PhotoViewGalleryPageOptions.customChild(
      child: const Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
        ),
      ),
      initialScale: PhotoViewComputedScale.contained,
      minScale: PhotoViewComputedScale.contained,
      maxScale: PhotoViewComputedScale.covered * _maxZoomScale,
      basePosition: Alignment.center,
      tightMode: false,
      filterQuality: FilterQuality.high,
      heroAttributes: PhotoViewHeroAttributes(tag: widget.imageFileIds[index]),
      controller: controller,
      onTapUp: (context, details, controllerValue) => _toggleUI(),
    );
  }

  Widget _buildUIOverlay() {
    return AnimatedBuilder(
      animation: _fadeAnimation,
      builder: (context, child) {
        final hasAuthorOrContent = _hasAuthorOrContent();
        final railBottom = hasAuthorOrContent ? 188.0 : 108.0;
        final authorRightInset = _hasPostContext ? 84.0 : 12.0;

        return Opacity(
          opacity: _fadeAnimation.value,
          child: Stack(
            children: [
              Column(
                children: [
                  _buildTopBar(),
                  const Spacer(),
                  _buildBottomContent(),
                ],
              ),
              if (_hasPostContext)
                Positioned(
                  right: 12,
                  bottom: railBottom,
                  child: SafeArea(top: false, child: _buildActionRail()),
                ),
              if (hasAuthorOrContent)
                Positioned(
                  left: 12,
                  right: authorRightInset,
                  bottom: 18,
                  child: SafeArea(
                    top: false,
                    child: _buildAuthorContentOverlay(),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTopBar() {
    return SafeArea(
      child: Semantics(
        container: true,
        label: 'Photo gallery controls',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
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
                      state is NotificationLoadedState ? state.unreadCount : 0;
                  return _buildTopPillIcon(
                    icon: Icons.notifications_none_rounded,
                    onTap: _openNotificationsPage,
                    badgeCount: unreadCount,
                    enableHeartbeat: unreadCount > 0,
                  );
                },
              ),
              const SizedBox(width: 10),
              Semantics(
                button: true,
                label: 'Close gallery',
                excludeSemantics: true,
                child: _buildTopPill(
                  onTap: () => Navigator.of(context).pop(),
                  child: const Icon(
                    Icons.arrow_back_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child:
                    widget.imageFileIds.length > 1
                        ? Center(
                          child: Semantics(
                            label:
                                'Photo ${_currentIndex + 1} of ${widget.imageFileIds.length}',
                            readOnly: true,
                            child: _buildCounterPill(),
                          ),
                        )
                        : const SizedBox.shrink(),
              ),
              if (widget.enableDownload) const SizedBox(width: 10),
              if (widget.enableDownload)
                Semantics(
                  button: true,
                  label:
                      _isDownloading
                          ? 'Downloading current photo'
                          : 'Download current photo',
                  enabled: !_isDownloading,
                  excludeSemantics: true,
                  child: _buildTopPill(
                    onTap: _isDownloading ? null : _downloadImage,
                    child:
                        _isDownloading
                            ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            )
                            : const Icon(
                              Icons.download_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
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

  Widget _buildTopPill({required Widget child, VoidCallback? onTap}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.34),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white24),
          ),
          child: Center(child: child),
        ),
      ),
    );
  }

  Widget _buildCounterPill() {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.34),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white24),
      ),
      alignment: Alignment.center,
      child: Text(
        '${_currentIndex + 1} / ${widget.imageFileIds.length}',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.1,
        ),
      ),
    );
  }

  bool _hasAuthorOrContent() {
    final hasAuthor =
        (widget.authorName?.trim().isNotEmpty ?? false) ||
        (widget.authorUsername?.trim().isNotEmpty ?? false);
    final hasContent = widget.content?.trim().isNotEmpty ?? false;
    return hasAuthor || hasContent;
  }

  Widget _buildAuthorContentOverlay() {
    final authorName = widget.authorName?.trim() ?? '';
    final usernameRaw = widget.authorUsername?.trim() ?? '';
    final authorId = _normalizedAuthorId;
    final caption = widget.content?.trim() ?? '';

    if (authorName.isEmpty && usernameRaw.isEmpty && caption.isEmpty) {
      return const SizedBox.shrink();
    }

    final primaryLabel = authorName.isNotEmpty ? authorName : usernameRaw;
    final followersLabel = '${_formatMetricCount(_followerCount)} followers';
    final isConnected = _connectedUserIds.contains(authorId);
    final isConnecting = _requestingUserIds.contains(authorId);
    final isRequested = _requestedUserIds.contains(authorId);
    final canConnect =
        authorId.isNotEmpty && authorId != _currentUserId && !isConnected;
    final canShowConnectButton =
        authorId.isNotEmpty && authorId != _currentUserId;
    final connectLabel = (isConnected || isRequested) ? 'Connected' : 'Connect';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (primaryLabel.isNotEmpty)
          Row(
            children: [
              _buildAuthorAvatar(),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AccountDisplayName(
                      realName: primaryLabel,
                      nickname: widget.authorUsername ?? '',
                      useNickname: widget.authorUseNickname,
                      authorId: widget.authorId,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      followersLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (canShowConnectButton) const SizedBox(width: 10),
              if (canShowConnectButton)
                TextButton(
                  onPressed:
                      (isConnecting || isRequested || !canConnect)
                          ? null
                          : () => _sendConnectionRequest(authorId),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    minimumSize: const Size(96, 40),
                    backgroundColor:
                        isConnected || isRequested
                            ? Colors.white24
                            : Colors.white,
                    foregroundColor:
                        isConnected || isRequested
                            ? Colors.white
                            : Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  child:
                      isConnecting
                          ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                          : Text(
                            connectLabel,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                ),
            ],
          ),
        if (caption.isNotEmpty) ...[
          if (primaryLabel.isNotEmpty) const SizedBox(height: 8),
          _buildExpandableCaption(caption),
        ],
      ],
    );
  }

  Widget _buildExpandableCaption(String caption) {
    const captionStyle = TextStyle(
      color: Colors.white,
      fontSize: 16,
      fontWeight: FontWeight.w500,
      height: 1.3,
    );
    final maxCaptionHeight = (MediaQuery.sizeOf(context).height * 0.28).clamp(
      120.0,
      280.0,
    );

    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.40),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hasOverflow = _captionExceedsCollapsedLines(
              caption: caption,
              maxWidth: constraints.maxWidth,
              style: captionStyle,
              maxLines: 3,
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
                      child: Text(caption, style: captionStyle),
                    ),
                  )
                else
                  Text(
                    caption,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: captionStyle,
                  ),
                if (hasOverflow)
                  GestureDetector(
                    onTap: () {
                      setState(() => _isCaptionExpanded = !_isCaptionExpanded);
                    },
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        _isCaptionExpanded ? 'See less' : 'See more',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.92),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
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

  Widget _buildAuthorAvatar() {
    final avatarFileId = widget.authorProfilePicFileId?.trim() ?? '';
    final initialsSource =
        (widget.authorName?.trim().isNotEmpty ?? false)
            ? widget.authorName!.trim()
            : (widget.authorUsername?.trim() ?? '');
    final initial =
        initialsSource.isNotEmpty ? initialsSource[0].toUpperCase() : '?';

    // The author's level star border, as on the post card.
    final level = widget.authorUserLevel;
    if (level != null && level > 0) {
      return CircularProfilePicture(
        key: ValueKey('gallery_author_avatar_${avatarFileId}_$level'),
        imageUrl: avatarFileId,
        radius: 17,
        useAppImage: true,
        containerName: 'user',
        userLevel: level,
        backgroundColor: Colors.white24,
        fallbackChild: Text(
          initial,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    if (avatarFileId.isEmpty) {
      return CircleAvatar(
        radius: 17,
        backgroundColor: Colors.white24,
        child: Text(
          initial,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    return AppImage(
      key: ValueKey('gallery_author_avatar_$avatarFileId'),
      containerName: 'user',
      fileId: avatarFileId,
      width: 34,
      height: 34,
      shape: ImageShape.circle,
      enableFullscreenView: false,
      rendition: 'thumb',
      placeholder: CircleAvatar(
        radius: 17,
        backgroundColor: Colors.white24,
        child: Text(
          initial,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      errorWidget: CircleAvatar(
        radius: 17,
        backgroundColor: Colors.white24,
        child: Text(
          initial,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildActionRail() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        NewAnimatedReactionButton(
          key: ValueKey('gallery_reaction_$_normalizedPostId'),
          contentId: _normalizedPostId,
          contentType: 'post',
          currentReactionId: _currentReactionId,
          compact: true,
          alignPopupRight: true,
          label: '',
          onReactionSelected: (contentId, reactionId) {
            _toggleReactionForPost(reactionId);
          },
        ),
        const SizedBox(height: 6),
        Text(
          _formatMetricCount(_reactionCount),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),
        _buildRailAction(
          icon: Icons.chat_bubble_outline_rounded,
          onTap: _openCommentsForPost,
          label: _formatMetricCount(_commentCount),
        ),
        const SizedBox(height: 16),
        _buildRailAction(
          icon: Icons.send_rounded,
          onTap: () => _showOverlayNotice('Share coming soon'),
          label: _formatMetricCount(_shareCount),
        ),
      ],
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

  Widget _buildBottomContent() {
    return Column(
      children: [
        if (widget.imageFileIds.length > 1) _buildNavigationArrows(),
        if (widget.imageFileIds.length > 1) _buildPageIndicators(),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildNavigationArrows() {
    final hasPrevious = _currentIndex > 0;
    final hasNext = _currentIndex < widget.imageFileIds.length - 1;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Semantics(
            button: true,
            enabled: hasPrevious,
            label: hasPrevious ? 'Previous photo' : 'No previous photo',
            excludeSemantics: true,
            child: GestureDetector(
              onTap: hasPrevious ? _goToPrevious : null,
              child: Opacity(
                opacity: hasPrevious ? 1.0 : 0.4,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: Colors.black26,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.chevron_left,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            enabled: hasNext,
            label: hasNext ? 'Next photo' : 'No next photo',
            excludeSemantics: true,
            child: GestureDetector(
              onTap: hasNext ? _goToNext : null,
              child: Opacity(
                opacity: hasNext ? 1.0 : 0.4,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: Colors.black26,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.chevron_right,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPageIndicators() {
    return Semantics(
      label:
          'Page indicator: ${_currentIndex + 1} of ${widget.imageFileIds.length}',
      readOnly: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            widget.imageFileIds.length,
            (index) => Semantics(
              excludeSemantics: true,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: _currentIndex == index ? 8 : 6,
                height: _currentIndex == index ? 8 : 6,
                decoration: BoxDecoration(
                  color: _currentIndex == index ? Colors.white : Colors.white38,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
