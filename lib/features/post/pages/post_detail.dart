import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/services/reported_content_visibility_service.dart';
import 'package:veryfyd/core/utils/push_notification_banner.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/utils/auth_capability_helper.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/bloc/comment_state.dart';
import 'package:veryfyd/features/comment/models/comment_model.dart';
import 'package:veryfyd/features/comment/widgets/comments_bottom_sheet.dart';
import 'package:veryfyd/features/comment/widgets/comment_input.dart';
import 'package:veryfyd/features/comment/widgets/comment_item.dart';
import 'package:veryfyd/features/connection/widgets/block_user_flow.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/shared/widgets/report_bottom_sheet.dart';
import 'package:veryfyd/shared/widgets/report_result_dialog.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// A full-screen page that displays detailed information about a single post.
///
/// This page shows the complete post content including:
/// - Author information with avatar and workplace details
/// - Full post content with URL previews and clickable mentions
/// - Reaction summary and reaction button
/// - Comments section with the ability to add/delete comments
///
/// The page supports:
/// - Editing and deleting posts (for verified post owners)
/// - Adding reactions (for verified users)
/// - Adding comments (for verified users)
/// - Share functionality (coming soon)
///
/// When navigating back, returns a boolean indicating whether comments were
/// changed, allowing the parent screen to refresh its post list if needed.
class PostDetailPage extends StatefulWidget {
  /// The unique identifier of the post to display.
  final String postId;

  /// The user's current reaction to this post, if any.
  final String? currentReaction;

  /// Whether the current user is verified. Controls access to features
  /// like commenting, reacting, and post management.
  final bool isVerified;

  /// Show reported indicator when opened from profile pages.
  final bool showReportedIndicator;

  /// Open the comments sheet automatically when this page loads.
  final bool openCommentsSheetOnLoad;

  /// Optional top-level comment to focus when opening comments sheet.
  final String? focusCommentId;

  /// Optional reply comment to focus when opening comments sheet.
  final String? focusReplyId;

  /// Called after the report request succeeds so the originating feed can
  /// remove this post for the reporting user.
  final VoidCallback? onPostReported;

  const PostDetailPage({
    super.key,
    required this.postId,
    this.currentReaction,
    this.isVerified = false,
    this.showReportedIndicator = false,
    this.openCommentsSheetOnLoad = false,
    this.focusCommentId,
    this.focusReplyId,
    this.onPostReported,
  });

  @override
  State<PostDetailPage> createState() => _PostDetailPageState();
}

class _PostDetailPageState extends State<PostDetailPage> {
  // UI Constants
  static const double _borderRadius = 16.0;
  static const double _cardBorderRadius = 8.0;
  static const Duration _snackBarDuration = Duration(seconds: 1);

  Post? _post;
  bool _isLoading = true;
  String? _errorMessage;
  bool _isNavigatingToProfile = false;
  bool _isHiddenAfterReport = false;
  String _currentUserId = '';

  /// Track if comments were changed (added, deleted, or modified)
  /// This flag is returned to the parent when navigating back,
  /// triggering a post refresh to update the comment count
  bool _commentsChanged = false;

  // Cache comments to prevent flickering during state updates
  List<Comment> _cachedComments = [];
  bool _commentsLoading = true;

  // Edit mode state
  Comment? _editingComment;

  // Track if post deletion is in progress
  bool _isDeletingPost = false;
  final ScrollController _scrollController = ScrollController();

  // Auto-open comments sheet when the post card scrolls fully out of view.
  static const double _autoOpenCommentSheetMinOffset = 24.0;
  bool _isCommentSheetOpen = false;
  bool _hasAutoShownCommentSheetForCurrentHiddenState = false;
  bool _hasOpenedDeepLinkCommentSheet = false;

