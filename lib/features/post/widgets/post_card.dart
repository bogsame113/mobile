import 'package:veryfyd/shared/widgets/account_display_name.dart';
import 'post_author_name.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/services/reported_content_visibility_service.dart';
import 'package:veryfyd/core/utils/push_notification_banner.dart';
import 'package:veryfyd/data/models/auth_models.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/connection/blocked_users_store.dart';
import 'package:veryfyd/features/connection/widgets/block_user_flow.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/pages/group_detail_page.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';
import 'package:veryfyd/shared/widgets/uniform_media_container.dart';
import 'package:veryfyd/shared/widgets/report_bottom_sheet.dart';
import 'package:veryfyd/shared/widgets/report_result_dialog.dart';
import '../../../core/api/api_client.dart';
import '../../connection/blocs/connections_bloc.dart';
import '../models/post_engagement_model.dart';
import '../models/post_model.dart';
import '../models/post_privacy.dart';
import '../bloc/post_bloc.dart';
import '../bloc/post_event.dart';
import '../bloc/post_state.dart';
import '../../comment/bloc/comment_bloc.dart';
import '../../comment/bloc/comment_state.dart';
import '../../comment/widgets/comments_bottom_sheet.dart';
import '../../reaction/bloc/reaction_bloc.dart';
import '../../reaction/bloc/reaction_event.dart';
import '../../reaction/bloc/reaction_state.dart';
import '../../reaction/widgets/new_animated_reaction/new_animated_reaction_button.dart';
import '../../reaction/repositories/reaction_repository.dart';
import '../../profile/pages/user_profile_view.dart';
import '../repositories/post_repository.dart';
import '../widgets/web_preview_card.dart';
import '../widgets/share_to_feed_sheet.dart';
import '../../reaction/widgets/reaction_summary/reaction_summary.dart';
import '../../auth/utils/auth_capability_helper.dart';
import 'clickable_mention_text.dart';
import '../pages/post_detail.dart';
import 'embedded_shared_post_card.dart';
import 'post_card_overrides.dart';

class PostCard extends StatefulWidget {
  final Post post;
  final List<VideoFeedItem> feedVideoItems;
  final bool hydrateVideoFeedWithGlobalPosts;
  final bool preferFullscreenImageViewer;
  final bool isVerified;
  final bool allowUnverifiedProfileNavigation;
  final bool showPopularAnalytics;
  final bool showInteractions;
  final bool openPostDetailsOnSeeMore;
  final bool showFullContentByDefault;
  final bool showReportedIndicator;
  final bool showGroupHeader;
  final bool showInviteOnlyGroupHeader;
  final VoidCallback? onNavigationStart;
  final VoidCallback? onNavigationEnd;
  final Function(String postId)? onPostDeleted;
  final bool canModerateCommunityPost;
  final Future<void> Function(Post post, bool hide)?
  onCommunityPostVisibilityChanged;
  final Future<void> Function(Post post, bool enabled)?
  onCommunityPostCommentsChanged;
  final Future<void> Function(Post post, bool pinned)?
  onCommunityPostPinnedChanged;
  final Future<void> Function(Post post, bool locked)?
  onCommunityPostLockedChanged;
  final Future<void> Function(Post post)? onCommunityPostDeleted;
  final void Function(String postId, bool isSaved)? onPostSavedStateChanged;
  final ValueChanged<String>? onTagTap;
  final VoidCallback? onTagTapShowHeader;
  final PostRepository? postRepository;

  const PostCard({
    super.key,
    required this.post,
    this.feedVideoItems = const [],
    this.hydrateVideoFeedWithGlobalPosts = true,
    this.preferFullscreenImageViewer = false,
    this.isVerified = false,
    this.allowUnverifiedProfileNavigation = false,
    this.showPopularAnalytics = false,
    this.showInteractions = true,
    this.openPostDetailsOnSeeMore = true,
    this.showFullContentByDefault = false,
    this.showReportedIndicator = false,
    this.showGroupHeader = true,
    this.showInviteOnlyGroupHeader = false,
    this.onNavigationStart,
    this.onNavigationEnd,
    this.onPostDeleted,
    this.canModerateCommunityPost = false,
    this.onCommunityPostVisibilityChanged,
    this.onCommunityPostCommentsChanged,
    this.onCommunityPostPinnedChanged,
    this.onCommunityPostLockedChanged,
    this.onCommunityPostDeleted,
    this.onPostSavedStateChanged,
    this.onTagTap,
    this.onTagTapShowHeader,
    this.postRepository,
  });

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  static const double _immersiveHorizontalMargin = 24.0;
  static const double _immersiveTextOnlyHeight = 300.0;
  static const double _immersiveTextOnlyExpandedHeight = 430.0;
  static const double _immersiveUrlPreviewHeight = 320.0;
  static const double _immersiveUrlWithTextHeight = 400.0;
  static const double _immersiveVideoHeight = 520.0;
  static const double _textOnlyAvatarBackgroundOpacity = 0.38;

  bool _isExpanded = false;
  bool _isImmersiveCaptionExpanded = false;
  String? _currentReaction;
  Future<dynamic>? _reactionSummaryFuture;
  Future<dynamic>? _latestReactorSummaryFuture;

  /// The latest reactors are only asked for once the card shows them, not for
  /// every card of the feed.
  bool _latestReactorsShown = false;
  String? _cachedWorkplaceInfo;

  // Performance: cached per-build values, cleared in didUpdateWidget
  bool _isDarkMode = false;
  bool? _cachedShouldShowSeeMore;
  bool? _cachedImmersiveShouldShowSeeMore;
  bool? _cachedHasVideoMedia;
  bool? _cachedHasSquareVideoMedia;
  late AuthCapabilities _capabilities;
  final _groupRepository = GroupRepository();
  final _profileRepository = ProfileRepository();
  static final _longDateFmt = DateFormat('MMM d, yyyy');
  static final _shortDateTimeFmt = DateFormat('MMM d, h:mm a');
  bool _isNavigating = false; // Prevent rapid navigation
  bool _isDeletingPost = false;
  bool _isSaveRequestInFlight = false;
  bool _isPinRequestInFlight = false;
  String _viewingUserId = '';

  // Performance optimizations: cached values
  List<String>? _cachedUrls;
  String? _cachedDisplayContent;

  bool get _isSaved =>
      PostCardOverrides.isSaved(widget.post.id) ?? widget.post.isSaved;
  bool get _isPinned =>
      PostCardOverrides.isPinned(widget.post.id) ?? widget.post.isPinned;

  /// The comment count as this viewer sees it: what was left on the post
  /// (CommentBloc keeps the server's count there), else the post model's, less
  /// the comments they hid.
  int get _commentCount =>
      ReportedContentVisibilityService.instance.adjustedCommentCount(
        _viewingUserId,
        widget.post.id,
        PostCardOverrides.commentsCount(widget.post.id) ??
            widget.post.commentsCount,
      );
  int get _viewCount => widget.post.viewCount;
  bool get _shouldShowReportedIndicator =>
      widget.showReportedIndicator && widget.post.isReported;
  bool get _shouldShowHiddenIndicator =>
      widget.onCommunityPostVisibilityChanged != null &&
      widget.post.isHiddenInCommunity;
  bool get _shouldShowCommentsDisabledIndicator =>
      widget.onCommunityPostCommentsChanged != null &&
      !widget.post.commentsEnabled;
  bool get _shouldShowLockedIndicator =>
      widget.onCommunityPostLockedChanged != null && widget.post.isLocked;
  bool get _canReactOnPost => _canReactAndComment && !widget.post.isLocked;
  bool get _canCommentOnPost =>
      _canReactAndComment &&
      widget.post.commentsEnabled &&
      !widget.post.isLocked;
  bool get _canSharePost => _canShare && !widget.post.isLocked;
  bool get _canReactAndComment =>
      _capabilities.hasFullUnlimitedSystemAccess ||
      _capabilities.canCommentAndReact;
  bool get _canShare =>
      _capabilities.hasFullUnlimitedSystemAccess ||
      _capabilities.canLikeAndShare;
  bool get _canReportAndBlock =>
      _capabilities.hasFullUnlimitedSystemAccess ||
      _capabilities.canBlockAndReport;

  /// Viewing other profiles needs a verified email and selfie, not a
  /// verified passport. Falls back to [PostCard.isVerified] when no
  /// [UserProvider] is in scope.
  bool _hasProfileViewVerification(BuildContext context) {
    try {
      return context.read<UserProvider>().user.hasBasicVerification;
    } on ProviderNotFoundException {
      return widget.isVerified;
    }
  }

  bool get _canViewOtherProfiles =>
      _capabilities.hasFullUnlimitedSystemAccess ||
      _capabilities.canViewOtherProfiles;
  bool get _canViewOwnProfile =>
      _capabilities.hasFullUnlimitedSystemAccess ||
      _capabilities.canViewOwnProfile;


  bool _shouldShowPostOptions(BuildContext context) => true;

  String? get _groupHeaderLabel {
    if (!widget.showGroupHeader) {
      return null;
    }
    // Invite-only communities are hidden from public view
    if (!widget.showInviteOnlyGroupHeader &&
        widget.post.group?.accessType == CommunityAccessType.inviteOnly) {
      return null;
    }
    final name = widget.post.group?.name.trim() ?? '';
    return name.isEmpty ? null : name;
  }

  String? get _groupId {
    // Invite-only communities are not navigable from public posts
    if (!widget.showInviteOnlyGroupHeader &&
        widget.post.group?.accessType == CommunityAccessType.inviteOnly) {
      return null;
    }

    final groupId = widget.post.groupId?.trim();
    if (groupId != null && groupId.isNotEmpty) {
      return groupId;
    }

    final summaryId = widget.post.group?.id.trim();
    if (summaryId != null && summaryId.isNotEmpty) {
      return summaryId;
    }

    return null;
  }

  double get _immersiveTextTopInset {
    return _groupHeaderLabel != null ? 120.0 : 72.0;
  }

  void _showCapabilityMessage(String message) {
    AuthCapabilityHelper.showLevelRestrictionDialog(context, message: message);
  }

  void _showCommentUnavailableMessage() {
    if (widget.post.isLocked) {
      _showCapabilityMessage('This post is locked.');
      return;
    }

    if (!widget.post.commentsEnabled) {
      _showCapabilityMessage('Comments are turned off for this post.');
      return;
    }

    _showCapabilityMessage(
      'Your account does not currently allow comments or reactions.',
    );
  }

  void _handleCommentTap() {
    if (_canCommentOnPost) {
      _onCommentPressed();
      return;
    }

    _showCommentUnavailableMessage();
  }