  bool get _canReactAndComment => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canCommentAndReact,
  );

  bool get _canCommentOnPost =>
      _canReactAndComment &&
      (_post?.commentsEnabled ?? true) &&
      !(_post?.isLocked ?? false);

  bool get _canBlockAndReport => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canBlockAndReport,
  );

  void _showCapabilityMessage(String message) {
    AuthCapabilityHelper.showLevelRestrictionDialog(context, message: message);
  }

  @override
  void initState() {
    super.initState();
    _loadPost();
    context.read<CommentBloc>().add(
      LoadPostCommentsEvent(postId: widget.postId),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _currentUserId = Provider.of<UserProvider>(context).user.id?.trim() ?? '';
  }

  /// The count the page itself shows (the header of the comments): the post's,
  /// less the comments this viewer hid. The post keeps the count the server
  /// has, which is what its card compares with the count CommentBloc keeps.
  int get _shownCommentCount =>
      ReportedContentVisibilityService.instance.adjustedCommentCount(
        _currentUserId,
        widget.postId,
        _post?.commentsCount ?? 0,
      );

  void _handleProfileNavigationStart() {
    if (!_isNavigatingToProfile && mounted) {
      setState(() {
        _isNavigatingToProfile = true;
      });
    }
  }

  void _handleProfileNavigationEnd() {
    if (_isNavigatingToProfile && mounted) {
      setState(() {
        _isNavigatingToProfile = false;
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onPostVisibilityChanged(VisibilityInfo info) {
    if (!mounted) return;

    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;

    final isPostOutOfView = info.visibleFraction <= 0.01;
    if (!isPostOutOfView) {
      _hasAutoShownCommentSheetForCurrentHiddenState = false;
      return;
    }

    if (_isCommentSheetOpen || _hasAutoShownCommentSheetForCurrentHiddenState) {
      return;
    }

    if (!_scrollController.hasClients ||
        _scrollController.offset < _autoOpenCommentSheetMinOffset) {
      return;
    }

    _openCommentsSheetForHiddenPost();
  }

  Future<void> _openCommentsSheetForHiddenPost() async {
    if (!mounted || _isCommentSheetOpen) return;

    _isCommentSheetOpen = true;
    _hasAutoShownCommentSheetForCurrentHiddenState = true;

    try {
      await CommentsBottomSheet.show(
        context,
        widget.postId,
        isVerified: widget.isVerified,
        initialChildSize: 0.95,
        minChildSize: 0.25,
        maxChildSize: 0.95,
        allowNewComments: _canCommentOnPost,
        disabledMessage:
            (_post?.isLocked ?? false)
                ? 'This post is locked.'
                : 'Comments are turned off for this post.',
        showReportedIndicator: widget.showReportedIndicator,
      );
    } finally {
      _isCommentSheetOpen = false;
    }

    if (!mounted || !_scrollController.hasClients) return;
    if (_scrollController.offset <= 0) return;

    try {
      await _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    } catch (_) {
      // Ignore interrupted scroll animation.
    }
  }

  Future<void> _openCommentsSheetForDeepLink() async {
    if (!mounted || _isCommentSheetOpen) return;

    _isCommentSheetOpen = true;
    try {
      await CommentsBottomSheet.show(
        context,
        widget.postId,
        isVerified: widget.isVerified,
        initialChildSize: 0.95,
        minChildSize: 0.25,
        maxChildSize: 0.95,
        focusCommentId: widget.focusCommentId,
        focusReplyId: widget.focusReplyId,
        allowNewComments: _canCommentOnPost,
        disabledMessage:
            (_post?.isLocked ?? false)
                ? 'This post is locked.'
                : 'Comments are turned off for this post.',
        showReportedIndicator: widget.showReportedIndicator,
      );
    } finally {
      _isCommentSheetOpen = false;
    }
  }

  void _onEditComment(Comment comment) {
    setState(() {
      _editingComment = comment;
    });
  }

  void _onCancelEdit() {
    setState(() {
      _editingComment = null;
    });
  }

  void _onUpdateSubmitted(
    String content,
    String? imageFileId,
    List<String>? mentionedUserIds,
  ) {
    if (!_canReactAndComment) {
      _showCapabilityMessage(
        'Your account does not currently allow comments or reactions.',
      );
      return;
    }

    if (_editingComment != null) {
      context.read<CommentBloc>().add(
        UpdateCommentEvent(
          commentId: _editingComment!.id,
          postId: widget.postId,
          content: content,
          parentCommentId: _editingComment!.parentCommentId,
          imageFileId: imageFileId,
          mentionedUserIds: mentionedUserIds,
        ),
      );
      setState(() {
        _editingComment = null;
      });
    }
  }

  /// Handle comment state changes and update local state accordingly.
  /// This centralizes the logic for tracking comment changes and updating the post count.
  void _handleCommentStateUpdate(CommentState state) {
    if (!mounted) return;

    // Update cached comments and loading state
    if (state is CommentLoadingState) {
      setState(() {
        _commentsLoading = true;
      });
    }

    if (state is CommentLoadedState && state.postId == widget.postId) {
      setState(() {
        _cachedComments = state.comments;
        _commentsLoading = false;
      });
    }

    // Check PostCommentCountUpdatedState first to ensure count updates are caught
    if (state is PostCommentCountUpdatedState && state.postId == _post?.id) {
      final currentUserId =
          Provider.of<UserProvider>(context, listen: false).user.id?.trim() ??
          '';
      if (state.userId != null && state.userId != currentUserId) {
        return;
      }
      _commentsChanged = true;
      setState(() {
        // A count without a user is the server's. One with this viewer's id
        // is already less the comment they hid: the post count does not
        // change, only what is shown of it.
        if (state.userId == null) {
          _post = _post?.copyWith(commentsCount: state.newCount);
        }
      });
    }

    // Handle CommentDeletedState
    if (state is CommentDeletedState) {
      _commentsChanged = true;
    }

    // Handle CommentSubmittedState
    if (state is CommentSubmittedState) {
      _commentsChanged = true;
    }

    // Handle CommentUpdatedState - clear edit mode on success
    if (state is CommentUpdatedState && _editingComment != null) {
      if (state.comment.id == _editingComment!.id) {
        setState(() {
          _editingComment = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Comment updated successfully'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }

    // IMPORTANT: Detect comment count changes from CommentLoadedState
    // This catches deletions that happen when the widget tree is rebuilding and serves
    // as a fallback to ensure count accuracy matches the actual comment list.
    if (state is CommentLoadedState &&
        state.postId == widget.postId &&
        _post != null) {
      // Calculate total count including top-level comments and all replies.
      // This mirrors the calculation logic in CommentBloc._calculateTotalCommentCount()
      // to ensure consistency between the UI count and the actual comment data.
      final topLevelComments = state.comments.length;
      final allReplies = state.comments.fold<int>(
        0,
        (sum, comment) => sum + comment.replyCount,
      );
      final newCount = topLevelComments + allReplies;
      final oldCount = _post!.commentsCount;
      if (newCount != oldCount) {
        _commentsChanged = true;
        setState(() {
          _post = _post?.copyWith(commentsCount: newCount);
        });
      }
    }

    // Handle errors
    if (state is CommentErrorState) {
      setState(() {
        _commentsLoading = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error: ${state.message}')));
    }
  }

  /// Fetches the post data from the API and updates the UI state.
  ///
  /// Sets [_isLoading] to true while fetching, then updates [_post] on success
  /// or [_errorMessage] on failure. Also pre-computes and caches workplace info.
  Future<void> _loadPost() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final postRepository = PostRepository(apiClient: ApiClient.shared());
      final post = await postRepository.getPostById(widget.postId);

      if (mounted) {
        setState(() {
          _post = post;
          _isLoading = false;
        });

        if (widget.openCommentsSheetOnLoad && !_hasOpenedDeepLinkCommentSheet) {
          _hasOpenedDeepLinkCommentSheet = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _openCommentsSheetForDeepLink();
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<CommentBloc, CommentState>(
          listenWhen: (previous, current) {
            return current is CommentLoadingState ||
                current is CommentLoadedState ||
                current is CommentErrorState ||
                current is CommentSubmittedState ||
                current is CommentDeletedState ||
                current is CommentUpdatedState ||
                (current is PostCommentCountUpdatedState &&
                    current.postId == _post?.id);
          },
          listener: (context, state) => _handleCommentStateUpdate(state),
        ),
        BlocListener<PostBloc, PostState>(
          listenWhen: (previous, current) {
            // Only listen when we're actively deleting this post
            if (!_isDeletingPost) return false;
            return (current is PostDeletedState &&
                    current.deletedPostId == _post?.id) ||
                (current is PostDeleteErrorState &&
                    current.postId == _post?.id);
          },
          listener: (context, state) {
            if (!_isDeletingPost) return;

            final scaffoldMessenger = ScaffoldMessenger.of(context);

            if (state is PostDeletedState && state.deletedPostId == _post?.id) {
              // Deletion successful
              setState(() {
                _isDeletingPost = false;
              });

              PushNotificationBanner.show(
                messenger: scaffoldMessenger,
                message: 'Post deleted successfully!',
                duration: _snackBarDuration,
                position: PushNotificationBannerPosition.bottom,
              );

              // Navigate back to previous screen
              Navigator.of(context).pop(_commentsChanged);
            } else if (state is PostDeleteErrorState &&
                state.postId == _post?.id) {
              // Deletion failed
              setState(() {
                _isDeletingPost = false;
              });

              scaffoldMessenger.showSnackBar(
                SnackBar(
                  content: Text(
                    'Failed to delete post: ${state.message}',
                    style: const TextStyle(color: Colors.white),
                  ),
                  backgroundColor: AppColors.errorColor(context),
                  duration: const Duration(seconds: 3),
                  behavior: SnackBarBehavior.fixed,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.zero,
                  ),
                ),
              );
            }
          },
        ),
      ],
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          // Always return _commentsChanged when navigating back
          Navigator.pop(context, _commentsChanged);
        },
        child: Scaffold(
          backgroundColor: AppColors.getBackground(context),
          appBar: AppBar(
            // backgroundColor removed - let theme handle it automatically
            title: const Text(
              'Post Details',
              style: TextStyle(
                fontWeight: FontWeight.bold,
              ), // color removed - let theme handle it
            ),
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () {
                Navigator.pop(context, _commentsChanged);
              },
            ),
            actions: _buildAppBarActions(),
          ),
          body: Stack(
            children: [
              _buildBodyContent(),
              if (_isNavigatingToProfile || _isDeletingPost)
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.2),
                    child: const Center(child: CircularProgressIndicator()),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBodyContent() {
    if (_isHiddenAfterReport) {
      return const Center(child: Text('This post is no longer shown.'));
    }

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return _buildErrorState(_errorMessage!);
    }

    if (_post != null) {
      return _buildPostDetail();
    }

    return const Center(child: Text('Post not found'));
  }

  /// Check if the current user owns this post
  bool _isOwnPost() {
    if (_post == null) return false;
    final currentUserId =
        Provider.of<UserProvider>(context, listen: false).user.id;
    return _post!.author.id == currentUserId;
  }

  /// Build app bar actions (three-dot menu for own posts)
  List<Widget>? _buildAppBarActions() {
    if (_post == null || _isOwnPost()) {
      return null;
    }

    return [
      IconButton(
        icon: const Icon(Icons.more_horiz),
        onPressed: () => _showPostOptions(context),
      ),
    ];
  }

  /// Show post options bottom sheet (Edit, Delete)
  void _showPostOptions(BuildContext context) {
    final isOwnPost = _isOwnPost();
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(_borderRadius),
        ),
      ),
      builder: (BuildContext context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isOwnPost) ...[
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
                      _navigateToEditPost();
                    },
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.delete_outline,
                      color: AppColors.errorColor(context),
                    ),
                    title: Text(
                      'Delete Post',
                      style: TextStyle(color: AppColors.errorColor(context)),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      _showDeleteConfirmation();
                    },
                  ),
                ],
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
                      (_post?.author.firstName.trim().isEmpty ?? true)
                          ? 'Block user'
                          : 'Block ${_post!.author.firstName}',
                      style: TextStyle(color: AppColors.errorColor(context)),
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
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _blockAuthor() async {
    final post = _post;
    if (post == null) {
      return;
    }

    if (!_canBlockAndReport) {
      _showCapabilityMessage(
        'Your account does not currently allow blocking or reporting.',
      );
      return;
    }

    final blocked = await showBlockUserFlow(
      context,
      userId: post.author.id,
      displayName: post.author.fullName,
    );

    // Leave the post once blocked: the feed underneath has already dropped it
    // (ticket 2170).
    if (blocked && mounted) {
      await Navigator.of(context).maybePop();
    }
  }

  Future<void> _reportPost() async {
    if (_post == null) {
      return;
    }

    if (!_canBlockAndReport) {
      _showCapabilityMessage(
        'Your account does not currently allow blocking or reporting.',
      );
      return;
    }

    final reason = await showReportBottomSheet(
      context,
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
    final reportedPostId = _post!.id;

    final postRepository = PostRepository(apiClient: ApiClient.shared());
    await runReportSubmissionFlow(
      context,
      contentType: 'Post',
      submit: () => postRepository.reportPost(reportedPostId, reason: reason),
      onSuccess: () {
        ReportedContentVisibilityService.instance.hidePost(
          reportingUserId,
          reportedPostId,
        );
        if (!mounted) return;
        final viewingUserId =
            Provider.of<UserProvider>(context, listen: false).user.id?.trim() ??
            '';
        if (viewingUserId == reportingUserId) {
          setState(() {
            _isHiddenAfterReport = true;
          });
        }
        widget.onPostReported?.call();
      },
    );
  }

  /// Navigate to edit post page
  Future<void> _navigateToEditPost() async {
    if (_post == null) return;

    final result = await Navigator.pushNamed(
      context,
      '/edit-post',
      arguments: _post,
    );

    // If the post was updated, refresh the post data
    if (result != null && result is Post && mounted) {
      setState(() {
        _post = result;
      });
    }
  }

  /// Shows a confirmation dialog before deleting the post.
  ///
  /// If confirmed, dispatches a [DeletePostEvent] to the [PostBloc],
  /// shows a success snackbar, and navigates back to the previous screen.
  /// Includes null safety guard for [_post].
  void _showDeleteConfirmation() {
    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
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
                Navigator.pop(dialogContext);
              },
              child: Text(
                'Cancel',
                style: TextStyle(color: AppColors.getTextPrimary(context)),
              ),
            ),
            TextButton(
              onPressed: () {
                // Early return if post is null (safety guard)
                if (_post == null) {
                  Navigator.pop(dialogContext);
                  return;
                }

                final postBloc = context.read<PostBloc>();
                final postId = _post!.id;

                Navigator.pop(dialogContext);

                // Set deletion in progress flag - BlocListener will handle the result
                setState(() {
                  _isDeletingPost = true;
                });

                // Trigger delete event
                postBloc.add(DeletePostEvent(postId: postId));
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

  Widget _buildPostDetail() {
    return Column(
      children: [
        // Post content at the top
        Expanded(
          // Slivers, not a ListView of children: the comments below are a lazy
          // list, so only the ones near the screen are built (and each comment
          // asks for its own reactions).
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // The post itself. A SliverList, as the ListView had: a
              // SliverToBoxAdapter keeps the card painted (and its visibility
              // detectors silent) when it is scrolled far away, so the
              // hidden-post comment sheet would never open and a video in the
              // card would play behind the comments.
              SliverList(
                delegate: SliverChildListDelegate([
                  VisibilityDetector(
                    key: Key('post-detail-post-visibility-${widget.postId}'),
                    onVisibilityChanged: _onPostVisibilityChanged,
                    child: _buildPostCard(),
                  ),
                ]),
              ),

              // Comments section header
              SliverToBoxAdapter(
                child: Container(
                  color: AppColors.getBackground(context),
                  padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                  child: Row(
                    children: [
                      Text(
                        'Comments ($_shownCommentCount)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: AppColors.getTextPrimary(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Comments list
              DecoratedSliver(
                decoration: BoxDecoration(
                  color: AppColors.getBackground(context),
                ),
                sliver: BlocBuilder<CommentBloc, CommentState>(
                  builder: (context, state) {
                    // Show posting indicator only for top-level comments (not replies)
                    if (state is CommentSubmittingState &&
                        state.parentCommentId == null) {
                      return SliverMainAxisGroup(
                        slivers: [
                          SliverToBoxAdapter(
                            child: Column(
                              children: [
                                _buildPostingIndicator(state.content),
                                const SizedBox(height: 16),
                              ],
                            ),
                          ),
                          // Continue showing the rest of the comments
                          _buildCommentsList(state),
                        ],
                      );
                    }

                    return _buildCommentsList(state);
                  },
                ),
              ),

              // Add extra space at the bottom to ensure comments are visible
              const SliverToBoxAdapter(child: SizedBox(height: 80)),
            ],
          ),
        ),

        // Only show CommentInput if widget.isVerified is true
        // Comment input at the bottom (CommentInput has its own edit mode indicator)
        if (widget.isVerified && _canCommentOnPost) ...[
          CommentInput(
            postId: widget.postId,
            editingComment: _editingComment,
            onCancelEdit: _onCancelEdit,
            onCommentSubmitted:
                _editingComment != null
                    ? _onUpdateSubmitted
                    : (content, imageFileId, mentionedUserIds) {
                      if (!_canReactAndComment) {
                        _showCapabilityMessage(
                          'Your account does not currently allow comments or reactions.',
                        );
                        return;
                      }

                      context.read<CommentBloc>().add(
                        AddCommentEvent(
                          postId: widget.postId,
                          content: content,
                          imageFileId: imageFileId,
                          mentionedUserIds: mentionedUserIds,
                        ),
                      );
                    },
          ),
        ] else if (widget.isVerified && _post != null) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              MediaQuery.of(context).padding.bottom + 12,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.lock_outline,
                  color: AppColors.getTextSecondary(context),
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _post!.isLocked
                        ? 'This post is locked.'
                        : 'Comments are turned off for this post.',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPostCard() {
    final post = _post!;
    return PostCard(
      key: ValueKey(post.id),
      post: post,
      preferFullscreenImageViewer: true,
      isVerified: widget.isVerified,
      openPostDetailsOnSeeMore: false,
      showFullContentByDefault: true,
      showReportedIndicator: widget.showReportedIndicator,
      onNavigationStart: _handleProfileNavigationStart,
      onNavigationEnd: _handleProfileNavigationEnd,
    );
  }

  Widget _buildErrorState(String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline, color: Colors.red, size: 60),
          const SizedBox(height: 16),
          const Text(
            'Error loading post',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey[700]),
          ),
          const SizedBox(height: 24),
          ElevatedButton(onPressed: _loadPost, child: const Text('Try Again')),
        ],
      ),
    );
  }

  Widget _buildPostingIndicator(String content) {
    return Container(
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(_cardBorderRadius),
        boxShadow: [
          BoxShadow(
            color: AppColors.getTextHint(context).withValues(alpha: 0.1),
            spreadRadius: 1,
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        children: [
          CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(
              AppColors.getPrimary(context),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Posting your comment...',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppColors.getTextPrimary(context),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  content,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.getTextSecondary(context),
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCommentsList(CommentState state) {
    // a sliver
    // Use cached comments to prevent flickering
    if (_commentsLoading && _cachedComments.isEmpty) {
      return const SliverToBoxAdapter(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(8.0),
            child: CircularProgressIndicator(),
          ),
        ),
      );
    }

    if (state is CommentErrorState && _cachedComments.isEmpty) {
      return SliverToBoxAdapter(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Column(
              children: [
                Text(
                  'Error loading comments: ${state.message}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.red),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () {
                    context.read<CommentBloc>().add(
                      LoadPostCommentsEvent(postId: widget.postId),
                    );
                  },
                  child: const Text('Try Again'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_cachedComments.isEmpty) {
      return SliverToBoxAdapter(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Text(
              'No comments yet. Be the first to comment!',
              style: TextStyle(
                color: AppColors.getTextHint(context),
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ),
      );
    }

    // Filter to only show top-level comments (no parent) and remove duplicates
    final topLevelComments =
        _cachedComments.where((c) => c.parentCommentId == null).toList();

    // Remove duplicates by ID (keep first occurrence using putIfAbsent)
    final uniqueComments = <String, Comment>{};
    for (final comment in topLevelComments) {
      uniqueComments.putIfAbsent(comment.id, () => comment);
    }
    final displayComments = uniqueComments.values.toList();

    return SliverList.builder(
      itemCount: displayComments.length,
      itemBuilder: (contextBuilder, index) {
        final comment = displayComments[index];
        return CommentItem(
          key: ValueKey(comment.id),
          comment: comment,
          postId: widget.postId,
          isVerified: widget.isVerified,
          allowCommentInteractions: _canCommentOnPost,
          onEdit: _onEditComment,
          onDelete: (commentId) {
            showDialog(
              context: contextBuilder,
              builder: (BuildContext contextBuilder) {
                return AlertDialog(
                  title: const Text('Delete Comment'),
                  content: const Text(
                    'Are you sure you want to delete this comment?',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(contextBuilder),
                      child: const Text('Cancel'),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.pop(contextBuilder);
                        context.read<CommentBloc>().add(
                          DeleteCommentEvent(
                            commentId: commentId,
                            postId: widget.postId,
                          ),
                        );
                      },
                      child: const Text('Delete'),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}