  void _handleShareTap() {
    if (_canSharePost) {
      _showShareOptions(context);
      return;
    }

    _showCapabilityMessage(
      widget.post.isLocked
          ? 'This post is locked.'
          : 'Your account does not currently allow sharing posts.',
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isDarkMode = Theme.of(context).brightness == Brightness.dark;
    _capabilities = AuthCapabilityHelper.capabilitiesOf(context);
  }

  @override
  void initState() {
    super.initState();
    _isExpanded = widget.showFullContentByDefault;
    _isImmersiveCaptionExpanded = widget.showFullContentByDefault;
    _initReactionSummary();
    _fetchUserReaction();

    // Cache URL extraction to avoid regex on every build
    _cachedUrls = _cachePostUrls();

    // Pre-compute workplace info for better performance
    _cachedWorkplaceInfo = _computeWorkplaceInfo();

    // Load available reactions using the new API when the widget is created
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<ReactionBloc>().add(
          const LoadNewAvailableReactionsEvent(),
        );
      }
    });
  }

  @override
  void didUpdateWidget(PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showFullContentByDefault != widget.showFullContentByDefault) {
      _isExpanded = widget.showFullContentByDefault;
      _isImmersiveCaptionExpanded = widget.showFullContentByDefault;
    }
    final contentChanged = oldWidget.post.content != widget.post.content;

    // Reset cached values if URL source changed
    if (contentChanged) {
      _cachedUrls = _cachePostUrls();
      _cachedDisplayContent = null;
      _isImmersiveCaptionExpanded = widget.showFullContentByDefault;
    }
    // Reset workplace cache if author changed
    if (oldWidget.post.author.id != widget.post.author.id) {
      _cachedWorkplaceInfo = _computeWorkplaceInfo();
    }
    if (oldWidget.post.id != widget.post.id) {
      _cachedUrls = _cachePostUrls();
      _cachedDisplayContent = null;
      _cachedShouldShowSeeMore = null;
      _cachedImmersiveShouldShowSeeMore = null;
      _cachedHasVideoMedia = null;
      _cachedHasSquareVideoMedia = null;
      _isExpanded = widget.showFullContentByDefault;
      _isImmersiveCaptionExpanded = widget.showFullContentByDefault;
    } else {
      // Same post. When its model changes, what the user left on it goes only
      // where the new model disagrees: another screen updating its own copy
      // (the post detail after a comment) must not wipe it.
      final id = widget.post.id;
      final count = PostCardOverrides.commentsCount(id);
      if (oldWidget.post.commentsCount != widget.post.commentsCount &&
          count != null &&
          count != widget.post.commentsCount) {
        PostCardOverrides.setCommentsCount(id, null);
      }
      final saved = PostCardOverrides.isSaved(id);
      if (oldWidget.post.isSaved != widget.post.isSaved &&
          !_isSaveRequestInFlight &&
          saved != null &&
          saved != widget.post.isSaved) {
        PostCardOverrides.setSaved(id, null);
      }
      final pinned = PostCardOverrides.isPinned(id);
      if (oldWidget.post.isPinned != widget.post.isPinned &&
          !_isPinRequestInFlight &&
          pinned != null &&
          pinned != widget.post.isPinned) {
        PostCardOverrides.setPinned(id, null);
      }
    }
  }

  Future<void> _initReactionSummary() async {
    // Optimization: Only fetch reaction summary if post has reactions
    // This reduces unnecessary network calls for posts with no reactions
    // The viewer reacting on a post loaded without any makes it one that has.
    if (widget.post.totalPostReactions > 0 ||
        widget.post.reactionCount > 0 ||
        PostCardOverrides.hasReaction(widget.post.id)) {
      setState(() {
        _refreshReactionSummaryFutures();
      });
    }
  }

  void _refreshReactionSummaryFutures() {
    _reactionSummaryFuture = ReactionRepository().getReactionSummaryBatched(
      'post',
      widget.post.id,
    );
    _latestReactorSummaryFuture =
        _latestReactorsShown ? _loadLatestReactorSummary() : null;
  }

  Future<dynamic> _loadLatestReactorSummary() {
    return ReactionRepository().getReactionSummary2(
      'post',
      widget.post.id,
      page: 1,
      size: 6,
      includeUsers: true,
      cache: true,
    );
  }

  /// The viewer's reaction on this post, kept apart from the card so a card
  /// mounted later (and every other copy of the post) shows it too.
  void _setReaction(String? reactionId) {
    _currentReaction = reactionId;
    PostCardOverrides.setReaction(widget.post.id, reactionId);
  }

  /// What the reaction shows: the card's own value, else what the viewer last
  /// did on this post, else the post model's.
  String? get _shownReaction =>
      _currentReaction ??
      (PostCardOverrides.hasReaction(widget.post.id)
          ? PostCardOverrides.reaction(widget.post.id)
          : widget.post.currentUserReaction?.reactionId);

  void _fetchUserReaction() async {
    // What the viewer last did on this post wins over the post model, which
    // keeps the reaction it was loaded with.
    if (PostCardOverrides.hasReaction(widget.post.id)) {
      if (mounted) {
        setState(() {
          _currentReaction = PostCardOverrides.reaction(widget.post.id);
        });
      }
      return;
    }

    // Use currentUserReaction from post if available (from bulk fetch)
    if (widget.post.currentUserReaction != null) {
      if (mounted) {
        setState(() {
          _currentReaction = widget.post.currentUserReaction!.reactionId;
        });
      }
      return;
    }

    // Fallback to a fetch shared with the other cards built at the same time
    final userReaction = await ReactionRepository().getUserReactionBatched(
      contentType: 'post',
      contentId: widget.post.id,
    );
    if (mounted) {
      setState(() {
        _currentReaction =
            userReaction != null
                ? userReaction['reaction_id'] as String?
                : null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = context.select<UserProvider, String>(
      (provider) => provider.user.id?.trim() ?? '',
    );
    // A newly mounted card has no previous viewer, so it must not drop the
    // count an earlier mount of this post stored; only a viewer switch does.
    if (_viewingUserId.isNotEmpty && _viewingUserId != currentUserId) {
      PostCardOverrides.setCommentsCount(widget.post.id, null);
    }
    _viewingUserId = currentUserId;
    if (ReportedContentVisibilityService.instance.isPostHidden(
      currentUserId,
      widget.post.id,
    )) {
      return const SizedBox.shrink();
    }

    // Collapses the card the moment its author, or a reposted original's
    // author, is blocked (ticket 2170).
    return HideIfBlocked(
      userIds: [widget.post.author.id, widget.post.sharedPost?.author.id],
      child: _buildCard(context),
    );
  }

  Widget _buildCard(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<PostBloc, PostState>(
          listenWhen:
              (previous, current) =>
                  _isDeletingPost &&
                  ((current is PostDeletedState &&
                          current.deletedPostId == widget.post.id) ||
                      (current is PostDeleteErrorState &&
                          current.postId == widget.post.id)),
          listener: (context, state) {
            _isDeletingPost = false;
            if (state is PostDeletedState) {
              widget.onPostDeleted?.call(widget.post.id);
              PushNotificationBanner.show(
                messenger: ScaffoldMessenger.maybeOf(context),
                message: 'Post deleted successfully!',
                duration: const Duration(seconds: 1),
                position: PushNotificationBannerPosition.bottom,
              );
            } else if (state is PostDeleteErrorState) {
              PushNotificationBanner.show(
                messenger: ScaffoldMessenger.maybeOf(context),
                message: 'Failed to delete post: ${state.message}',
                position: PushNotificationBannerPosition.bottom,
              );
            }
          },
        ),
        BlocListener<CommentBloc, CommentState>(
          listenWhen: (previous, current) {
            return current is PostCommentCountUpdatedState &&
                current.postId == widget.post.id;
          },
          listener: (context, state) {
            if (state is PostCommentCountUpdatedState) {
              final viewingUserId =
                  Provider.of<UserProvider>(
                    context,
                    listen: false,
                  ).user.id?.trim() ??
                  '';
              if (state.userId != null && state.userId != viewingUserId) {
                return;
              }
              // CommentBloc already keeps the count in PostCardOverrides, for
              // a card that is not here to listen too; this one shows it.
              setState(() {});
            }
          },
        ),
      ],
      child:
          _useImmersiveDesignForAllPosts
              ? _buildImmersivePostCard(context)
              : _buildClassicPostCard(context),
    );
  }

  static const bool _useImmersiveDesignForAllPosts = true;

  Widget _buildClassicPostCard(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8.0),
      elevation: 0,
      color: AppColors.getCardSurface(context),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(0)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(context),
          _buildContent(context),
          _buildImage(context),
          _buildReactionsBar(),
          if (widget.showInteractions) _buildActionsBar(context),
        ],
      ),
    );
  }

  Widget _buildImmersivePostCard(BuildContext context) {
    const cardRadius = 24.0;
    if (widget.post.sharedPost != null) {
      return _buildImmersiveSharedPostCard(
        context,
        sharedPost: widget.post.sharedPost!,
        cardRadius: cardRadius,
      );
    }

    if (_useStackedMediaLayout) {
      return _buildStackedMediaPostCard(context);
    }

    final hasMedia = widget.post.images.isNotEmpty;
    final hasVideoMedia = widget.post.images.isNotEmpty && _hasVideoMedia();
    final cardHeight = _resolveImmersiveCardHeight(
      context,
      hasVideoMedia: hasVideoMedia,
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 14),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(cardRadius),
        boxShadow: const [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, 0.22),
            blurRadius: 22,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(cardRadius),
        child: SizedBox(
          height: cardHeight,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildImmersiveBackground(context, mediaHeight: cardHeight),
              if (hasMedia)
                IgnorePointer(
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color.fromRGBO(0, 0, 0, 0.45),
                          Color.fromRGBO(0, 0, 0, 0.1),
                          Color.fromRGBO(0, 0, 0, 0.65),
                        ],
                        stops: [0.0, 0.45, 1.0],
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _buildImmersiveHeader(context),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _buildImmersiveFooter(context, mediaHeight: cardHeight),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImmersiveSharedPostCard(
    BuildContext context, {
    required SharedPost sharedPost,
    required double cardRadius,
  }) {
    final isDarkMode = _isDarkMode;
    final primaryTextColor =
        isDarkMode ? const Color(0xFFE6E6E6) : Colors.black87;
    final secondaryTextColor =
        isDarkMode ? const Color(0xFFADADAD) : Colors.black54;
    final displayContent = _getDisplayContent();

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 14),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(cardRadius),
        boxShadow: const [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, 0.22),
            blurRadius: 22,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(cardRadius),
        child: Container(
          decoration: _buildTextOnlyBackgroundDecoration(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildImmersiveHeader(context),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (displayContent.isNotEmpty) ...[
                      ClickableMentionText(
                        content: displayContent,
                        mentionedUsers: widget.post.mentionedUsers,
                        tags: widget.post.tags,
                        onTagTap: _onTagTapped,
                        isVerified: widget.isVerified,
                        allowUnverifiedProfileNavigation:
                            widget.allowUnverifiedProfileNavigation,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: primaryTextColor,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                        ),
                        onNavigationStart: widget.onNavigationStart,
                        onNavigationEnd: widget.onNavigationEnd,
                      ),
                      const SizedBox(height: 6),
                    ],
                    Row(
                      children: [
                        Icon(
                          Icons.repeat_rounded,
                          size: 14,
                          color: secondaryTextColor,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Shared a post',
                          style: TextStyle(
                            color: secondaryTextColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    EmbeddedSharedPostCard(
                      sharedPost: sharedPost,
                      feedVideoItems: widget.feedVideoItems,
                      hydrateVideoFeedWithGlobalPosts:
                          widget.hydrateVideoFeedWithGlobalPosts,
                      onTap:
                          sharedPost.id.isNotEmpty
                              ? () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder:
                                        (_) => PostDetailPage(
                                          postId: sharedPost.id,
                                          isVerified: widget.isVerified,
                                          showReportedIndicator:
                                              widget.showReportedIndicator,
                                        ),
                                  ),
                                );
                              }
                              : null,
                    ),
                    const SizedBox(height: 12),
                    _buildImmersiveActionsRow(context),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImmersiveBackground(
    BuildContext context, {
    required double mediaHeight,
  }) {
    if (widget.post.sharedPost != null) {
      return _buildSharedPostBackground(context);
    }

    if (widget.post.images.isNotEmpty) {
      return _buildImmersiveImage(context, mediaHeight);
    }

    final urls = _cachedUrls ?? [];
    final hasUrls = urls.isNotEmpty;
    final previewUrls = _filterPreviewUrls(urls);
    final hasPreviewUrls = previewUrls.isNotEmpty;
    final isHashtagLinkOnlyPost = hasUrls && !hasPreviewUrls;
    final isUrlOnlyContent = _isUrlOnlyContent();
    if (isUrlOnlyContent && hasPreviewUrls) {
      return _buildImmersiveUrlOnlyBackground(context, previewUrls.first);
    }

    final usesAvatarBackground = _usesAvatarBackgroundForTextOnlyPost();
    final usesLightForeground = _usesImmersiveLightForeground(context);
    final primaryTextColor =
        usesLightForeground ? Colors.white : _textOnlyPrimaryColor(context);
    final secondaryTextColor =
        usesLightForeground ? Colors.white70 : _textOnlySecondaryColor(context);

    final displayContent = _getDisplayContent();
    final hashtagFallbackContent =
        isHashtagLinkOnlyPost ? _buildHashtagFallbackContent() : '';
    final effectiveDisplayContent =
        displayContent.isNotEmpty ? displayContent : hashtagFallbackContent;
    final textStyle = TextStyle(
      color: primaryTextColor,
      fontSize: 16,
      fontWeight: FontWeight.w500,
      height: 1.25,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        if (usesAvatarBackground)
          _buildTextOnlyAvatarBackground(context)
        else
          Container(decoration: _buildTextOnlyBackgroundDecoration(context)),
        Padding(
          padding: EdgeInsets.fromLTRB(16, _immersiveTextTopInset, 16, 72),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final shouldShowSeeMore =
                  hasPreviewUrls
                      ? false
                      : _calculateImmersiveShouldShowSeeMore(
                        content: effectiveDisplayContent,
                        maxWidth: constraints.maxWidth,
                        context: context,
                      );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  if (hasPreviewUrls)
                    Flexible(
                      fit: FlexFit.loose,
                      child: SizedBox(
                        width: double.infinity,
                        child: _WebPreviewCardWithDirectLink(
                          url: previewUrls.first,
                          showMiniWebView: true,
                        ),
                      ),
                    )
                  else if (effectiveDisplayContent.isNotEmpty)
                    Flexible(
                      fit: _isExpanded ? FlexFit.tight : FlexFit.loose,
                      child:
                          _isExpanded
                              ? widget.showFullContentByDefault
                                  ? ClickableMentionText(
                                    content: effectiveDisplayContent,
                                    mentionedUsers: widget.post.mentionedUsers,
                                    tags: widget.post.tags,
                                    onTagTap: _onTagTapped,
                                    isVerified: widget.isVerified,
                                    allowUnverifiedProfileNavigation:
                                        widget.allowUnverifiedProfileNavigation,
                                    maxLines: null,
                                    overflow: TextOverflow.visible,
                                    style: textStyle,
                                    onNavigationStart: widget.onNavigationStart,
                                    onNavigationEnd: widget.onNavigationEnd,
                                  )
                                  : SingleChildScrollView(
                                    child: ClickableMentionText(
                                      content: effectiveDisplayContent,
                                      mentionedUsers:
                                          widget.post.mentionedUsers,
                                      tags: widget.post.tags,
                                      onTagTap: _onTagTapped,
                                      isVerified: widget.isVerified,
                                      allowUnverifiedProfileNavigation:
                                          widget
                                              .allowUnverifiedProfileNavigation,
                                      maxLines: null,
                                      overflow: TextOverflow.visible,
                                      style: textStyle,
                                      onNavigationStart:
                                          widget.onNavigationStart,
                                      onNavigationEnd: widget.onNavigationEnd,
                                    ),
                                  )
                              : ClickableMentionText(
                                content: effectiveDisplayContent,
                                mentionedUsers: widget.post.mentionedUsers,
                                tags: widget.post.tags,
                                onTagTap: _onTagTapped,
                                isVerified: widget.isVerified,
                                allowUnverifiedProfileNavigation:
                                    widget.allowUnverifiedProfileNavigation,
                                maxLines: 5,
                                overflow: TextOverflow.ellipsis,
                                style: textStyle,
                                onNavigationStart: widget.onNavigationStart,
                                onNavigationEnd: widget.onNavigationEnd,
                              ),
                    )
                  else
                    Text(
                      'No caption',
                      style: TextStyle(
                        color: secondaryTextColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  if (shouldShowSeeMore && !widget.showFullContentByDefault)
                    TextButton(
                      onPressed: () => _openPostDetailsFromSeeMore(context),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.only(top: 4),
                        minimumSize: const Size(0, 34),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        'See more',
                        style: TextStyle(
                          color: AppColors.getPrimary(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (widget.post.tags.isNotEmpty &&
                      !isHashtagLinkOnlyPost) ...[
                    const SizedBox(height: 10),
                    Text(
                      widget.post.tags.map((tag) => '#$tag').join('  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: secondaryTextColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  bool _usesAvatarBackgroundForTextOnlyPost() {
    final hasUrls = (_cachedUrls ?? []).isNotEmpty;
    return widget.post.images.isEmpty && !hasUrls;
  }

  bool _usesImmersiveLightForeground(BuildContext context) {
    // Media cards sit on the card surface, not on the picture.
    if (_useStackedMediaLayout) return false;
    final isDarkMode = _isDarkMode;
    return widget.post.images.isNotEmpty ||
        (_usesAvatarBackgroundForTextOnlyPost() && isDarkMode);
  }

  Widget _buildTextOnlyAvatarBackground(BuildContext context) {
    final isDarkMode = _isDarkMode;
    final profilePicFileId = _resolveProfilePicFileId(context);
    final initial =
        widget.post.author.firstName.isNotEmpty
            ? widget.post.author.firstName[0].toUpperCase()
            : '?';
    final avatarOpacity = isDarkMode ? _textOnlyAvatarBackgroundOpacity : 0.54;
    final placeholderColor =
        isDarkMode ? const Color(0xFF353535) : const Color(0xFFE6ECF5);
    final initialColor = isDarkMode ? Colors.white70 : const Color(0xFF8E9AAF);
    final overlayDecoration =
        isDarkMode
            ? const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.fromRGBO(0, 0, 0, 0.42),
                  Color.fromRGBO(0, 0, 0, 0.58),
                  Color.fromRGBO(0, 0, 0, 0.72),
                ],
                stops: [0.0, 0.55, 1.0],
              ),
            )
            : const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.fromRGBO(255, 255, 255, 0.32),
                  Color.fromRGBO(255, 255, 255, 0.42),
                  Color.fromRGBO(255, 255, 255, 0.54),
                ],
                stops: [0.0, 0.55, 1.0],
              ),
            );

    return Stack(
      fit: StackFit.expand,
      children: [
        Opacity(
          opacity: avatarOpacity,
          child: AppImage(
            containerName: 'user',
            fileId: profilePicFileId,
            fit: BoxFit.cover,
            enableFullscreenView: false,
            noImageUrl: 'assets/images/no-profile-pic.png',
            placeholder: Container(
              color: placeholderColor,
              alignment: Alignment.center,
              child: Text(
                initial,
                style: TextStyle(
                  color: initialColor,
                  fontSize: 54,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            errorWidget: Container(
              color: placeholderColor,
              alignment: Alignment.center,
              child: Text(
                initial,
                style: TextStyle(
                  color: initialColor,
                  fontSize: 54,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
        Container(decoration: overlayDecoration),
      ],
    );
  }

  Widget _buildSharedPostBackground(BuildContext context) {
    final isDarkMode = _isDarkMode;
    final primaryTextColor =
        isDarkMode ? const Color(0xFFE6E6E6) : Colors.black87;
    final secondaryTextColor =
        isDarkMode ? const Color(0xFFADADAD) : Colors.black54;
    final displayContent = _getDisplayContent();

    return Stack(
      fit: StackFit.expand,
      children: [
        Container(decoration: _buildTextOnlyBackgroundDecoration(context)),
        Padding(
          padding: EdgeInsets.fromLTRB(16, _immersiveTextTopInset, 16, 72),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (displayContent.isNotEmpty) ...[
                  Text(
                    displayContent,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: primaryTextColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Row(
                  children: [
                    Icon(
                      Icons.repeat_rounded,
                      size: 14,
                      color: secondaryTextColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Shared a post',
                      style: TextStyle(
                        color: secondaryTextColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                EmbeddedSharedPostCard(
                  sharedPost: widget.post.sharedPost,
                  feedVideoItems: widget.feedVideoItems,
                  hydrateVideoFeedWithGlobalPosts:
                      widget.hydrateVideoFeedWithGlobalPosts,
                  onTap:
                      widget.post.sharedPost != null &&
                              widget.post.sharedPost!.id.isNotEmpty
                          ? () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder:
                                    (_) => PostDetailPage(
                                      postId: widget.post.sharedPost!.id,
                                      isVerified: widget.isVerified,
                                      showReportedIndicator:
                                          widget.showReportedIndicator,
                                    ),
                              ),
                            );
                          }
                          : null,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildImmersiveUrlOnlyBackground(BuildContext context, String url) {
    return Container(
      decoration: _buildTextOnlyBackgroundDecoration(context),
      padding: EdgeInsets.fromLTRB(12, _immersiveTextTopInset + 4, 12, 64),
      child: _WebPreviewCardWithDirectLink(url: url, showMiniWebView: true),
    );
  }

  BoxDecoration _buildTextOnlyBackgroundDecoration(BuildContext context) {
    final isDarkMode = _isDarkMode;
    if (isDarkMode) {
      return const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFF2B2B2E), Color(0xFF3A3A3D)],
        ),
      );
    }

    return const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFFFFF), Color(0xFFF6F8FC)],
      ),
    );
  }

  Color _textOnlyPrimaryColor(BuildContext context) {
    final isDarkMode = _isDarkMode;
    return isDarkMode ? const Color(0xFFE6E6E6) : Colors.black87;
  }

  Color _textOnlySecondaryColor(BuildContext context) {
    final isDarkMode = _isDarkMode;
    return isDarkMode ? const Color(0xFFADADAD) : Colors.black54;
  }

  Widget _buildImmersiveImage(
    BuildContext context,
    double mediaHeight, {
    bool wholeMedia = false,
  }) {
    final hasTopRightOptionsMenu =
        !wholeMedia && _shouldShowPostOptions(context);
    final preserveVideoAspectRatio = _hasSquareVideoMedia();
    return UniformMediaContainer(
      imageFileIds: widget.post.images,
      feedVideoItems: widget.feedVideoItems,
      hydrateVideoFeedWithGlobalPosts: widget.hydrateVideoFeedWithGlobalPosts,
      preferFullscreenImageViewer: widget.preferFullscreenImageViewer,
      containerName: 'user',
      content: widget.post.content,
      enableFullscreenView: true,
      postId: widget.post.id,
      groupId: widget.post.groupId,
      initialReactionId: _shownReaction,
      initialReactionCount: _resolveInitialReactionCount(),
      initialCommentCount: _commentCount,
      initialShareCount: widget.post.shareCount,
      initialViewCount: widget.post.viewCount,
      isVerifiedUser: widget.isVerified,
      authorId: widget.post.author.id,
      authorName: widget.post.author.fullName,
      authorUsername: widget.post.author.profile.userName,
      authorUseNickname: widget.post.author.profile.useNickname,
      authorProfilePicFileId: widget.post.author.profile.profilePic,
      authorUserLevel: widget.post.author.userLevel,
      hasTopRightOptionsMenu: hasTopRightOptionsMenu,
      preserveVideoAspectRatio: preserveVideoAspectRatio,
      padding: EdgeInsets.zero,
      mediaHeight: mediaHeight,
      showWholeMedia: wholeMedia,
    );
  }

  double _resolveImmersiveCardHeight(
    BuildContext context, {
    required bool hasVideoMedia,
  }) {
    if (widget.post.images.isEmpty) {
      final hasUrls = (_cachedUrls ?? []).isNotEmpty;
      if (_isUrlOnlyContent()) {
        return _immersiveUrlPreviewHeight;
      }
      if (hasUrls) {
        return _immersiveUrlWithTextHeight;
      }
      if (widget.showFullContentByDefault) {
        return _resolveExpandedTextOnlyHeight(context);
      }
      return _isExpanded
          ? _immersiveTextOnlyExpandedHeight
          : _immersiveTextOnlyHeight;
    }

    if (hasVideoMedia) {
      if (_hasSquareVideoMedia()) {
        return (MediaQuery.sizeOf(context).width - _immersiveHorizontalMargin)
            .clamp(0.0, double.infinity)
            .toDouble();
      }
      return _immersiveVideoHeight;
    }

    final squareHeight =
        (MediaQuery.sizeOf(context).width - _immersiveHorizontalMargin)
            .clamp(0.0, double.infinity)
            .toDouble();
    return squareHeight;
  }

  double _resolveExpandedTextOnlyHeight(BuildContext context) {
    final content = _getDisplayContent();
    if (content.trim().isEmpty) {
      return _immersiveTextOnlyHeight;
    }

    final screenWidth = MediaQuery.sizeOf(context).width;
    final textMaxWidth =
        (screenWidth - _immersiveHorizontalMargin - 32)
            .clamp(0.0, double.infinity)
            .toDouble();
    if (textMaxWidth <= 0) {
      return _immersiveTextOnlyExpandedHeight;
    }

    final textPainter = TextPainter(
      text: TextSpan(
        text: content,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          height: 1.25,
        ),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: textMaxWidth);

    final hasUrls = (_cachedUrls ?? []).isNotEmpty;
    final hasPreviewUrls = _filterPreviewUrls(_cachedUrls ?? []).isNotEmpty;
    final isHashtagLinkOnlyPost = hasUrls && !hasPreviewUrls;
    final tagsHeight =
        widget.post.tags.isNotEmpty && !isHashtagLinkOnlyPost ? 34.0 : 0.0;
    final resolvedHeight =
        _immersiveTextTopInset + textPainter.height + tagsHeight + 96;

    return resolvedHeight
        .clamp(_immersiveTextOnlyHeight, double.infinity)
        .toDouble();
  }

  bool _hasVideoMedia() =>
      _cachedHasVideoMedia ??= _hasVideoMediaEntries(widget.post.images);

  bool _hasSquareVideoMedia() =>
      _cachedHasSquareVideoMedia ??= _hasSquareVideoMediaEntries(widget.post.images);

  bool _hasVideoMediaEntries(List<String> mediaEntries) {
    for (final mediaEntry in mediaEntries) {
      final trimmed = mediaEntry.trim();
      if (trimmed.isEmpty) continue;

      final lower = trimmed.toLowerCase();
      if (VideoStreamSupport.isVideoLikeMediaReference(lower)) {
        return true;
      }

      final decoded = _decodeMediaDescriptor(trimmed);
      if (decoded == null) continue;

      final mediaType = _extractMediaType(decoded);
      if (mediaType != null && mediaType.contains('video')) {
        return true;
      }
    }

    return false;
  }

  bool _hasSquareVideoMediaEntries(List<String> mediaEntries) {
    for (final mediaEntry in mediaEntries) {
      final trimmed = mediaEntry.trim();
      if (trimmed.isEmpty) continue;

      final decoded = _decodeMediaDescriptor(trimmed);
      if (decoded == null) continue;

      final mediaType = _extractMediaType(decoded);
      if (mediaType == null || !mediaType.contains('video')) {
        continue;
      }

      final aspectRatio = _extractAspectRatio(decoded);
      if (aspectRatio != null &&
          aspectRatio.isFinite &&
          aspectRatio > 0 &&
          (aspectRatio - 1.0).abs() <= 0.08) {
        return true;
      }
    }

    return false;
  }

  Map<String, dynamic>? _decodeMediaDescriptor(String mediaEntry) {
    try {
      final decoded = jsonDecode(mediaEntry);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry(key.toString(), value));
      }
    } catch (_) {
      // Non-JSON media values are handled by string checks and fallback sizing.
    }

    return null;
  }

  String? _extractMediaType(Map<String, dynamic> descriptor) {
    final metadata =
        descriptor['metadata'] is Map
            ? (descriptor['metadata'] as Map).map(
              (key, value) => MapEntry(key.toString(), value),
            )
            : const <String, dynamic>{};

    final mediaType =
        (descriptor['type'] ??
                descriptor['content_type'] ??
                descriptor['contentType'] ??
                descriptor['media_type'] ??
                descriptor['mediaType'] ??
                descriptor['mime_type'] ??
                descriptor['mimeType'] ??
                metadata['content_type'] ??
                metadata['contentType'] ??
                metadata['mime_type'] ??
                metadata['mimeType'])
            ?.toString()
            .toLowerCase()
            .trim();

    if (mediaType == null || mediaType.isEmpty) {
      return null;
    }
    return mediaType;
  }

  double? _extractAspectRatio(Map<String, dynamic> descriptor) {
    final dimensions = _normalizeNestedMap(
      descriptor['dimensions'] ??
          _normalizeNestedMap(descriptor['metadata'])['dimensions'],
    );

    final candidates = <dynamic>[
      descriptor['aspect_ratio'],
      descriptor['aspectRatio'],
      descriptor['videoAspectRatio'],
      descriptor['video_aspect_ratio'],
      dimensions['aspect_ratio'],
      dimensions['aspectRatio'],
    ];

    for (final candidate in candidates) {
      final ratio = _parseAspectRatio(candidate);
      if (ratio != null && ratio > 0 && ratio.isFinite) {
        return ratio;
      }
    }

    final width =
        _parseDimension(
          dimensions['width'] ??
              descriptor['width'] ??
              descriptor['videoWidth'],
        ) ??
        0;
    final height =
        _parseDimension(
          dimensions['height'] ??
              descriptor['height'] ??
              descriptor['videoHeight'],
        ) ??
        0;

    if (width > 0 && height > 0) {
      return width / height;
    }

    return null;
  }

  Map<String, dynamic> _normalizeNestedMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return value.map(
        (key, nestedValue) => MapEntry(key.toString(), nestedValue),
      );
    }
    return const <String, dynamic>{};
  }

  double? _parseAspectRatio(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();

    final normalized = value.toString().trim();
    if (normalized.isEmpty) return null;

    if (normalized.contains(':')) {
      final parts = normalized.split(':');
      if (parts.length == 2) {
        final width = double.tryParse(parts[0]) ?? 0;
        final height = double.tryParse(parts[1]) ?? 0;
        if (width > 0 && height > 0) {
          return width / height;
        }
      }
    }

    return double.tryParse(normalized);
  }

  double? _parseDimension(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  Widget _buildImmersiveHeader(BuildContext context, {bool stacked = false}) {
    final usesLightForeground = _usesImmersiveLightForeground(context);
    final isDarkMode = _isDarkMode;
    final primaryForeground =
        usesLightForeground ? Colors.white : _textOnlyPrimaryColor(context);
    final secondaryForeground =
        usesLightForeground ? Colors.white70 : _textOnlySecondaryColor(context);
    const authorFontSize = 15.0;
    const subtitleFontSize = 12.0;
    const subtitleIconSize = 12.0;
    final avatarPlaceholderBg =
        usesLightForeground
            ? Colors.white24
            : (isDarkMode ? Colors.white12 : Colors.black12);
    final optionsButtonBg =
        stacked
            ? Colors.transparent
            : usesLightForeground
            ? Colors.black.withValues(alpha: 0.3)
            : (isDarkMode
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.08));

    final profilePicFileId = _resolveProfilePicFileId(context);
    final subtitle =
        stacked ? _buildStackedSubtitle() : _buildImmersiveSubtitle();

    return Padding(
      padding: EdgeInsets.fromLTRB(14, 14, 10, stacked ? 12 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (_groupHeaderLabel != null)
                GestureDetector(
                  onTap: () => _openGroupDetail(context),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: () {
                              final coverUrl = widget.post.group?.coverPhotoUrl;
                              if (coverUrl != null && coverUrl.isNotEmpty) {
                                return AppImage(
                                  containerName: 'user',
                                  fileId: coverUrl,
                                  width: 44,
                                  height: 44,
                                  fadeInDuration: Duration.zero,
                                  fadeOutDuration: Duration.zero,
                                  fit: BoxFit.cover,
                                  borderRadius: 0,
                                );
                              }
                              return Container(
                                color: AppColors.getPrimary(
                                  context,
                                ).withValues(alpha: 0.15),
                                child: Icon(
                                  Icons.groups_2_outlined,
                                  size: 22,
                                  color: AppColors.getPrimary(context),
                                ),
                              );
                            }(),
                          ),
                        ),
                        Positioned(
                          bottom: -4,
                          left: -4,
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.black.withValues(alpha: 0.6),
                                width: 2,
                              ),
                            ),
                            child: CircularProfilePicture(
                              imageUrl: profilePicFileId,
                              radius: 10,
                              useAppImage: true,
                              containerName: 'user',
                              userLevel: widget.post.author.userLevel,
                              backgroundColor: avatarPlaceholderBg,
                              iconColor: primaryForeground,
                              fallbackChild: Text(
                                widget.post.author.firstName.isNotEmpty
                                    ? widget.post.author.firstName[0]
                                        .toUpperCase()
                                    : '?',
                                style: TextStyle(
                                  color: primaryForeground,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                CircularProfilePicture(
                  imageUrl: profilePicFileId,
                  radius: stacked ? 23 : 21,
                  useAppImage: true,
                  containerName: 'user',
                  userLevel: widget.post.author.userLevel,
                  backgroundColor: avatarPlaceholderBg,
                  iconColor: primaryForeground,
                  fallbackChild: Text(
                    widget.post.author.firstName.isNotEmpty
                        ? widget.post.author.firstName[0].toUpperCase()
                        : '?',
                    style: TextStyle(
                      color: primaryForeground,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: () => _openAuthorProfile(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_groupHeaderLabel != null) ...[
                        GestureDetector(
                          onTap: () => _openGroupDetail(context),
                          child: Text(
                            _groupHeaderLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: authorFontSize,
                              fontWeight: FontWeight.w700,
                              color: primaryForeground,
                            ),
                          ),
                        ),
                        const SizedBox(height: 1),
                      ],
                      PostAuthorName(
                        authorId: widget.post.author.id,
                        hasBadge: widget.post.author.profile.hasBadge,
                        name: AccountDisplayName(
                          realName: widget.post.author.fullName,
                          nickname: widget.post.author.profile.userName,
                          useNickname: widget.post.author.profile.useNickname,
                          authorId: widget.post.author.id,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color:
                                _groupHeaderLabel != null
                                    ? secondaryForeground
                                    : primaryForeground,
                            fontSize:
                                _groupHeaderLabel != null
                                    ? subtitleFontSize
                                    : authorFontSize,
                            fontWeight:
                                _groupHeaderLabel != null
                                    ? FontWeight.w500
                                    : FontWeight.w700,
                          ),
                        ),
                      ),
                      if (_isPinned) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.push_pin_rounded,
                              color: secondaryForeground,
                              size: 13,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Pinned post',
                              style: TextStyle(
                                color: secondaryForeground,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          if (!stacked) ...[
                            Icon(
                              Icons.location_on_outlined,
                              color: secondaryForeground,
                              size: subtitleIconSize,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Expanded(
                            child: Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: secondaryForeground,
                                fontSize: stacked ? 13 : subtitleFontSize,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.showInteractions && _shouldShowPostOptions(context))
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: optionsButtonBg,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    splashRadius: 18,
                    icon: Icon(Icons.more_horiz, color: primaryForeground),
                    onPressed: () => _showPostOptions(context),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildImmersiveFooter(
    BuildContext context, {
    required double mediaHeight,
  }) {
    final urls = _cachedUrls ?? [];
    final hasPreviewUrls = _filterPreviewUrls(urls).isNotEmpty;
    final hasDisplayContent = _getDisplayContent().trim().isNotEmpty;
    final showBottomCaption =
        widget.post.images.isNotEmpty || (hasPreviewUrls && hasDisplayContent);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildImmersiveActionsRow(context),
          if (showBottomCaption) ...[
            const SizedBox(height: 8),
            _buildImmersiveCaption(mediaHeight: mediaHeight),
          ],
        ],
      ),
    );
  }

  Widget _buildImmersiveActionsRow(BuildContext context) {
    return FutureBuilder<dynamic>(
      future: _reactionSummaryFuture,
      builder: (context, snapshot) {
        final reactionCount = _extractReactionTotalFromSummary(snapshot.data);
        final statusBadges = <Widget>[
          if (_shouldShowReportedIndicator)
            _buildReportedBadge(
              context,
              backgroundColor: Colors.black.withValues(
                alpha: _useStackedMediaLayout ? 0.6 : 0.35,
              ),
            ),
          if (_shouldShowHiddenIndicator)
            _buildHiddenCommunityBadge(
              context,
              backgroundColor: Colors.black.withValues(
                alpha: _useStackedMediaLayout ? 0.6 : 0.35,
              ),
            ),
          if (_shouldShowCommentsDisabledIndicator)
            _buildCommentsDisabledBadge(
              context,
              backgroundColor: Colors.black.withValues(
                alpha: _useStackedMediaLayout ? 0.6 : 0.35,
              ),
            ),
          if (_shouldShowLockedIndicator)
            _buildLockedBadge(
              context,
              backgroundColor: Colors.black.withValues(
                alpha: _useStackedMediaLayout ? 0.6 : 0.35,
              ),
            ),
        ];

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _buildImmersiveReactionButton(context, reactionCount),
                const SizedBox(width: 14),
                _buildImmersiveMetricButton(
                  icon: Icons.chat_bubble_outline_rounded,
                  countLabel: _formatCompactMetric(_commentCount),
                  onTap: _handleCommentTap,
                ),
                const SizedBox(width: 14),
                _buildImmersiveMetricButton(
                  icon: Icons.visibility_outlined,
                  countLabel: _formatCompactMetric(_viewCount),
                  onTap: () {},
                ),
                const SizedBox(width: 14),
                _buildImmersiveMetricButton(
                  icon: Icons.send_rounded,
                  countLabel: _formatCompactMetric(widget.post.shareCount),
                  onTap: _handleShareTap,
                ),
                const Spacer(),
                _buildImmersiveLatestReactorAvatar(
                  context,
                  reactionCount: reactionCount,
                ),
              ],
            ),
            if (statusBadges.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: statusBadges),
            ],
          ],
        );
      },
    );
  }

  Widget _buildImmersiveLatestReactorAvatar(
    BuildContext context, {
    required int reactionCount,
  }) {
    // Only a post that has reactions (the summary above was requested) has
    // reactors to show; the first build that shows them asks once.
    if (_reactionSummaryFuture != null && !_latestReactorsShown) {
      _latestReactorsShown = true;
      _latestReactorSummaryFuture = _loadLatestReactorSummary();
    }
    return FutureBuilder<dynamic>(
      future: _latestReactorSummaryFuture,
      builder: (context, snapshot) {
        final reactorAvatars = _extractRecentReactorAvatars(snapshot.data);
        if (reactorAvatars.isEmpty) {
          return const SizedBox.shrink();
        }

        final canOpenSummary = reactionCount > 0;
        const avatarSize = 28.0;
        final visibleAvatars =
            reactorAvatars.length > 3
                ? reactorAvatars.sublist(0, 3)
                : reactorAvatars;
        final step = avatarSize * 0.28;
        final stackWidth = avatarSize + ((visibleAvatars.length - 1) * step);

        return GestureDetector(
          onTap:
              canOpenSummary
                  ? () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder:
                            (context) => ReactionSummary.fromParams(
                              type: 'post',
                              id: widget.post.id,
                            ),
                      ),
                    );
                  }
                  : null,
          child: Transform.translate(
            offset: const Offset(0, -2),
            child: SizedBox(
              width: stackWidth,
              height: avatarSize,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = 0; i < visibleAvatars.length; i++)
                    Positioned(
                      left: i * step,
                      child: _buildReactorAvatarBubble(
                        avatar: visibleAvatars[i],
                        size: avatarSize,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildReactorAvatarBubble({
    required _ReactorAvatarData avatar,
    required double size,
  }) {
    final radius = size / 2;
    final placeholder = CircleAvatar(
      radius: radius,
      backgroundColor: Colors.white,
      child: Text(
        avatar.initial,
        style: const TextStyle(
          color: Colors.black87,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 1.2),
      ),
      child:
          avatar.profilePic.isEmpty
              ? placeholder
              : CircularProfilePicture(
                key: ValueKey(
                  'immersive_reactor_avatar_${avatar.profilePic}_${avatar.initial}',
                ),
                imageUrl: avatar.profilePic,
                radius: radius,
                useAppImage: true,
                containerName: 'user',
                backgroundColor: Colors.white,
                fallbackChild: Text(
                  avatar.initial,
                  style: const TextStyle(
                    color: Colors.black87,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
    );
  }

  List<_ReactorAvatarData> _extractRecentReactorAvatars(dynamic data) {
    final map = _asMap(data);
    if (map == null) return const <_ReactorAvatarData>[];

    final reactions = map['reactions'];
    if (reactions is! List) return const <_ReactorAvatarData>[];

    final avatars = <_ReactorAvatarData>[];
    final seenKeys = <String>{};

    for (final item in reactions) {
      final reactionMap = _asMap(item);
      if (reactionMap == null) continue;

      final reactor =
          _asMap(reactionMap['user']) ??
          _asMap(reactionMap['actor']) ??
          _asMap(reactionMap['reactor']);
      final reactorProfile = _asMap(reactor?['profile']);

      final profilePic = _firstNonEmptyString([
        _readNormalizedString(reactor?['profilePictureUrl']),
        _readNormalizedString(reactor?['profilePicture']),
        _readNormalizedString(reactor?['profilePic']),
        _readNormalizedString(reactor?['avatar']),
        _readNormalizedString(reactorProfile?['profilePictureUrl']),
        _readNormalizedString(reactorProfile?['profilePicture']),
        _readNormalizedString(reactorProfile?['profilePic']),
        _readNormalizedString(reactorProfile?['avatar']),
        _readNormalizedString(reactionMap['profilePictureUrl']),
        _readNormalizedString(reactionMap['profilePicture']),
        _readNormalizedString(reactionMap['profilePic']),
        _readNormalizedString(reactionMap['avatar']),
      ]);

      final firstName = _firstNonEmptyString([
        _readNormalizedString(reactor?['firstName']),
        _readNormalizedString(reactionMap['firstName']),
      ]);
      final lastName = _firstNonEmptyString([
        _readNormalizedString(reactor?['lastName']),
        _readNormalizedString(reactionMap['lastName']),
      ]);
      final combinedName =
          [
            firstName,
            lastName,
          ].where((part) => part.isNotEmpty).join(' ').trim();
      final displayName = _firstNonEmptyString([
        _readNormalizedString(reactor?['fullName']),
        _readNormalizedString(reactor?['displayName']),
        _readNormalizedString(reactor?['name']),
        _readNormalizedString(reactor?['username']),
        _readNormalizedString(reactionMap['fullName']),
        _readNormalizedString(reactionMap['displayName']),
        _readNormalizedString(reactionMap['name']),
        _readNormalizedString(reactionMap['username']),
        combinedName,
      ]);
      final initial =
          displayName.isNotEmpty ? displayName[0].toUpperCase() : '?';

      if (profilePic.isNotEmpty || displayName.isNotEmpty) {
        final avatar = _ReactorAvatarData(
          profilePic: profilePic,
          initial: initial,
        );
        final dedupeKey = '${avatar.profilePic}|${avatar.initial}';
        if (seenKeys.add(dedupeKey)) {
          avatars.add(avatar);
        }
      }

      if (avatars.length >= 3) {
        break;
      }
    }

    return avatars;
  }

  Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      try {
        return Map<String, dynamic>.from(value);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  String _firstNonEmptyString(List<String> values) {
    for (final value in values) {
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  String _readNormalizedString(dynamic value) {
    if (value == null) return '';
    final text = value.toString().trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return '';
    return text;
  }

  Widget _buildImmersiveReactionButton(
    BuildContext context,
    int reactionCount,
  ) {
    final usesLightForeground = _usesImmersiveLightForeground(context);
    final isDarkMode = _isDarkMode;
    final primaryForeground =
        usesLightForeground ? Colors.white : _textOnlyPrimaryColor(context);
    const reactionCountFontSize = 14.0;

    return BlocListener<ReactionBloc, ReactionState>(
      listenWhen: (previous, current) {
        if (current is NewReactionToggledState) {
          return current.contentId == widget.post.id;
        } else if (current is NewReactionToggleErrorState) {
          return current.contentId == widget.post.id;
        } else if (current is ReactionSubmittedState) {
          return current.postId == widget.post.id;
        } else if (current is ReactionDeletedState) {
          return current.postId == widget.post.id;
        }
        return false;
      },
      listener: (context, state) {
        if (state is NewReactionToggledState &&
            state.contentId == widget.post.id) {
          final toggled = state.viewerReaction;
          if (toggled != null) {
            setState(() {
              _setReaction(toggled.id);
            });
          }
          setState(() {
            _refreshReactionSummaryFutures();
          });
          _fetchUserReaction();
        } else if (state is NewReactionToggleErrorState &&
            state.contentId == widget.post.id) {
          context
              .findAncestorStateOfType<ScaffoldMessengerState>()!
              .showSnackBar(
                SnackBar(
                  content: Text(state.message),
                  backgroundColor: AppColors.errorColor(context),
                ),
              );
        } else if (state is ReactionSubmittedState &&
            state.postId == widget.post.id) {
          setState(() {
            _setReaction(state.reactionId);
            _refreshReactionSummaryFutures();
          });
          _fetchUserReaction();
        } else if (state is ReactionDeletedState &&
            state.postId == widget.post.id) {
          setState(() {
            _setReaction(null);
            _refreshReactionSummaryFutures();
          });
          _fetchUserReaction();
        }
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            decoration: BoxDecoration(
              color:
                  usesLightForeground
                      ? Colors.black.withValues(alpha: 0.32)
                      : (isDarkMode
                          ? Colors.white.withValues(alpha: 0.08)
                          // the like icon is white: on a white media card it
                          // needs a darker pill than the text-only cards use
                          : Colors.black.withValues(
                            alpha: _useStackedMediaLayout ? 0.55 : 0.08,
                          )),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color:
                    usesLightForeground
                        ? Colors.white24
                        : (isDarkMode ? Colors.white12 : Colors.black12),
              ),
            ),
            child: NewAnimatedReactionButton(
              contentId: widget.post.id,
              contentType: 'post',
              currentReactionId: _currentReaction,
              compact: true,
              alignPopupRight: false,
              centerPopup: true,
              label: '',
              canSelectReaction: (_, _) => _canReactOnPost,
              onReactionSelected: (contentId, reactionId) {
                if (!_canReactOnPost) {
                  _showCapabilityMessage(
                    widget.post.isLocked
                        ? 'This post is locked.'
                        : 'Your account does not currently allow comments or reactions.',
                  );
                  return;
                }

                String? reactionIdToSend = reactionId;
                if (reactionId == null || reactionId.isEmpty) {
                  reactionIdToSend = _currentReaction;
                  if (reactionIdToSend == null || reactionIdToSend.isEmpty) {
                    return;
                  }
                  _currentReaction = null;
                } else {
                  _currentReaction = reactionId;
                }
                if (reactionIdToSend != null && reactionIdToSend.isNotEmpty) {
                  context.read<ReactionBloc>().add(
                    NewToggleReactionEvent(
                      contentType: 'post',
                      contentId: contentId,
                      reactionId: reactionIdToSend,
                    ),
                  );
                }
              },
            ),
          ),
          const SizedBox(width: 6),
          Text(
            _formatCompactMetric(reactionCount),
            style: TextStyle(
              color: primaryForeground,
              fontSize: reactionCountFontSize,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImmersiveMetricButton({
    required IconData icon,
    required String countLabel,
    required VoidCallback onTap,
    bool showCount = true,
  }) {
    final usesLightForeground = _usesImmersiveLightForeground(context);
    final primaryForeground =
        usesLightForeground ? Colors.white : _textOnlyPrimaryColor(context);
    const metricFontSize = 14.0;
    const metricIconSize = 16.0;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: primaryForeground, size: metricIconSize),
              if (showCount) ...[
                const SizedBox(width: 4),
                Text(
                  countLabel,
                  style: TextStyle(
                    color: primaryForeground,
                    fontSize: metricFontSize,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImmersiveCaption({required double mediaHeight}) {
    final content = _getDisplayContent().replaceAll('\n', ' ').trim();
    final handle = _buildAuthorHandle();
    final captionText = content.isNotEmpty ? '$handle  $content' : handle;
    final maxCaptionHeight = (mediaHeight * 0.30).clamp(120.0, 300.0);
    const captionStyle = TextStyle(
      color: Colors.white,
      fontSize: 16,
      fontWeight: FontWeight.w500,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final shouldShowSeeMore = _calculateImmersiveShouldShowSeeMore(
          content: captionText,
          maxWidth: constraints.maxWidth,
          context: context,
          maxLines: 2,
        );
        final showScrollableExpandedCaption =
            shouldShowSeeMore && _isImmersiveCaptionExpanded;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showScrollableExpandedCaption)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxCaptionHeight),
                child: SingleChildScrollView(
                  child: ClickableMentionText(
                    content: captionText,
                    mentionedUsers: widget.post.mentionedUsers,
                    tags: widget.post.tags,
                    onTagTap: _onTagTapped,
                    isVerified: widget.isVerified,
                    allowUnverifiedProfileNavigation:
                        widget.allowUnverifiedProfileNavigation,
                    maxLines: null,
                    overflow: TextOverflow.visible,
                    style: captionStyle,
                    onNavigationStart: widget.onNavigationStart,
                    onNavigationEnd: widget.onNavigationEnd,
                  ),
                ),
              )
            else
              ClickableMentionText(
                content: captionText,
                mentionedUsers: widget.post.mentionedUsers,
                tags: widget.post.tags,
                onTagTap: _onTagTapped,
                isVerified: widget.isVerified,
                allowUnverifiedProfileNavigation:
                    widget.allowUnverifiedProfileNavigation,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: captionStyle,
                onNavigationStart: widget.onNavigationStart,
                onNavigationEnd: widget.onNavigationEnd,
              ),
            if (shouldShowSeeMore && !widget.showFullContentByDefault)
              GestureDetector(
                onTap: () => _openPostDetailsFromSeeMore(context),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'See more',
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
    );
  }

  /// A card with media: header, the whole picture or video, the caption, then
  /// the actions (the same like / comment / views / share row as before).
  bool get _useStackedMediaLayout =>
      widget.post.sharedPost == null && widget.post.images.isNotEmpty;

  /// Initial loading frame until the media's own proportions are known.
  static const double _standardBlockRatio = 0.8;

  double _stackedMediaRatio() => _standardBlockRatio;

  /// The media box's initial frame, capped at most of the screen height.
  double _stackedMediaHeight(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = (size.width - _immersiveHorizontalMargin).clamp(
      0.0,
      double.infinity,
    );
    final ratio = _stackedMediaRatio();
    final maxHeight = size.height * 0.75 < 640.0 ? size.height * 0.75 : 640.0;
    return (width / ratio).clamp(120.0, maxHeight < 120.0 ? 120.0 : maxHeight);
  }

  Widget _buildStackedMediaPostCard(BuildContext context) {
    const cardRadius = 20.0;
    final mediaHeight = _stackedMediaHeight(context);
    return RepaintBoundary(
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 14),
        decoration: BoxDecoration(
          color: AppColors.getCardSurface(context),
          borderRadius: BorderRadius.circular(cardRadius),
          border: Border.all(color: AppColors.getDivider(context)),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(cardRadius - 1),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildImmersiveHeader(context, stacked: true),
              _buildImmersiveImage(
                context,
                mediaHeight,
                wholeMedia: true,
              ),
              _buildStackedCaption(context),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: AppColors.getDivider(context),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                child: _buildImmersiveActionsRow(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStackedCaption(BuildContext context) {
    final content = _getDisplayContent().trim();
    if (content.isEmpty) return const SizedBox.shrink();
    final primary = AppColors.getPrimary(context);
    final style = TextStyle(
      color: _textOnlyPrimaryColor(context),
      fontSize: 16,
      fontWeight: FontWeight.w500,
      height: 1.25,
    );

    Widget text({required bool expanded}) => ClickableMentionText(
      content: content,
      mentionedUsers: widget.post.mentionedUsers,
      tags: widget.post.tags,
      onTagTap: _onTagTapped,
      isVerified: widget.isVerified,
      allowUnverifiedProfileNavigation: widget.allowUnverifiedProfileNavigation,
      maxLines: expanded ? null : 2,
      overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
      style: style,
      onNavigationStart: widget.onNavigationStart,
      onNavigationEnd: widget.onNavigationEnd,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final overflows =
              !widget.showFullContentByDefault &&
              _calculateImmersiveShouldShowSeeMore(
                content: content,
                maxWidth: constraints.maxWidth,
                context: context,
                maxLines: 2,
              );
          if (!overflows) return text(expanded: true);

          final linkStyle = TextStyle(
            color: primary,
            fontSize: 16,
            fontWeight: FontWeight.w600,
            height: 1.25,
          );
          if (_isImmersiveCaptionExpanded) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text(expanded: true),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap:
                      () => setState(() => _isImmersiveCaptionExpanded = false),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('See less', style: linkStyle),
                  ),
                ),
              ],
            );
          }
          return Stack(
            children: [
              text(expanded: false),
              Positioned(
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap:
                      () => setState(() => _isImmersiveCaptionExpanded = true),
                  child: Container(
                    padding: const EdgeInsets.only(left: 32),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.getCardSurface(
                            context,
                          ).withValues(alpha: 0),
                          AppColors.getCardSurface(context),
                        ],
                        stops: const [0.0, 0.45],
                      ),
                    ),
                    child: Text('See more', style: linkStyle),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// "2 hours ago · Public" under the author's name on a media card.
  String _buildStackedSubtitle() {
    final privacy = switch (widget.post.privacy) {
      PostPrivacy.public => 'Public',
      PostPrivacy.connectionsOnly => 'Connections',
      PostPrivacy.onlyMe => 'Only me',
    };
    final ago = _formatLongAgo(widget.post.publishedAt);
    // A community post's audience is the community, not the post's own setting.
    if (_groupHeaderLabel != null || widget.post.groupId != null) return ago;
    return '$ago · $privacy';
  }

  String _formatLongAgo(DateTime timestamp) {
    final difference = DateTime.now().difference(timestamp);
    String unit(int n, String word) => '$n $word${n == 1 ? '' : 's'} ago';
    if (difference.inDays > 7) {
      return _longDateFmt.format(timestamp);
    }
    if (difference.inDays > 0) return unit(difference.inDays, 'day');
    if (difference.inHours > 0) return unit(difference.inHours, 'hour');
    if (difference.inMinutes > 0) return unit(difference.inMinutes, 'minute');
    return 'Just now';
  }

  String _buildImmersiveSubtitle() {
    final workplace = _cachedWorkplaceInfo?.trim() ?? '';
    if (workplace.isNotEmpty) return workplace;
    return _formatTimestamp(widget.post.publishedAt);
  }

  String _buildAuthorHandle() {
    final compactName = widget.post.author.fullName.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]+'),
      '',
    );
    if (compactName.isNotEmpty) {
      return '@$compactName';
    }
    final firstName = widget.post.author.firstName.trim().toLowerCase();
    if (firstName.isNotEmpty) {
      return '@$firstName';
    }
    return '@user';
  }

  String _formatCompactMetric(int value) {
    if (value >= 1000000) {
      final shortened = value / 1000000;
      return '${shortened.toStringAsFixed(shortened >= 10 ? 0 : 1)}M';
    }
    if (value >= 1000) {
      final shortened = value / 1000;
      return '${shortened.toStringAsFixed(shortened >= 10 ? 0 : 1)}K';
    }
    return '$value';
  }

  int _resolveInitialReactionCount() {
    final totals = <int>[
      widget.post.reactionCount,
      widget.post.totalPostReactions,
      widget.post.reactions.fold<int>(0, (sum, item) => sum + item.count),
    ];

    var maxValue = 0;
    for (final value in totals) {
      if (value > maxValue) maxValue = value;
    }
    return maxValue;
  }

  int _parseSummaryCount(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  int _extractReactionTotalFromSummary(dynamic data) {
    final fallback =
        widget.post.totalPostReactions > 0
            ? widget.post.totalPostReactions
            : widget.post.reactionCount;

    if (data == null) return fallback;

    if (data is List) {
      return data.fold<int>(
        0,
        (sum, item) =>
            sum +
            _parseSummaryCount(
              item is Map<String, dynamic>
                  ? (item['count'] ??
                      item['reactionCount'] ??
                      item['reaction_count'])
                  : 0,
            ),
      );
    }

    if (data is Map<String, dynamic>) {
      final direct =
          data['totalReactions'] ??
          data['totalReactionCount'] ??
          data['reactionCount'] ??
          data['count'];
      if (direct != null) {
        return _parseSummaryCount(direct);
      }

      final reactions = data['reactions'];
      if (reactions is List) {
        return reactions.fold<int>(
          0,
          (sum, item) =>
              sum +
              _parseSummaryCount(
                item is Map<String, dynamic>
                    ? (item['count'] ??
                        item['reactionCount'] ??
                        item['reaction_count'])
                    : 0,
              ),
        );
      }
    }

    return fallback;
  }

  bool _isOwnPost(BuildContext context) {
    final currentUserId =
        Provider.of<UserProvider>(context, listen: false).user.id;
    return widget.post.author.id == currentUserId;
  }

  String _resolveProfilePicFileId(BuildContext context) {
    if (!_isOwnPost(context)) return widget.post.author.profile.profilePic;

    return context.select<UserProvider, String>(
      (provider) =>
          provider.user.profile?.profilePic ??
          widget.post.author.profile.profilePic,
    );
  }

  Future<void> _openAuthorProfile(BuildContext context) async {
    if (_isNavigating) {
      return;
    }

    if (!_canViewOwnProfile && _isOwnPost(context)) {
      _showCapabilityMessage(
        'Your account does not currently allow viewing your own profile.',
      );
      return;
    }

    if (!_canViewOtherProfiles && !_isOwnPost(context)) {
      _showCapabilityMessage(
        'Your account does not currently allow viewing other profiles.',
      );
      return;
    }

    if (!_hasProfileViewVerification(context) &&
        !widget.allowUnverifiedProfileNavigation) {
      _showCapabilityMessage(
        'Please verify your account to view other profiles.',
      );
      return;
    }

    setState(() {
      _isNavigating = true;
    });

    widget.onNavigationStart?.call();

    try {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder:
              (_) => MultiRepositoryProvider(
                providers: [
                  RepositoryProvider<PostRepository>(
                    create: (_) => PostRepository(apiClient: ApiClient.shared()),
                  ),
                  BlocProvider(
                    create:
                        (_) => ConnectionsBloc(
                          apiClient: ApiClient.shared(),
                          profileRepository: _profileRepository,
                        ),
                  ),
                ],
                child: UserProfileViewPage(
                  userId: widget.post.author.id,
                  userLevel: widget.post.author.userLevel,
                ),
              ),
        ),
      );
    } catch (_) {
      // Non-blocking: keep feed scroll state even if navigation fails.
    } finally {
      if (mounted) {
        setState(() {
          _isNavigating = false;
        });
      }
      widget.onNavigationEnd?.call();
    }
  }

  Future<void> _openPostDetailsFromSeeMore(BuildContext context) async {
    if (!widget.openPostDetailsOnSeeMore || _isNavigating) {
      return;
    }
    if (widget.post.id.trim().isEmpty) {
      return;
    }

    setState(() {
      _isNavigating = true;
    });
    widget.onNavigationStart?.call();

    try {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder:
              (_) => PostDetailPage(
                postId: widget.post.id,
                isVerified: widget.isVerified,
                showReportedIndicator: widget.showReportedIndicator,
                onPostReported: () {
                  if (mounted) {
                    setState(() {});
                  }
                },
              ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isNavigating = false;
        });
      }
      widget.onNavigationEnd?.call();
    }
  }

  Future<void> _onCommentPressed() async {
    if (!_canCommentOnPost) {
      _showCommentUnavailableMessage();
      return;
    }

    await CommentsBottomSheet.show(
      context,
      widget.post.id,
      isVerified: widget.isVerified,
      allowNewComments: _canCommentOnPost,
      disabledMessage:
          widget.post.isLocked
              ? 'This post is locked.'
              : 'Comments are turned off for this post.',
      showReportedIndicator: widget.showReportedIndicator,
    );
  }

  Widget _buildHeader(BuildContext context) {
    final profilePicFileId = _resolveProfilePicFileId(context);
    final hasGroupHeader = _groupHeaderLabel != null;

    return Padding(
      padding: const EdgeInsets.all(12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (hasGroupHeader)
                GestureDetector(
                  onTap: () => _openGroupDetail(context),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: () {
                              final coverUrl = widget.post.group?.coverPhotoUrl;
                              if (coverUrl != null && coverUrl.isNotEmpty) {
                                return AppImage(
                                  containerName: 'user',
                                  fileId: coverUrl,
                                  width: 44,
                                  height: 44,
                                  fadeInDuration: Duration.zero,
                                  fadeOutDuration: Duration.zero,
                                  fit: BoxFit.cover,
                                  borderRadius: 0,
                                );
                              }
                              return Container(
                                color: AppColors.getPrimary(
                                  context,
                                ).withValues(alpha: 0.15),
                                child: Icon(
                                  Icons.groups_2_outlined,
                                  size: 22,
                                  color: AppColors.getPrimary(context),
                                ),
                              );
                            }(),
                          ),
                        ),
                        Positioned(
                          bottom: -4,
                          left: -4,
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.getBackground(context),
                                width: 2,
                              ),
                            ),
                            child: CircularProfilePicture(
                              imageUrl: profilePicFileId,
                              radius: 10,
                              useAppImage: true,
                              containerName: 'user',
                              userLevel: widget.post.author.userLevel,
                              backgroundColor: AppColors.getSurface(context),
                              iconColor: AppColors.getTextSecondary(context),
                              fallbackChild: Text(
                                widget.post.author.firstName.isNotEmpty
                                    ? widget.post.author.firstName[0]
                                        .toUpperCase()
                                    : '?',
                                style: TextStyle(
                                  color: AppColors.getTextSecondary(context),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                CircularProfilePicture(
                  imageUrl: profilePicFileId,
                  radius: 20,
                  useAppImage: true,
                  containerName: 'user',
                  userLevel: widget.post.author.userLevel,
                  backgroundColor: AppColors.getSurface(context),
                  iconColor: AppColors.getTextSecondary(context),
                  fallbackChild: Text(
                    widget.post.author.firstName.isNotEmpty
                        ? widget.post.author.firstName[0].toUpperCase()
                        : '?',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(context),
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_groupHeaderLabel != null) ...[
                      GestureDetector(
                        onTap: () => _openGroupDetail(context),
                        child: Text(
                          _groupHeaderLabel!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.getTextPrimary(context),
                          ),
                        ),
                      ),
                      const SizedBox(height: 1),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _openAuthorProfile(context),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: PostAuthorName(
                                    authorId: widget.post.author.id,
                                    hasBadge:
                                        widget.post.author.profile.hasBadge,
                                    name: AccountDisplayName(
                                      realName: widget.post.author.fullName,
                                      nickname:
                                          widget.post.author.profile.userName,
                                      useNickname:
                                          widget
                                              .post
                                              .author
                                              .profile
                                              .useNickname,
                                      authorId: widget.post.author.id,
                                      style: TextStyle(
                                        fontWeight:
                                            _groupHeaderLabel != null
                                                ? FontWeight.w400
                                                : FontWeight.w600,
                                        fontSize:
                                            _groupHeaderLabel != null ? 13 : 15,
                                        color:
                                            _groupHeaderLabel != null
                                                ? AppColors.getTextSecondary(
                                                  context,
                                                )
                                                : AppColors.getTextPrimary(
                                                  context,
                                                ),
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Image.asset(
                                  'assets/images/shield.png',
                                  width: 16,
                                  height: 16,
                                ),
                                if (widget.post.groupId != null &&
                                    widget.post.authorCommunityRole != null &&
                                    widget.post.authorCommunityRole !=
                                        'member') ...[
                                  const SizedBox(width: 4),
                                  _buildAuthorRoleBadge(
                                    context,
                                    widget.post.authorCommunityRole!,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    _buildWorkplaceInfo(),
                    if (_shouldShowReportedIndicator) ...[
                      const SizedBox(height: 6),
                      _buildReportedBadge(context),
                    ],
                    if (_shouldShowHiddenIndicator) ...[
                      const SizedBox(height: 6),
                      _buildHiddenCommunityBadge(context),
                    ],
                    if (_shouldShowCommentsDisabledIndicator) ...[
                      const SizedBox(height: 6),
                      _buildCommentsDisabledBadge(context),
                    ],
                    if (_shouldShowLockedIndicator) ...[
                      const SizedBox(height: 6),
                      _buildLockedBadge(context),
                    ],
                    if (_isPinned) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            Icons.push_pin_rounded,
                            size: 13,
                            color: AppColors.getPrimary(context),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Pinned post',
                            style: TextStyle(
                              color: AppColors.getPrimary(context),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      _formatTimestamp(widget.post.publishedAt),
                      style: TextStyle(
                        color: AppColors.getTextHint(context),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.showInteractions && _shouldShowPostOptions(context))
                IconButton(
                  icon: const Icon(Icons.more_horiz),
                  onPressed: () {
                    _showPostOptions(context);
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildReportedBadge(
    BuildContext context, {
    Color? borderColor,
    Color? backgroundColor,
  }) {
    const labelColor = Color.fromRGBO(255, 233, 233, 0.95);
    final border = borderColor ?? const Color.fromRGBO(255, 77, 79, 0.7);
    final fill = backgroundColor ?? const Color.fromRGBO(255, 77, 79, 0.18);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.flag_outlined, size: 12, color: labelColor),
          SizedBox(width: 4),
          Text(
            'Reported',
            style: TextStyle(
              color: labelColor,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final urls = _cachedUrls ?? [];
    final bool hasUrls = urls.isNotEmpty;
    final previewUrls = _filterPreviewUrls(urls);
    final hasPreviewUrls = previewUrls.isNotEmpty;
    final isHashtagLinkOnlyPost = hasUrls && !hasPreviewUrls;
    final displayContent = _getDisplayContent();
    final isUrlOnlyContent = _isUrlOnlyContent();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          // Use LayoutBuilder to get accurate layout constraints for text overflow detection
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Calculate text overflow using actual layout constraints
              final shouldShowSeeMore = _calculateShouldShowSeeMore(
                displayContent: displayContent,
                originalContent: widget.post.content,
                maxWidth: constraints.maxWidth,
                context: context,
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Show content without URLs in both expanded and collapsed states
                  // Use ClickableMentionText to render mentions as tappable links
                  if (displayContent.isNotEmpty)
                    ClickableMentionText(
                      content: displayContent,
                      mentionedUsers: widget.post.mentionedUsers,
                      tags: widget.post.tags,
                      onTagTap: _onTagTapped,
                      isVerified: widget.isVerified,
                      allowUnverifiedProfileNavigation:
                          widget.allowUnverifiedProfileNavigation,
                      maxLines: _isExpanded ? null : 7,
                      overflow:
                          _isExpanded
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16),
                      onNavigationStart: widget.onNavigationStart,
                      onNavigationEnd: widget.onNavigationEnd,
                    ),
                  // Show web preview cards for URLs in both states
                  if (hasPreviewUrls) ...[
                    const SizedBox(height: 8),
                    if (isUrlOnlyContent)
                      ...previewUrls.map(
                        (url) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _WebPreviewCardWithDirectLink(
                            url: url,
                            showMiniWebView: true,
                          ),
                        ),
                      )
                    else if (!_isExpanded)
                      // When collapsed, show only the first URL with expand functionality
                      WebPreviewCard(
                        url: previewUrls.first,
                        onTap: () => setState(() => _isExpanded = true),
                      )
                    else
                      // When expanded, show all URLs with direct link functionality
                      ...previewUrls.map(
                        (url) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _WebPreviewCardWithDirectLink(url: url),
                        ),
                      ),
                  ],
                  // Show "see more/see less" button if content would overflow
                  if (shouldShowSeeMore &&
                      !isUrlOnlyContent &&
                      !widget.showFullContentByDefault)
                    GestureDetector(
                      onTap: () => _openPostDetailsFromSeeMore(context),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'See more',
                          style: TextStyle(
                            color: AppColors.getPrimary(context),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        if (widget.post.tags.isNotEmpty && !isHashtagLinkOnlyPost)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: _buildTags(),
          ),
      ],
    );
  }

  String _getDisplayContent() {
    final urls = _cachedUrls ?? [];
    if (_cachedDisplayContent == null) {
      _cachedDisplayContent = widget.post.content;
      if (urls.isNotEmpty) {
        _cachedDisplayContent =
            urls
                .fold(
                  widget.post.content,
                  (content, url) => content.replaceAll(url, ''),
                )
                .trim();
      }
    }
    return _cachedDisplayContent ?? '';
  }

  bool _isUrlOnlyContent() {
    final urls = _cachedUrls ?? [];
    if (urls.isEmpty) {
      return false;
    }

    final contentWithoutUrls =
        urls
            .fold(
              widget.post.content,
              (content, url) => content.replaceAll(url, ''),
            )
            .trim();

    return contentWithoutUrls.isEmpty;
  }

  /// Calculates whether the "See More" button should be displayed.
  /// Uses TextPainter with actual layout constraints for accurate overflow detection.
  bool _calculateImmersiveShouldShowSeeMore({
    required String content,
    required double maxWidth,
    required BuildContext context,
    int maxLines = 5,
  }) {
    if (content.isEmpty) {
      return false;
    }

    if (maxWidth <= 0 || maxWidth.isInfinite) {
      return content.length > 350;
    }

    final defaultTextStyle = DefaultTextStyle.of(context).style;
    final textStyle = defaultTextStyle.merge(
      const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, height: 1.25),
    );
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);

    // The answer depends only on these inputs, and a card is built again for
    // reasons that change none of them (a reaction, a count, a parent
    // rebuild); laying the text out each time is the costly part.
    final memoKey = (
      content,
      maxWidth,
      maxLines,
      textStyle,
      textDirection.index,
      textScaler,
    );
    final memoized = _seeMoreMemo[memoKey];
    if (memoized != null) return memoized;

    final textPainter = TextPainter(
      text: TextSpan(text: content, style: textStyle),
      maxLines: maxLines,
      textDirection: textDirection,
      textAlign: TextAlign.left,
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);

    final result = textPainter.didExceedMaxLines;
    textPainter.dispose();
    if (_seeMoreMemo.length >= _seeMoreMemoLimit) _seeMoreMemo.clear();
    _seeMoreMemo[memoKey] = result;
    return result;
  }

  static const int _seeMoreMemoLimit = 8;
  final Map<(String, double, int, TextStyle, int, TextScaler), bool>
  _seeMoreMemo = {};

  /// Calculates whether the "See More" button should be displayed.
  /// Uses TextPainter with actual layout constraints for accurate overflow detection.
  bool _calculateShouldShowSeeMore({
    required String displayContent,
    required String originalContent,
    required double maxWidth,
    required BuildContext context,
  }) {
    // Defensive check: ensure we have valid width to measure against
    if (maxWidth <= 0 || maxWidth.isInfinite) {
      // Fallback: show "See More" for content over a reasonable character threshold
      // This handles edge cases where layout constraints aren't available yet
      return originalContent.length > 500 || displayContent.length > 500;
    }

    // IMPORTANT: Must use the exact same style as the Text widget (fontSize: 16)
    // Merge with default text style to inherit font family and other properties
    final defaultTextStyle = DefaultTextStyle.of(context).style;
    final textStyle = defaultTextStyle.merge(const TextStyle(fontSize: 16));
    final textDirection = Directionality.of(context);
    // Get text scaler from MediaQuery to match actual text rendering
    final textScaler = MediaQuery.textScalerOf(context);

    // Check if original content would overflow
    final originalSpan = TextSpan(text: originalContent, style: textStyle);
    final originalTp = TextPainter(
      text: originalSpan,
      maxLines: 7,
      textDirection: textDirection,
      textAlign: TextAlign.left,
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);

    final isOriginalOverflowing = originalTp.didExceedMaxLines;

    // Check if display content would overflow
    final displaySpan = TextSpan(text: displayContent, style: textStyle);
    final displayTp = TextPainter(
      text: displaySpan,
      maxLines: 7,
      textDirection: textDirection,
      textAlign: TextAlign.left,
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);

    final isDisplayOverflowing = displayTp.didExceedMaxLines;
    originalTp.dispose();
    displayTp.dispose();

    return isOriginalOverflowing || isDisplayOverflowing;
  }

  String _formatTimestamp(DateTime timestamp) {
    final now = DateTime.now();
    final difference = now.difference(timestamp);
    if (difference.inDays > 7) {
      return _longDateFmt.format(timestamp);
    } else if (difference.inDays > 0) {
      return '${difference.inDays}d ago';
    } else if (difference.inHours > 0) {
      return '${difference.inHours}h ago';
    } else if (difference.inMinutes > 0) {
      return '${difference.inMinutes}m ago';
    } else {
      return 'Just now';
    }
  }

  List<String> _extractUrls(String text) {
    final urlRegExp = RegExp(
      r'(https?:\/\/(?:www\.|(?!www))[a-zA-Z0-9][a-zA-Z0-9-]+[a-zA-Z0-9]\.[^\s]{2,}|www\.[a-zA-Z0-9][a-zA-Z0-9-]+[a-zA-Z0-9]\.[^\s]{2,}|https?:\/\/(?:www\.|(?!www))[a-zA-Z0-9]+\.[^\s]{2,}|www\.[a-zA-Z0-9]+\.[^\s]{2,})',
      caseSensitive: false,
    );
    return urlRegExp
        .allMatches(text)
        .map((match) => _sanitizeExtractedUrl(match.group(0)!))
        .where((url) => url.isNotEmpty)
        .toList();
  }

  List<String> _cachePostUrls() {
    return _extractUrls(widget.post.content);
  }

  List<String> _filterPreviewUrls(List<String> urls) {
    return urls
        .where((url) => !_isHashtagFeedLink(url))
        .toList(growable: false);
  }

  String _buildHashtagFallbackContent() {
    if (widget.post.tags.isEmpty) {
      return '';
    }

    return widget.post.tags
        .where((tag) => tag.trim().isNotEmpty)
        .map((tag) {
          final trimmed = tag.trim();
          return trimmed.startsWith('#') ? trimmed : '#$trimmed';
        })
        .join('  ');
  }

  bool _isHashtagFeedLink(String rawUrl) {
    final normalized = rawUrl.trim().toLowerCase();
    if (normalized.isEmpty) {
      return false;
    }

    return normalized.contains('/v1/post/posts') &&
        normalized.contains('hashtag=');
  }

  String _sanitizeExtractedUrl(String rawUrl) {
    var sanitized = rawUrl.trim();
    const leadingChars = "([{\"'`<";
    const trailingChars = ")]}\"'`>,.;!?";

    while (sanitized.isNotEmpty && leadingChars.contains(sanitized[0])) {
      sanitized = sanitized.substring(1);
    }
    while (sanitized.isNotEmpty &&
        trailingChars.contains(sanitized[sanitized.length - 1])) {
      sanitized = sanitized.substring(0, sanitized.length - 1);
    }

    return sanitized;
  }

  Widget _buildReactionsBar() {
    return FutureBuilder<dynamic>(
      future: _reactionSummaryFuture,
      builder: (context, snapshot) {
        int totalReactions = 0;
        if (snapshot.connectionState == ConnectionState.waiting) {
          // Show loading shimmer or placeholder
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: AppColors.getCardSurface(context),
            child: Row(
              children: [
                const Spacer(),
                SizedBox(
                  width: 60,
                  height: 14,
                  child: Container(color: AppColors.getSurface(context)),
                ),
              ],
            ),
          );
        }
        if (snapshot.hasData && snapshot.data != null) {
          final data = snapshot.data!;

          List reactionsList = [];
          if (data is List) {
            reactionsList = data;
          } else if (data is Map<String, dynamic> &&
              data.containsKey('reactions')) {
            final reactions = data['reactions'];
            if (reactions is List) {
              reactionsList = reactions;
            }
          }
          totalReactions = reactionsList.fold<int>(
            0,
            (sum, r) => sum + ((r['count'] ?? 0) as int),
          );
        }
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: AppColors.getCardSurface(context),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4.0),
                child: Row(
                  children: [
                    const Spacer(),
                    GestureDetector(
                      onTap: () {
                        if (totalReactions == 0) return;
                        // Handle tap event on the text
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder:
                                (context) => ReactionSummary.fromParams(
                                  type: 'post',
                                  id: widget.post.id,
                                ),
                          ),
                        );
                      },
                      child: Text(
                        '$totalReactions reactions',
                        style: TextStyle(
                          color: AppColors.getTextSecondary(context),
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildImage(BuildContext context) {
    if (widget.post.images.isEmpty) {
      return const SizedBox.shrink();
    }

    final hasTopRightOptionsMenu = _shouldShowPostOptions(context);

    // Use uniform media container for consistent sizing
    return UniformMediaContainer(
      imageFileIds: widget.post.images,
      feedVideoItems: widget.feedVideoItems,
      hydrateVideoFeedWithGlobalPosts: widget.hydrateVideoFeedWithGlobalPosts,
      preferFullscreenImageViewer: widget.preferFullscreenImageViewer,
      containerName: 'user',
      content: widget.post.content,
      enableFullscreenView: true,
      postId: widget.post.id,
      groupId: widget.post.groupId,
      initialReactionId: _shownReaction,
      initialReactionCount: _resolveInitialReactionCount(),
      initialCommentCount: _commentCount,
      initialShareCount: widget.post.shareCount,
      initialViewCount: widget.post.viewCount,
      isVerifiedUser: widget.isVerified,
      authorId: widget.post.author.id,
      authorName: widget.post.author.fullName,
      authorUsername: widget.post.author.profile.userName,
      authorUseNickname: widget.post.author.profile.useNickname,
      authorProfilePicFileId: widget.post.author.profile.profilePic,
      authorUserLevel: widget.post.author.userLevel,
      hasTopRightOptionsMenu: hasTopRightOptionsMenu,
    );
  }

  Widget _buildActionsBar(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
      color: AppColors.getCardSurface(context),
      child: Row(
        children: [
          // React button
          if (widget.isVerified)
            BlocListener<ReactionBloc, ReactionState>(
              listenWhen: (previous, current) {
                // Listen for new reaction states related to this post
                if (current is NewReactionToggledState) {
                  return current.contentId == widget.post.id;
                } else if (current is NewReactionToggleErrorState) {
                  return current.contentId == widget.post.id;
                }
                // Keep existing legacy listeners for backward compatibility
                else if (current is ReactionSubmittedState) {
                  return current.postId == widget.post.id;
                } else if (current is ReactionDeletedState) {
                  return current.postId == widget.post.id;
                }
                return false;
              },
              listener: (context, state) {
                if (state is NewReactionToggledState &&
                    state.contentId == widget.post.id) {
                  // Handle new reaction toggle success
                  // Optionally update the current reaction based on the result
                  final toggled = state.viewerReaction;
                  if (toggled != null) {
                    setState(() {
                      _setReaction(toggled.id);
                    });
                  }
                  // Refetch the reaction summary to update the count
                  setState(() {
                    _refreshReactionSummaryFutures();
                  });
                  // Refetch the user's reaction as well
                  _fetchUserReaction();
                } else if (state is NewReactionToggleErrorState &&
                    state.contentId == widget.post.id) {
                  // Handle new reaction toggle error
                  // Optionally show an error message
                  context
                      .findAncestorStateOfType<ScaffoldMessengerState>()!
                      .showSnackBar(
                        SnackBar(
                          content: Text(state.message),
                          backgroundColor: AppColors.errorColor(context),
                        ),
                      );
                }
                // Legacy state handling
                else if (state is ReactionSubmittedState &&
                    state.postId == widget.post.id) {
                  setState(() {
                    _setReaction(state.reactionId);
                    _refreshReactionSummaryFutures();
                  });
                  _fetchUserReaction();
                } else if (state is ReactionDeletedState &&
                    state.postId == widget.post.id) {
                  setState(() {
                    _setReaction(null);
                    _refreshReactionSummaryFutures();
                  });
                  _fetchUserReaction();
                }
              },
              child: NewAnimatedReactionButton(
                contentId: widget.post.id,
                contentType: 'post',
                currentReactionId: _currentReaction,
                centerPopup: true,
                canSelectReaction: (_, _) => _canReactOnPost,
                onReactionSelected: (contentId, reactionId) {
                  if (!_canReactOnPost) {
                    _showCapabilityMessage(
                      widget.post.isLocked
                          ? 'This post is locked.'
                          : 'Your account does not currently allow comments or reactions.',
                    );
                    return;
                  }

                  String? reactionIdToSend = reactionId;
                  if (reactionId == null || reactionId.isEmpty) {
                    // Remove reaction: use the current reaction as the one to remove
                    reactionIdToSend = _currentReaction;
                    if (reactionIdToSend == null || reactionIdToSend.isEmpty) {
                      return;
                    }
                    _currentReaction = null;
                  } else {
                    // Add/change reaction
                    _currentReaction = reactionId;
                  }
                  if (reactionIdToSend != null && reactionIdToSend.isNotEmpty) {
                    context.read<ReactionBloc>().add(
                      NewToggleReactionEvent(
                        contentType: 'post',
                        contentId: contentId,
                        reactionId: reactionIdToSend,
                      ),
                    );
                  }
                },
                label: 'React',
              ),
            ),
          if (widget.isVerified) const SizedBox(width: 8),
          // Comment button
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.getDivider(context)),
              borderRadius: BorderRadius.circular(20),
            ),
            child: TextButton.icon(
              onPressed: _handleCommentTap,
              icon: Icon(
                Icons.chat_bubble_outline_rounded,
                color: AppColors.getTextSecondary(context),
                size: 16,
              ),
              label: Text(
                '$_commentCount',
                style: TextStyle(
                  color: AppColors.getTextSecondary(context),
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                ),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  vertical: 6,
                  horizontal: 12,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                alignment: Alignment.centerLeft,
              ),
            ),
          ),
          if (widget.isVerified) const SizedBox(width: 8),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.getDivider(context)),
              borderRadius: BorderRadius.circular(20),
            ),
            child: TextButton.icon(
              onPressed: () {},
              icon: Icon(
                Icons.visibility_outlined,
                color: AppColors.getTextSecondary(context),
                size: 16,
              ),
              label: Text(
                '$_viewCount',
                style: TextStyle(
                  color: AppColors.getTextSecondary(context),
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                ),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  vertical: 6,
                  horizontal: 12,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                alignment: Alignment.centerLeft,
              ),
            ),
          ),
          if (widget.isVerified) const SizedBox(width: 8),
          // Share button
          if (widget.isVerified)
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.getDivider(context)),
                borderRadius: BorderRadius.circular(20),
              ),
              child: TextButton.icon(
                onPressed: _handleShareTap,
                icon: Icon(
                  Icons.send_outlined,
                  color: AppColors.getTextSecondary(context),
                  size: 16,
                ),
                label: Text(
                  '${widget.post.shareCount}',
                  style: TextStyle(
                    color: AppColors.getTextSecondary(context),
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 12,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  alignment: Alignment.centerLeft,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _toggleSavedPost(BuildContext context) async {
    if (_isSaveRequestInFlight) {
      return;
    }

    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final postId = widget.post.id;
    // The page that owns the list of cards (the Saved posts page) outlives
    // the card, which can scroll away before the server answers.
    final onSavedStateChanged = widget.onPostSavedStateChanged;
    final nextSavedState = !_isSaved;
    // What the post had stored before the tap (null: nothing), for a failure.
    final savedBefore = PostCardOverrides.isSaved(postId);
    // The session of the tap: what comes after the await is not written for
    // the next account if the session ended meanwhile.
    final generation = PostCardOverrides.generation;

    setState(() {
      _isSaveRequestInFlight = true;
      PostCardOverrides.setSaved(postId, nextSavedState);
    });

    try {
      final repository = PostRepository(apiClient: ApiClient.shared());
      final saveState =
          nextSavedState
              ? await repository.savePost(widget.post.id)
              : await repository.unsavePost(widget.post.id);

      // Written before the mounted check: the card may have scrolled away while
      // the request ran, and its next mount must show the outcome.
      PostCardOverrides.setSaved(
        postId,
        saveState.isSaved,
        generation: generation,
      );
      // Told before the mounted check, for the same reason: the page must drop
      // a post the card is no longer there to report.
      onSavedStateChanged?.call(postId, saveState.isSaved);
      if (!mounted) {
        return;
      }

      setState(() {
        _isSaveRequestInFlight = false;
      });

      PushNotificationBanner.show(
        messenger: scaffoldMessenger,
        message:
            saveState.isSaved ? 'Post saved' : 'Post removed from saved posts',
        position: PushNotificationBannerPosition.bottom,
      );
    } catch (_) {
      // Back to what was stored before the tap, nothing included: another
      // screen's value is not lost, and a value of the post model is not
      // written down as if the user had set it.
      PostCardOverrides.setSaved(postId, savedBefore, generation: generation);
      if (!mounted) {
        return;
      }

      setState(() {
        _isSaveRequestInFlight = false;
      });

      PushNotificationBanner.show(
        messenger: scaffoldMessenger,
        message: 'Unable to update saved post',
        position: PushNotificationBannerPosition.bottom,
      );
    }
  }

  Future<void> _blockAuthor() async {
    if (!_canReportAndBlock) {
      _showCapabilityMessage(
        'Your account does not currently allow blocking or reporting.',
      );
      return;
    }

    // No navigation: on success the store collapses this card and every other
    // card by the same author (ticket 2170).
    await showBlockUserFlow(
      context,
      userId: widget.post.author.id,
      displayName: widget.post.author.fullName,
    );
  }

  Future<void> _reportPost() async {
    if (!_canReportAndBlock) {
      _showCapabilityMessage(
        'Your account does not currently allow blocking or reporting.',
      );
      return;
    }

    if (!mounted) {
      return;
    }

    final safeContext = context;
    final reason = await showReportBottomSheet(
      safeContext,
      title: 'Report Post',
      description:
          'Reports are confidential. If you believe this post violates our guidelines, let us know.',
      submitLabel: 'Report',
    );

    if (!mounted || reason == null) {
      return;
    }

    final reportingUserId =
        Provider.of<UserProvider>(context, listen: false).user.id?.trim() ?? '';
    final reportedPostId = widget.post.id;
    final repository =
        widget.postRepository ?? PostRepository(apiClient: ApiClient.shared());

    await runReportSubmissionFlow(
      context,
      contentType: 'Post',
      submit: () => repository.reportPost(reportedPostId, reason: reason),
      onSuccess: () {
        ReportedContentVisibilityService.instance.hidePost(
          reportingUserId,
          reportedPostId,
        );
        if (mounted) {
          setState(() {});
        }
      },
    );
  }

  Future<void> _togglePinnedPost(BuildContext context) async {
    if (_isPinRequestInFlight) {
      return;
    }

    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final postId = widget.post.id;
    final nextPinnedState = !_isPinned;
    final pinnedBefore = PostCardOverrides.isPinned(postId);
    final generation = PostCardOverrides.generation;

    setState(() {
      _isPinRequestInFlight = true;
      PostCardOverrides.setPinned(postId, nextPinnedState);
    });

    try {
      final repository = PostRepository(apiClient: ApiClient.shared());
      final pinState =
          nextPinnedState
              ? await repository.pinPost(widget.post.id)
              : await repository.unpinPost(widget.post.id);

      // Written before the mounted check, as in _toggleSavedPost.
      PostCardOverrides.setPinned(
        postId,
        pinState.isPinned,
        generation: generation,
      );
      if (!mounted) {
        return;
      }

      setState(() {
        _isPinRequestInFlight = false;
      });

      PushNotificationBanner.show(
        messenger: scaffoldMessenger,
        message: pinState.isPinned ? 'Post pinned' : 'Post unpinned',
        position: PushNotificationBannerPosition.bottom,
      );
    } catch (_) {
      PostCardOverrides.setPinned(postId, pinnedBefore, generation: generation);
      if (!mounted) {
        return;
      }

      setState(() {
        _isPinRequestInFlight = false;
      });

      PushNotificationBanner.show(
        messenger: scaffoldMessenger,
        message: 'Unable to update pinned post',
        position: PushNotificationBannerPosition.bottom,
      );
    }
  }

  void _trackShareEvent({required String shareType, String? source}) {
    final repository = PostRepository(apiClient: ApiClient.shared());
    repository
        .trackShareEvent(widget.post.id, shareType: shareType, source: source)
        .catchError((_) {});
  }

  Future<void> _copyPostLink(BuildContext context) async {
    final postUrl = 'https://veryfyd.com/posts/${widget.post.id}';
    await Clipboard.setData(ClipboardData(text: postUrl));
    _trackShareEvent(shareType: 'copy_link', source: 'post_card');

    if (!context.mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'Link copied to clipboard',
          style: TextStyle(color: AppColors.snackBarTextOnYellow),
        ),
        backgroundColor: AppColors.getPrimary(context),
      ),
    );
  }

  Future<void> _showShareAnalyticsSheet(BuildContext context) async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        final repository = PostRepository(apiClient: ApiClient.shared());
        return FutureBuilder<PostShareAnalytics>(
          future: repository.getShareAnalytics(widget.post.id),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }

            if (!snapshot.hasData) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Unable to load share analytics right now.',
                  style: TextStyle(
                    color: AppColors.getTextPrimary(sheetContext),
                  ),
                ),
              );
            }

            final analytics = snapshot.data!;
            final rows = <MapEntry<String, int>>[
              MapEntry('Total share actions', analytics.totalShareActions),
              MapEntry('Feed reposts', analytics.feedReposts),
              MapEntry('Copy link', analytics.copyLinks),
              MapEntry('Direct messages', analytics.directMessages),
              MapEntry('Group shares', analytics.groupShares),
              MapEntry('External shares', analytics.externalShares),
              MapEntry('Unique sharers', analytics.uniqueSharers),
            ];

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Share analytics',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.getTextPrimary(sheetContext),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      analytics.lastSharedAt != null
                          ? 'Last shared ${_shortDateTimeFmt.format(analytics.lastSharedAt!.toLocal())}'
                          : 'No recent share activity',
                      style: TextStyle(
                        color: AppColors.getTextSecondary(sheetContext),
                      ),
                    ),
                    const SizedBox(height: 18),
                    ...rows.map(
                      (entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry.key,
                                style: TextStyle(
                                  color: AppColors.getTextSecondary(
                                    sheetContext,
                                  ),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            Text(
                              '${entry.value}',
                              style: TextStyle(
                                color: AppColors.getTextPrimary(sheetContext),
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showPostOptions(BuildContext context) {
    final currentUserId =
        Provider.of<UserProvider>(context, listen: false).user.id;
    final isOwnPost = widget.post.author.id == currentUserId;
    final canModeratePost = widget.canModerateCommunityPost;
    final canUseCommunityVisibility =
        canModeratePost && widget.onCommunityPostVisibilityChanged != null;
    final canUseCommunityComments =
        canModeratePost && widget.onCommunityPostCommentsChanged != null;
    final canUseCommunityPin =
        canModeratePost && widget.onCommunityPostPinnedChanged != null;
    final canUseCommunityLock =
        canModeratePost && widget.onCommunityPostLockedChanged != null;
    final canUseCommunityDelete =
        canModeratePost && widget.onCommunityPostDeleted != null;
    final isHiddenInCommunity = widget.post.isHiddenInCommunity;
    final commentsEnabled = widget.post.commentsEnabled;
    final isLocked = widget.post.isLocked;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext context) {
        return SafeArea(
          child: LayoutBuilder(
            builder: (context, _) {
              final maxHeight = MediaQuery.sizeOf(context).height * 0.82;
              return ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isOwnPost) ...[
                          if (!canUseCommunityPin)
                            ListTile(
                              leading: Icon(
                                _isPinned
                                    ? Icons.push_pin_rounded
                                    : Icons.push_pin_outlined,
                                color: AppColors.getTextPrimary(context),
                              ),
                              title: Text(
                                _isPinned ? 'Unpin Post' : 'Pin Post',
                                style: TextStyle(
                                  color: AppColors.getTextPrimary(context),
                                ),
                              ),
                              subtitle: Text(
                                _isPinned
                                    ? 'Remove this from profile highlights'
                                    : 'Show this in profile highlights',
                                style: TextStyle(
                                  color: AppColors.getTextSecondary(context),
                                ),
                              ),
                              onTap: () {
                                Navigator.pop(context);
                                _togglePinnedPost(context);
                              },
                            ),
                          ListTile(
                            leading: Icon(
                              Icons.insights_outlined,
                              color: AppColors.getTextPrimary(context),
                            ),
                            title: Text(
                              'Share Analytics',
                              style: TextStyle(
                                color: AppColors.getTextPrimary(context),
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              _showShareAnalyticsSheet(context);
                            },
                          ),
                          ListTile(
                            leading: Icon(
                              Icons.edit_outlined,
                              color: AppColors.getTextPrimary(context),
                            ),
                            title: Text(
                              'Edit Post',
                              style: TextStyle(
                                color: AppColors.getTextPrimary(context),
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              _navigateToEditPost(context);
                            },
                          ),
                          ListTile(
                            leading: Icon(
                              Icons.delete_outline,
                              color: AppColors.errorColor(context),
                            ),
                            title: Text(
                              'Delete Post',
                              style: TextStyle(
                                color: AppColors.errorColor(context),
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              _showDeleteConfirmation(context);
                            },
                          ),
                        ],
                        if (canUseCommunityVisibility)
                          ListTile(
                            leading: Icon(
                              isHiddenInCommunity
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              color: AppColors.getTextPrimary(context),
                            ),
                            title: Text(
                              isHiddenInCommunity
                                  ? 'Show in Community'
                                  : 'Hide from Community',
                              style: TextStyle(
                                color: AppColors.getTextPrimary(context),
                              ),
                            ),
                            subtitle: Text(
                              isHiddenInCommunity
                                  ? 'Make this post visible to community members again.'
                                  : 'Remove this post from the community feed.',
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                            onTap: () async {
                              Navigator.pop(context);
                              await widget.onCommunityPostVisibilityChanged!(
                                widget.post,
                                !isHiddenInCommunity,
                              );
                            },
                          ),
                        if (canUseCommunityComments)
                          ListTile(
                            leading: Icon(
                              commentsEnabled
                                  ? Icons.comments_disabled_outlined
                                  : Icons.mode_comment_outlined,
                              color: AppColors.getTextPrimary(context),
                            ),
                            title: Text(
                              commentsEnabled
                                  ? 'Turn Comments Off'
                                  : 'Turn Comments On',
                              style: TextStyle(
                                color: AppColors.getTextPrimary(context),
                              ),
                            ),
                            subtitle: Text(
                              commentsEnabled
                                  ? 'Stop new comments and replies on this post.'
                                  : 'Allow new comments and replies again.',
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                            onTap: () async {
                              Navigator.pop(context);
                              await widget.onCommunityPostCommentsChanged!(
                                widget.post,
                                !commentsEnabled,
                              );
                            },
                          ),
                        if (canUseCommunityPin)
                          ListTile(
                            leading: Icon(
                              _isPinned
                                  ? Icons.push_pin_rounded
                                  : Icons.push_pin_outlined,
                              color: AppColors.getTextPrimary(context),
                            ),
                            title: Text(
                              _isPinned
                                  ? 'Unpin from Community'
                                  : 'Pin in Community',
                              style: TextStyle(
                                color: AppColors.getTextPrimary(context),
                              ),
                            ),
                            subtitle: Text(
                              _isPinned
                                  ? 'Remove this post from the top of the feed.'
                                  : 'Keep this post at the top of the feed.',
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                            onTap: () async {
                              Navigator.pop(context);
                              await widget.onCommunityPostPinnedChanged!(
                                widget.post,
                                !_isPinned,
                              );
                            },
                          ),
                        if (canUseCommunityLock)
                          ListTile(
                            leading: Icon(
                              isLocked
                                  ? Icons.lock_open_outlined
                                  : Icons.lock_outline,
                              color: AppColors.getTextPrimary(context),
                            ),
                            title: Text(
                              isLocked ? 'Unlock Post' : 'Lock Post',
                              style: TextStyle(
                                color: AppColors.getTextPrimary(context),
                              ),
                            ),
                            subtitle: Text(
                              isLocked
                                  ? 'Allow comments, reactions, and shares again.'
                                  : 'Freeze comments, reactions, and shares.',
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                            onTap: () async {
                              Navigator.pop(context);
                              await widget.onCommunityPostLockedChanged!(
                                widget.post,
                                !isLocked,
                              );
                            },
                          ),
                        if (canUseCommunityDelete && !isOwnPost)
                          ListTile(
                            leading: Icon(
                              Icons.delete_outline,
                              color: AppColors.errorColor(context),
                            ),
                            title: Text(
                              'Delete from Community',
                              style: TextStyle(
                                color: AppColors.errorColor(context),
                              ),
                            ),
                            subtitle: Text(
                              'Permanently delete this post.',
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              _showCommunityDeleteConfirmation(context);
                            },
                          ),
                        ListTile(
                          leading: Icon(
                            _isSaved
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_outline_rounded,
                            color: AppColors.getTextPrimary(context),
                          ),
                          title: Text(
                            _isSaved ? 'Remove from Saved' : 'Save Post',
                            style: TextStyle(
                              color: AppColors.getTextPrimary(context),
                            ),
                          ),
                          onTap: () {
                            Navigator.pop(context);
                            _toggleSavedPost(context);
                          },
                        ),
                        if (!isOwnPost)
                          ListTile(
                            leading: Icon(
                              Icons.flag_outlined,
                              color: AppColors.getTextPrimary(context),
                            ),
                            title: Text(
                              'Report Post',
                              style: TextStyle(
                                color: AppColors.getTextPrimary(context),
                              ),
                            ),
                            subtitle: Text(
                              'Let us know if this post violates community guidelines.',
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              _reportPost();
                            },
                          ),
                        if (!isOwnPost)
                          ListTile(
                            leading: Icon(
                              Icons.block_rounded,
                              color: AppColors.errorColor(context),
                            ),
                            title: Text(
                              widget.post.author.firstName.trim().isEmpty
                                  ? 'Block user'
                                  : 'Block ${widget.post.author.firstName}',
                              style: TextStyle(
                                color: AppColors.errorColor(context),
                              ),
                            ),
                            subtitle: Text(
                              'Hide their posts and comments.',
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              _blockAuthor();
                            },
                          ),
                        // ListTile(
                        //   leading: Icon(
                        //     Icons.visibility_off_outlined,
                        //     color: AppColors.getTextPrimary(context),
                        //   ),
                        //   title: Text(
                        //     'Hide Post',
                        //     style: TextStyle(color: AppColors.getTextPrimary(context)),
                        //   ),
                        //   onTap: () {
                        //     Navigator.pop(context);
                        //     // Hide post action
                        //   },
                        // ),
                        // if (!isOwnPost)
                        //   ListTile(
                        //     leading: Icon(Icons.block, color: AppColors.getTextPrimary(context)),
                        //     title: Text(
                        //       'Unfollow ${widget.post.author.firstName}',
                        //       style: TextStyle(color: AppColors.getTextPrimary(context)),
                        //     ),
                        //     onTap: () {
                        //       Navigator.pop(context);
                        //       // Unfollow action
                        //     },
                        //   ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  void _showDeleteConfirmation(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: AppColors.getCardSurface(context),
          title: Text(
            'Delete Post',
            style: TextStyle(color: AppColors.getTextPrimary(context)),
          ),
          content: Text(
            'Are you sure you want to delete this post? This action cannot be undone.',
            style: TextStyle(color: AppColors.getTextSecondary(context)),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: Text(
                'Cancel',
                style: TextStyle(color: AppColors.getTextPrimary(context)),
              ),
            ),
            TextButton(
              onPressed: () {
                // Capture context references before async gap
                final navigator = Navigator.of(context);
                final postBloc = context.read<PostBloc>();

                navigator.pop();
                _isDeletingPost = true;
                // Trigger delete event
                postBloc.add(DeletePostEvent(postId: widget.post.id));
              },
              style: TextButton.styleFrom(
                foregroundColor: AppColors.errorColor(context),
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
  }

  void _showCommunityDeleteConfirmation(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: AppColors.getCardSurface(context),
          title: Text(
            'Delete Post',
            style: TextStyle(color: AppColors.getTextPrimary(context)),
          ),
          content: Text(
            'Delete this post from the community? This action cannot be undone.',
            style: TextStyle(color: AppColors.getTextSecondary(context)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                'Cancel',
                style: TextStyle(color: AppColors.getTextPrimary(context)),
              ),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(context);
                await widget.onCommunityPostDeleted?.call(widget.post);
              },
              style: TextButton.styleFrom(
                foregroundColor: AppColors.errorColor(context),
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
  }

  void _navigateToEditPost(BuildContext context) async {
    if (_isNavigating) return;

    setState(() {
      _isNavigating = true;
    });

    widget.onNavigationStart?.call();

    try {
      final result = await Navigator.pushNamed(
        context,
        '/edit-post',
        arguments: widget.post,
      );

      // If the post was updated, the result should be the updated post
      // Note: Snackbar is already shown in EditPostPage, so no need to show it here
      if (result != null && result is Post && mounted) {
        // Optionally trigger a refresh or update the local state
        // The post has been updated, state will be refreshed automatically
      }
    } finally {
      if (mounted) {
        setState(() {
          _isNavigating = false;
        });
        widget.onNavigationEnd?.call();
      }
    }
  }

  void _showShareOptions(BuildContext context) {
    if (!_canSharePost) {
      _showCapabilityMessage(
        widget.post.isLocked
            ? 'This post is locked.'
            : 'Your account does not currently allow sharing posts.',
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
                      if (!mounted) {
                        return;
                      }
                      _showShareToFeedDialog(context);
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
                    _copyPostLink(context);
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
                    context
                        .findAncestorStateOfType<ScaffoldMessengerState>()!
                        .showSnackBar(
                          SnackBar(
                            content: const Text(
                              'Feature coming soon',
                              style: TextStyle(
                                color: AppColors.snackBarTextOnYellow,
                              ),
                            ),
                            backgroundColor: AppColors.getPrimary(context),
                          ),
                        );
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
                    context
                        .findAncestorStateOfType<ScaffoldMessengerState>()!
                        .showSnackBar(
                          SnackBar(
                            content: const Text(
                              'Feature coming soon',
                              style: TextStyle(
                                color: AppColors.snackBarTextOnYellow,
                              ),
                            ),
                            backgroundColor: AppColors.getPrimary(context),
                          ),
                        );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showShareToFeedDialog(BuildContext context) async {
    final postBloc = context.read<PostBloc>();
    final scaffoldMessenger =
        context.findAncestorStateOfType<ScaffoldMessengerState>()!;
    final postId = widget.post.id;

    final shareDraft = await showModalBottomSheet<ShareToFeedDraft>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder:
          (_) => ShareToFeedSheet(
            authorId: widget.post.author.id,
            authorNickname: widget.post.author.profile.userName,
            authorUseNickname: widget.post.author.profile.useNickname,
            authorName: widget.post.author.fullName,
            authorProfilePicFileId: widget.post.author.profile.profilePic,
            postContent: widget.post.content,
          ),
    );

    if (shareDraft == null || !mounted) return;

    postBloc.add(
      SharePostToFeedEvent(
        postId: postId,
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
              (state is PostSharedState && state.postId == postId) ||
              (state is PostShareErrorState && state.postId == postId),
        )
        .timeout(
          const Duration(seconds: 15),
          onTimeout:
              () => PostShareErrorState(
                message: 'Share request timed out. Please try again.',
                postId: postId,
              ),
        );

    if (!mounted) return;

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

  Widget _buildWorkplaceInfo() {
    // Use cached workplace info (computed in initState)
    if (_cachedWorkplaceInfo != null && _cachedWorkplaceInfo!.isNotEmpty) {
      return Text(
        _cachedWorkplaceInfo!,
        style: TextStyle(
          color: AppColors.getTextSecondary(context),
          fontSize: 12,
        ),
        overflow: TextOverflow.ellipsis,
      );
    }

    return const SizedBox.shrink();
  }

  void _onTagTapped(String tag) {
    if (tag.isEmpty) {
      return;
    }

    widget.onTagTapShowHeader?.call();

    if (widget.onTagTap != null) {
      widget.onTagTap!(tag);
      return;
    }

    context.read<PostBloc>().add(
      LoadPostsEvent(reset: true, showLoading: true, hashtag: tag),
    );
  }

  Future<void> _openGroupDetail(BuildContext context) async {
    final groupId = _groupId;
    final groupLabel = _groupHeaderLabel;
    if (_isNavigating || groupId == null || groupLabel == null) {
      return;
    }

    setState(() {
      _isNavigating = true;
    });

    widget.onNavigationStart?.call();

    try {
      final group = await _groupRepository.getGroupById(groupId);
      if (!context.mounted || !mounted) {
        return;
      }

      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => GroupDetailPage(group: group)),
      );
    } catch (_) {
      if (!context.mounted || !mounted) {
        return;
      }

      final fallbackGroup = Group(
        id: groupId,
        name: groupLabel,
        description: '',
        coverPhotoUrl: '',
        accessType: widget.post.group?.accessType ?? CommunityAccessType.public,
        createdAt: widget.post.createdAt,
        creator: const GroupUser(
          id: '',
          firstName: '',
          lastName: '',
          email: '',
          profilePic: '',
        ),
        memberCount: 0,
        pendingJoinRequestCount: 0,
        isCreator: false,
        isJoined: widget.post.group?.isPublic ?? false,
        isJoinRequestPending: false,
      );

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => GroupDetailPage(group: fallbackGroup),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isNavigating = false;
        });
        widget.onNavigationEnd?.call();
      }
    }
  }

  // Compute workplace info synchronously (called in initState)
  String? _computeWorkplaceInfo() {
    // First check if the post author has workplace data
    if (widget.post.author.workplace.isNotEmpty) {
      try {
        // Try to find active workplace first
        final activeWorkplace = widget.post.author.workplace.firstWhere(
          (workplace) => !workplace.isEnded,
        );

        if (activeWorkplace.position.isNotEmpty &&
            activeWorkplace.companyName.isNotEmpty) {
          return '${activeWorkplace.position} at ${activeWorkplace.companyName}';
        }
      } catch (e) {
        // If no active workplace found, use the most recent one
        if (widget.post.author.workplace.isNotEmpty) {
          final workplace = widget.post.author.workplace.first;
          if (workplace.position.isNotEmpty &&
              workplace.companyName.isNotEmpty) {
            return '${workplace.position} at ${workplace.companyName}';
          }
        }
      }
    }

    // If no workplace data in post, return null
    // Backend should include workplace data in post author for best performance
    return null;
  }

  Widget _buildTags() {
    return Wrap(
      spacing: 8.0, // gap between adjacent tags
      runSpacing: 4.0, // gap between lines
      children:
          widget.post.tags.map((tag) {
            return Container(
              margin: const EdgeInsets.only(top: 8.0),
              child: Builder(
                builder:
                    (context) => Text(
                      '#$tag',
                      style: TextStyle(
                        color: AppColors.getPrimary(context),
                        fontSize: 14.0,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
              ),
            );
          }).toList(),
    );
  }

  Widget _buildHiddenCommunityBadge(
    BuildContext context, {
    Color? borderColor,
    Color? backgroundColor,
  }) {
    const labelColor = Color.fromRGBO(255, 247, 230, 0.95);
    final border = borderColor ?? const Color.fromRGBO(245, 158, 11, 0.7);
    final fill = backgroundColor ?? const Color.fromRGBO(245, 158, 11, 0.18);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.visibility_off_outlined, size: 12, color: labelColor),
          SizedBox(width: 4),
          Text(
            'Hidden in community',
            style: TextStyle(
              color: labelColor,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCommentsDisabledBadge(
    BuildContext context, {
    Color? borderColor,
    Color? backgroundColor,
  }) {
    final border = borderColor ?? AppColors.getTextHint(context);
    final fill =
        backgroundColor ??
        AppColors.getTextHint(context).withValues(alpha: 0.1);
    final foreground =
        backgroundColor == null
            ? AppColors.getTextSecondary(context)
            : const Color.fromRGBO(241, 245, 249, 0.95);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.comments_disabled_outlined, size: 12, color: foreground),
          const SizedBox(width: 4),
          Text(
            'Comments off',
            style: TextStyle(
              color: foreground,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLockedBadge(
    BuildContext context, {
    Color? borderColor,
    Color? backgroundColor,
  }) {
    final border = borderColor ?? AppColors.errorColor(context);
    final fill =
        backgroundColor ?? AppColors.errorColor(context).withValues(alpha: 0.1);
    final foreground =
        backgroundColor == null
            ? AppColors.errorColor(context)
            : const Color.fromRGBO(254, 242, 242, 0.95);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline, size: 12, color: foreground),
          const SizedBox(width: 4),
          Text(
            'Locked',
            style: TextStyle(
              color: foreground,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuthorRoleBadge(BuildContext context, String role) {
    Color color;
    String label;
    switch (role) {
      case 'creator':
        color = AppColors.getPrimary(context);
        label = 'Creator';
        break;
      case 'admin':
        color = AppColors.getPrimary(context);
        label = 'Admin';
        break;
      case 'moderator':
        color = AppColors.getPrimary(context);
        label = 'Mod';
        break;
      default:
        return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

final class _ReactorAvatarData {
  const _ReactorAvatarData({required this.profilePic, required this.initial});

  final String profilePic;
  final String initial;
}

/// A web preview card that opens URLs directly instead of using a custom onTap
class _WebPreviewCardWithDirectLink extends StatelessWidget {
  final String url;
  final bool showMiniWebView;

  const _WebPreviewCardWithDirectLink({
    required this.url,
    this.showMiniWebView = false,
  });

  @override
  Widget build(BuildContext context) {
    return WebPreviewCard(
      url: url,
      showMiniWebView: showMiniWebView,
      onTap: () async {
        try {
          // Prepare URL for launching
          String urlToLaunch = url;

          // Add https:// prefix if no protocol specified
          if (!urlToLaunch.startsWith('http://') &&
              !urlToLaunch.startsWith('https://')) {
            urlToLaunch = 'https://$urlToLaunch';
          }

          // Validate URL format
          final uri = Uri.parse(urlToLaunch);
          if (!uri.hasScheme || !uri.hasAuthority) {
            throw const FormatException('Invalid URL format');
          }

          // Try to launch in external browser
          final launched = await launchUrl(
            uri,
            mode: LaunchMode.externalApplication,
          );

          if (!launched && context.mounted) {
            context
                .findAncestorStateOfType<ScaffoldMessengerState>()!
                .showSnackBar(
                  SnackBar(
                    content: Text('Could not open URL: $urlToLaunch'),
                    backgroundColor: AppColors.errorColor(context),
                  ),
                );
          }
        } on FormatException {
          if (context.mounted) {
            context
                .findAncestorStateOfType<ScaffoldMessengerState>()!
                .showSnackBar(
                  SnackBar(
                    content: Text('Invalid URL format: $url'),
                    backgroundColor: AppColors.errorColor(context),
                  ),
                );
          }
        } catch (e) {
          if (context.mounted) {
            context
                .findAncestorStateOfType<ScaffoldMessengerState>()!
                .showSnackBar(
                  SnackBar(
                    content: Text('Error opening URL: ${e.toString()}'),
                    backgroundColor: AppColors.errorColor(context),
                  ),
                );
          }
        }
      },
    );
  }
}
