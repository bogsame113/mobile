import 'package:veryfyd/shared/widgets/account_display_name.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/utils/auth_capability_helper.dart';
import 'package:veryfyd/features/connection/blocked_users_store.dart';
import 'package:veryfyd/features/connection/blocs/connections_bloc.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/profile/pages/user_profile_view.dart';
import 'package:veryfyd/features/post/widgets/clickable_mention_text.dart';
import 'package:veryfyd/features/post/widgets/mention_text_field.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';
import 'package:veryfyd/shared/widgets/report_bottom_sheet.dart';
import 'package:veryfyd/shared/widgets/report_result_dialog.dart';

import '../../../core/constants/colors.dart';
import '../../../core/services/reported_content_visibility_service.dart';
import '../../profile/repositories/profile_repository.dart';
import '../../reaction/bloc/reaction_bloc.dart';
import '../../reaction/bloc/reaction_event.dart';
import '../../reaction/widgets/new_animated_reaction/new_animated_reaction_button.dart';
import '../bloc/comment_bloc.dart';
import '../bloc/comment_event.dart';
import '../bloc/comment_state.dart';
import '../models/comment_model.dart';
import '../repositories/comment_repository.dart';
import '../utils/comment_storage.dart';
import 'reply_input.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';

class CommentItem extends StatefulWidget {
  final Comment comment;
  final String postId;
  final bool isReply;
  final Function(String)? onDelete;
  final bool isVerified;
  final Function(Comment)? onEdit;
  final Function(Comment)? onReplyRequested;
  final String? focusCommentId;
  final String? focusReplyId;
  final bool showReportedIndicator;
  final bool allowCommentInteractions;
  final CommentRepository? commentRepository;
  final ProfileRepository? profileRepository;
  final ReactionRepository? reactionRepository;
  final ImageRepository? imageRepository;
  final VoidCallback? onReportCompleted;

  const CommentItem({
    super.key,
    required this.comment,
    required this.postId,
    this.isReply = false,
    this.onDelete,
    this.isVerified = false,
    this.onEdit,
    this.onReplyRequested,
    this.focusCommentId,
    this.focusReplyId,
    this.showReportedIndicator = false,
    this.allowCommentInteractions = true,
    this.commentRepository,
    this.profileRepository,
    this.reactionRepository,
    this.imageRepository,
    this.onReportCompleted,
  });

  @override
  State<CommentItem> createState() => _CommentItemState();
}

class _CommentItemState extends State<CommentItem> {
  void _fetchUserReaction() async {
    // The comments of a thread are built together: their lookups go to the
    // server as one request instead of one each.
    final userReaction = await _reactionRepository.getUserReactionBatched(
      contentType: 'comment',
      contentId: widget.comment.id,
    );
    if (!mounted) return;
    final reaction =
        userReaction != null ? userReaction['reaction_id'] as String? : null;
    // Most comments have no reaction of this user: nothing changes then, so
    // the row is not built a second time right after it appeared.
    if (reaction == _currentReaction) return;
    setState(() {
      _currentReaction = reaction;
    });
  }

  bool _showReplies = false;
  bool _showReplyInput = false;

  /// The comment whose thread a new reply joins: this comment, or, for a reply,
  /// the comment it hangs from (replies stay one level deep).
  String get _replyThreadParentId =>
      widget.isReply
          ? (widget.comment.parentCommentId ?? _currentComment.id)
          : _currentComment.id;

  /// The author of this comment, as the @mention that starts a reply to it.
  MentionableUser get _mentionOfThisAuthor => MentionableUser(
    id: _currentComment.author.id,
    firstName: _currentComment.author.firstName,
    lastName: _currentComment.author.lastName,
    profilePic: _currentComment.author.profile.profilePic,
  );
  bool _loadingDetails = false;
  bool _hasError = false;
  String _errorMessage = '';
  late Comment _currentComment;
  List<Comment> _replies = [];
  List<Comment> _visibleReplies = [];
  bool _isLoading = false;
  bool _replySubmitted = false;
  String? _currentReaction;
  Future<dynamic>? _reactorSummaryFuture;

  // The author's picture lookup, made once per picture and not on every build
  // of the row (each build used to start a new lookup and a new rebuild of the
  // avatar when it answered).
  Future<String?>? _avatarUrlFuture;
  String? _avatarUrlFutureFor;

  Future<String?> _avatarUrl() {
    final profilePic = _currentComment.author.profile.profilePic;
    final current = _avatarUrlFuture;
    if (current != null && _avatarUrlFutureFor == profilePic) return current;
    _avatarUrlFutureFor = profilePic;
    return _avatarUrlFuture = _imageRepository
        .getImageFileUrl(
          'user', // Assuming the container name is 'user'
          profilePic,
          width: ImageRepository.thumbnailImageWidth,
        )
        .then((imageModel) => imageModel.imageUrl);
  }

  bool _didApplyFocusBehavior = false;
  bool _isFocusHighlightActive = false;

  // Removed optimistic UI updates for reactions

  // Flag to prevent multiple simultaneous requests
  bool _requestInProgress = false;

  // Made when first used: most rows never report a comment or ask for the
  // signed-in user, and the feed of rows is built together.
  late final CommentRepository _commentRepository =
      widget.commentRepository ?? CommentRepository();
  late final ProfileRepository _profileRepository =
      widget.profileRepository ?? ProfileRepository();
  late final ReactionRepository _reactionRepository =
      widget.reactionRepository ?? ReactionRepository();
  late final ImageRepository _imageRepository =
      widget.imageRepository ?? ImageRepository();
  String? _currentUserId;
  bool _canDeleteComment = false;
  bool _canReportComment = false;

  bool get _canBlockAndReport => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canBlockAndReport,
  );

  bool _isOpeningProfile = false;

  /// Opens the profile of the comment's author, with the same rules the post
  /// card uses: the viewer's capabilities and verification decide.
  Future<void> _openAuthorProfile() async {
    if (_isOpeningProfile || !mounted) {
      return;
    }
    final authorId = _currentComment.author.id;
    if (authorId.isEmpty) {
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final isOwn = authorId == _currentUserId;
    final canView = AuthCapabilityHelper.hasAccess(
      context,
      (capabilities) =>
          isOwn
              ? capabilities.canViewOwnProfile
              : capabilities.canViewOtherProfiles,
    );
    if (!canView) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            isOwn
                ? 'Your account does not currently allow viewing your own profile.'
                : 'Your account does not currently allow viewing other profiles.',
          ),
        ),
      );
      return;
    }

    var verified = widget.isVerified;
    try {
      verified = context.read<UserProvider>().user.hasBasicVerification;
    } on ProviderNotFoundException {
      // No UserProvider in scope: fall back to the flag from the parent.
    }
    if (!verified) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Please verify your account to view other profiles.'),
        ),
      );
      return;
    }

    _isOpeningProfile = true;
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
                          profileRepository: ProfileRepository(),
                        ),
                  ),
                ],
                child: UserProfileViewPage(userId: authorId),
              ),
        ),
      );
    } catch (_) {
      // Non-blocking: the comment list keeps its state if navigation fails.
    } finally {
      _isOpeningProfile = false;
    }
  }

  void _showBlockReportRestrictionDialog() {
    AuthCapabilityHelper.showLevelRestrictionDialog(
      context,
      message: 'Your account does not currently allow blocking or reporting.',
    );
  }

  void _showLoadingSpinner() {
    setState(() {
      _isLoading = true;
    });
  }

  void _hideLoadingSpinner() {
    setState(() {
      _isLoading = false;
    });
  }

  @override
  void initState() {
    super.initState();
    _currentComment = widget.comment;
    _replies = _oldestFirstReplies(widget.comment.replies);

    // If we already have replies, use them
    if (widget.comment.replies.isNotEmpty) {
      _replies = _oldestFirstReplies(widget.comment.replies);
    }

    // Check global storage to see if this comment should show replies
    final storage = CommentStorage();
    final shouldShowReplies = storage.shouldShowReplies(widget.comment.id);

    if (shouldShowReplies) {
      _showReplies = true;
      _visibleReplies = _replies;

      // If the comment has replies in the data but they aren't loaded yet,
      // load them from the server
      if (widget.comment.replyCount > 0 && widget.comment.replies.isEmpty) {
        _loadingDetails = true;
        _loadCommentDetails();
      }
    } else {
      // Set initial visible replies preview (no setState: not built yet)
      _visibleReplies = _replies.take(5).toList();
    }

    _determineInitialReaction();
    _fetchUserReaction();
    _refreshReactorSummaryFuture();
    _checkDeletePermission();
    _applyFocusBehaviorIfNeeded();
  }

  @override
  void didUpdateWidget(covariant CommentItem oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Keep local mutable state aligned with incoming widget data.
    // This prevents stale/shifted content when list order changes.
    if (oldWidget.comment != widget.comment) {
      _currentComment = widget.comment;
      _replies = _oldestFirstReplies(widget.comment.replies);
      if (_showReplies) {
        _visibleReplies = _replies;
      } else {
        _visibleReplies = _replies.take(5).toList();
      }
      _refreshReactorSummaryFuture();
    }

    if (oldWidget.focusCommentId != widget.focusCommentId ||
        oldWidget.focusReplyId != widget.focusReplyId ||
        oldWidget.comment.id != widget.comment.id) {
      _applyFocusBehaviorIfNeeded();
    }
  }

  bool _isCurrentCommentTargeted() {
    final focusCommentId = widget.focusCommentId?.trim();
    if (focusCommentId == null || focusCommentId.isEmpty) return false;
    return focusCommentId == _currentComment.id;
  }

  bool _isParentOfTargetedReply() {
    if (widget.isReply) return false;

    final focusCommentId = widget.focusCommentId?.trim();
    final focusReplyId = widget.focusReplyId?.trim();
    if (focusCommentId == null ||
        focusCommentId.isEmpty ||
        focusReplyId == null ||
        focusReplyId.isEmpty) {
      return false;
    }
    return focusCommentId == _currentComment.id;
  }

  void _applyFocusBehaviorIfNeeded() {
    if (_didApplyFocusBehavior) return;

    final isCurrentTarget = _isCurrentCommentTargeted();
    final isParentOfReplyTarget = _isParentOfTargetedReply();
    if (!isCurrentTarget && !isParentOfReplyTarget) return;

    _didApplyFocusBehavior = true;

    // If target is a reply, ensure the parent comment expands all replies.
    if (isParentOfReplyTarget) {
      final storage = CommentStorage();
      storage.setRepliesVisible(_currentComment.id);
      setState(() {
        _showReplies = true;
        _loadingDetails = _replies.isEmpty && _currentComment.replyCount > 0;
        if (_replies.isNotEmpty) {
          _visibleReplies = _replies;
        }
      });

      if (_replies.isEmpty && _currentComment.replyCount > 0) {
        _loadCommentDetails();
      }

      _scrollIntoView(shouldHighlight: false);
      return;
    }

    _scrollIntoView(shouldHighlight: true);
  }

  void _scrollIntoView({required bool shouldHighlight}) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final context = this.context;
      if (!context.mounted) return;

      await Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        alignment: 0.2,
      );

      if (shouldHighlight && mounted) {
        setState(() {
          _isFocusHighlightActive = true;
        });
        Future.delayed(const Duration(milliseconds: 1800), () {
          if (!mounted) return;
          setState(() {
            _isFocusHighlightActive = false;
          });
        });
      }
    });
  }

  String? _signedInUserIdFromProvider() {
    try {
      final id = Provider.of<UserProvider>(context, listen: false).user.id?.trim();
      return (id == null || id.isEmpty) ? null : id;
    } catch (_) {
      return null;
    }
  }

  void _checkDeletePermission() async {
    try {
      // The signed-in user is already known to the app (UserProvider); only if
      // it is not loaded yet is the profile asked for.
      _currentUserId =
          _signedInUserIdFromProvider() ?? await _profileRepository.getUserId();

      if (!mounted || _currentUserId == null) {
        return;
      }

      if (_currentUserId == _currentComment.author.id) {
        setState(() {
          _canDeleteComment = true;
          _canReportComment = false;
        });
      } else {
        setState(() {
          _canDeleteComment = false;
          _canReportComment = _canBlockAndReport;
        });
      }
    } catch (e) {
      // Ignore errors - comment operation can fail gracefully
    }
  }

  // void _loadLocalReplies() {
  //

  //   // Check if we already have replies in the widget.comment
  //   if (widget.comment.replies.isNotEmpty) {
  //
  //     setState(() {
  //       _replies = _oldestFirstReplies(widget.comment.replies);
  //       _loadingDetails = false;
  //     });
  //   } else {
  //     // If no local replies, do nothing
  //
  //   }
  // }

  void _loadCommentDetails() {
    if (_requestInProgress) {
      return;
    }

    setState(() {
      _requestInProgress = true;
      _loadingDetails = true;
      _hasError = false;
    });

    // Dispatch event to load comment details
    context.read<CommentBloc>().add(
      LoadCommentDetailsEvent(commentId: widget.comment.id),
    );
  }

  // Update the _handleViewRepliesTapped method to always SHOW replies (never hide them)
  // void _handleViewRepliesTapped() {
  //

  //   // Set state locally - ALWAYS show replies (unlike the button toggle behavior)
  //   setState(() {
  //     _showReplies = true; // Always show, never toggle off
  //     _loadingDetails = true;

  //     // Check if we already have replies
  //     if (widget.comment.replies.isNotEmpty) {
  //
  //       _replies = _oldestFirstReplies(widget.comment.replies);
  //       _visibleReplies = _replies;
  //       _loadingDetails = false;
  //     } else {
  //       // Explicitly load replies from the server
  //
  //       _loadCommentDetails();
  //     }
  //   });
  // }

  /// A mutable copy of the replies, oldest first, so the newest is at the bottom.
  /// (The server sends the newest first; equal times keep the reverse of that.)
  List<Comment> _oldestFirstReplies(List<Comment> replies) {
    final indexed = replies.asMap().entries.toList();
    indexed.sort((a, b) {
      final byTime = a.value.createdAt.compareTo(b.value.createdAt);
      return byTime != 0 ? byTime : b.key.compareTo(a.key);
    });
    return [for (final entry in indexed) entry.value];
  }

  void _updateVisibleReplies() {
    setState(() {
      // Always limit to showing at most 5 replies initially
      _visibleReplies = _replies.take(5).toList();
    });
  }

  void _showAllReplies() {
    setState(() {
      _visibleReplies = _replies;
    });
  }

  // void _fetchCommentDetails(String commentId) async {
  //   try {
  //     final comment = await _commentRepository.getCommentDetails(commentId);
  //
  //   } catch (e) {
  //
  //   }
  // }

  void _handleDeleteComment() {
    // CRITICAL: Capture the CommentBloc reference BEFORE showing the dialog
    // The dialog's context is different from the widget tree context
    final commentBloc = context.read<CommentBloc>();
    final postId = widget.postId;
    final commentId = _currentComment.id;

    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.getCardSurface(dialogContext),
          title: Text(
            'Delete Comment',
            style: TextStyle(color: AppColors.getTextPrimary(dialogContext)),
          ),
          content: Text(
            'Are you sure you want to delete this comment? This action cannot be undone.',
            style: TextStyle(color: AppColors.getTextSecondary(dialogContext)),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: AppColors.getTextPrimary(dialogContext),
                ),
              ),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();

                // Use the captured bloc reference from the correct context
                commentBloc.add(
                  DeleteCommentEvent(postId: postId, commentId: commentId),
                );
              },
              style: TextButton.styleFrom(
                foregroundColor: AppColors.errorColor(dialogContext),
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
  }

  void _handleEditComment() {
    // Trigger the edit callback if provided
    if (widget.onEdit != null) {
      widget.onEdit!(_currentComment);
    }
  }

  Future<void> _handleReportComment() async {
    if (!_canBlockAndReport) {
      _showBlockReportRestrictionDialog();
      return;
    }

    final reason = await showReportBottomSheet(
      context,
      title: 'Report Comment',
      description:
          'Reports are confidential. Let us know if this comment violates our guidelines.',
      submitLabel: 'Report',
    );

    if (!mounted || reason == null) {
      return;
    }
    final reportingUserId =
        Provider.of<UserProvider>(context, listen: false).user.id?.trim() ?? '';
    final reportedCommentId = _currentComment.id;
    final removedCount = widget.isReply ? 1 : 1 + _currentComment.replyCount;
    final commentBloc = context.read<CommentBloc>();
    while (mounted) {
      try {
        await _commentRepository.reportComment(
          reportedCommentId,
          reason: reason,
        );
      } catch (_) {
        if (!mounted) return;
        final shouldRetry = await showReportFailureDialog(context);
        if (!shouldRetry) return;
        continue;
      }

      if (!mounted) return;
      final successDialog = showReportSuccessDialog(
        context,
        contentType: 'Comment',
      );
      final onReportCompleted = widget.onReportCompleted;
      ReportedContentVisibilityService.instance.hideComment(
        reportingUserId,
        reportedCommentId,
        postId: widget.postId,
        parentCommentId: _currentComment.parentCommentId,
        removedCount: removedCount,
      );
      if (!commentBloc.isClosed) {
        commentBloc.add(
          HideReportedCommentEvent(
            userId: reportingUserId,
            postId: widget.postId,
            commentId: reportedCommentId,
            parentCommentId: _currentComment.parentCommentId,
            removedCount: removedCount,
          ),
        );
      }

      if (mounted) {
        setState(() {});
      }
      await successDialog;
      onReportCompleted?.call();
      return;
    }
  }

  void _determineInitialReaction() {
    // Placeholder logic for determining initial reaction
    if (widget.comment.reactionCounts.isNotEmpty) {
      _currentReaction = widget.comment.userReactionId;
    }
  }

  // String _mapReactionTypeToUUID(String reactionType) {
  //    // Log the reaction type

  //   // Handle the case when reactionType is a string representation of the enum
  //   if (reactionType.startsWith('ReactionType.')) {
  //     reactionType = reactionType.split('.').last;
  //   }

  //   switch (reactionType.toLowerCase()) {
  //     case 'like':
  //       return '967e19b0-69b4-45cb-a667-ebfbb7bf026c';
  //     case 'love':
  //       return 'f1f735ad-1e44-451a-8478-cf9caa394e28';
  //     case 'haha':
  //     case 'funny': // Support both names
  //       return 'c162fdb4-a46d-42eb-b7d8-98496f270be8';
  //     case 'sad':
  //       return 'f2fba8b1-bf13-4f0f-a618-11594c525c5c';
  //     case 'wow':
  //       return 'c162fdb4-a46d-42eb-b7d8-98496f270be8'; // Using haha ID for now
  //     case 'angry':
  //       return 'f2fba8b1-bf13-4f0f-a618-11594c525c5c'; // Using sad ID for now
  //     case 'none':
  //       return ''; // Return empty string for none
  //     default:
  //
  //       return '967e19b0-69b4-45cb-a667-ebfbb7bf026c'; // Default to like instead of throwing error
  //   }
  // }

  void _handleNewReaction(String contentId, String? reactionId) {
    if (!widget.allowCommentInteractions) {
      return;
    }

    String? reactionIdToSend = reactionId;
    if (reactionId == null || reactionId.isEmpty) {
      return;
    }
    if (_currentReaction == reactionId) {
      // Remove reaction
      reactionIdToSend = _currentReaction;
      if (reactionIdToSend == null || reactionIdToSend.isEmpty) {
        return;
      }
      setState(() {
        _currentReaction = null;
      });
    } else {
      // Add/change reaction
      setState(() {
        _currentReaction = reactionId;
      });
    }
    if (reactionIdToSend != null && reactionIdToSend.isNotEmpty) {
      context.read<ReactionBloc>().add(
        NewToggleReactionEvent(
          contentType: 'comment',
          contentId: contentId,
          reactionId: reactionIdToSend,
        ),
      );
      setState(() {
        _refreshReactorSummaryFuture(force: true);
      });
    }
  }

  /// [force] is for after the user reacted themselves: the comment's counts
  /// are not updated yet, but there is now someone to show.
  void _refreshReactorSummaryFuture({bool force = false}) {
    final commentId = _currentComment.id.trim();
    final hasReactions = _currentComment.hasReactions;
    if (commentId.isEmpty) {
      _reactorSummaryFuture = null;
      return;
    }
    // Most comments have no reactions, and then there are no reactors to ask
    // for. One already asked for (the user reacted) stays.
    if (!force && !hasReactions) return;

    _reactorSummaryFuture = _reactionRepository.getReactionSummary2(
      'comment',
      commentId,
      page: 1,
      size: 6,
      includeUsers: true,
    );
  }

  // void _showReactionSelector(BuildContext context) {
  //   showDialog(
  //     context: context,
  //     builder: (BuildContext context) {
  //       return Stack(
  //         alignment: Alignment.center,
  //         children: [
  //           Positioned(
  //             bottom:
  //                 MediaQuery.of(context).size.height * 0.4, // Adjust this value
  //             child: AnimatedReactionBox(
  //               postId: widget.comment.id,
  //               onReactionSelected: (commentId, reactionType) {
  //                 Navigator.pop(context);
  //                 // Extract just the name part of the enum
  //                 String reactionName = reactionType.toString().split('.').last;
  //                 _handleReaction(reactionName);
  //               },
  //             ),
  //           ),
  //         ],
  //       );
  //     },
  //   );
  // }

  // IconData _getReactionIcon(ReactionType reaction) {
  //   switch (reaction) {
  //     case ReactionType.like:
  //       return Icons.thumb_up;
  //     case ReactionType.love:
  //       return Icons.favorite;
  //     case ReactionType.haha:
  //       return Icons.emoji_emotions;
  //     case ReactionType.sad:
  //       return Icons.sentiment_dissatisfied;
  //     case ReactionType.angry:
  //       return Icons.sentiment_very_dissatisfied;
  //     case ReactionType.wow:
  //       return Icons.sentiment_very_satisfied;
  //     default:
  //       return Icons.thumb_up;
  //   }
  // }

  // Color _getReactionColor(ReactionType reaction) {
  //   switch (reaction) {
  //     case ReactionType.like:
  //       return Colors.blue;
  //     case ReactionType.love:
  //       return Colors.red;
  //     case ReactionType.haha:
  //     case ReactionType.sad:
  //       return Colors.amber; // Yellow color
  //     default:
  //       return AppColors.primary;
  //   }
  // }

  @override
  Widget build(BuildContext context) {
    final viewingUserId = context.select<UserProvider, String>(
      (provider) => provider.user.id?.trim() ?? '',
    );
    if (ReportedContentVisibilityService.instance.isCommentHidden(
      viewingUserId,
      _currentComment.id,
    )) {
      return const SizedBox.shrink();
    }

    // Collapses this comment's own content the moment its author is blocked,
    // but keeps its replies section as the replacement instead of hiding it
    // too: each reply is its own CommentItem with its own HideIfBlocked, so
    // an unrelated reply author must not disappear along with a blocked
    // parent comment. That only covers replies already expanded on screen —
    // a collapsed reply list (and its toggle, part of the now-hidden content)
    // stays closed until the next load, when comment-service returns those
    // replies promoted to top level (ticket 2170).
    return HideIfBlocked(
      userIds: [widget.comment.author.id],
      replacement: _buildRepliesReplacement(),
      child: _buildItem(context),
    );
  }

  // Mirrors the left/top/right insets `_buildItem` wraps its whole content
  // (comment + replies) in, so replies line up the same whether or not the
  // parent comment above them is currently hidden as blocked. Renders
  // nothing when replies weren't already expanded (`_showReplies`): a
  // collapsed list stays closed rather than showing here, until the next
  // load promotes those replies to top level.
  Widget _buildRepliesReplacement() {
    if (!_showReplies) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(
        left: widget.isReply ? 36.0 : 16.0,
        right: 16.0,
        top: widget.isReply ? 8.0 : 12.0,
      ),
      child: _buildRepliesSection(),
    );
  }

  Widget _buildItem(BuildContext context) {
    return BlocListener<CommentBloc, CommentState>(
      listener: (context, state) {
        if (state is CommentErrorState) {
          if (_loadingDetails) {
            setState(() {
              _loadingDetails = false;
              _requestInProgress = false;
              _hasError = true;
              _errorMessage = 'Server error. Please try again later.';
            });
          }
          _hideLoadingSpinner();
        }

        // Handle silent reply replacement (temporary -> real)
        if (state is ReplyReplacedState &&
            state.parentCommentId == widget.comment.id) {
          setState(() {
            // Find and replace the temporary reply without animation
            final tempIndex = _replies.indexWhere(
              (r) => r.isTemporary && r.content == state.reply.content,
            );

            if (tempIndex >= 0) {
              _replies[tempIndex] = state.reply;
            } else {
              // Fallback: if temp not found, add it at the end (newest last)
              _replies.add(state.reply);
            }

            // Auto-expand replies when a reply is replaced
            _showReplies = true;
            _visibleReplies = _replies;
            _showReplyInput = false;
          });
        }

        // Handle granular reply insertion
        if (state is ReplyInsertedState &&
            state.parentCommentId == widget.comment.id) {
          setState(() {
            // Check if reply already exists (avoid duplicates)
            final existingIndex = _replies.indexWhere(
              (r) => r.id == state.reply.id,
            );
            if (existingIndex == -1) {
              // Add at the end: replies read oldest to newest
              _replies.add(state.reply);
            }

            // Auto-expand replies when a new reply is added
            _showReplies = true;
            _visibleReplies = _replies;
            _showReplyInput = false;
          });
        }

        // Handle granular reply removal
        if (state is ReplyRemovedState &&
            state.parentCommentId == widget.comment.id) {
          setState(() {
            // Remove the reply from the local list
            _replies = _replies.where((r) => r.id != state.replyId).toList();

            // Update visible replies
            if (_showReplies) {
              _visibleReplies = _replies;
            } else {
              _updateVisibleReplies();
            }

            // Update the reply count
            _currentComment = _currentComment.copyWith(
              replyCount: _currentComment.replyCount - 1,
            );
          });
        }

        // Handle granular comment update (e.g., reply count changes)
        if (state is CommentUpdatedState &&
            state.comment.id == widget.comment.id) {
          setState(() {
            _currentComment = state.comment;
            _replies = _oldestFirstReplies(state.comment.replies);

            // Update visible replies if currently showing
            if (_showReplies) {
              _visibleReplies = _replies;
            } else {
              _updateVisibleReplies();
            }
          });
        }

        // Handle reply submission state
        if (state is CommentSubmittedState &&
            state.comment.parentCommentId == widget.comment.id) {
          if (widget.onReplyRequested != null) {
            return;
          }
          // Show loading spinner
          _showLoadingSpinner();

          // Mark that a reply was submitted - we'll use this flag to automatically expand replies
          _replySubmitted = true;

          // Optimistically add the new reply and automatically show replies section
          setState(() {
            // Check if reply doesn't already exist before adding
            final existingIndex = _replies.indexWhere(
              (r) => r.id == state.comment.id,
            );
            if (existingIndex == -1) {
              _replies.add(state.comment); // Add at the end (newest last)
            }
            _showReplies = true; // Always show replies after submission
            _showReplyInput = false; // Hide the reply input
            _loadingDetails = true;

            // Show all replies, not just the first 5
            _visibleReplies = _replies;

            // Update the reply count optimistically
            _currentComment = _currentComment.copyWith(
              replyCount: _currentComment.replyCount + 1,
            );
          });

          // Explicitly load comment details to get all replies
          context.read<CommentBloc>().add(
            LoadCommentDetailsEvent(commentId: widget.comment.id),
          );
        }

        if (state is CommentDetailsLoadedState &&
            state.comment.id == widget.comment.id) {
          if (state.comment.replies.isNotEmpty) {}

          // IMPORTANT: Force showing replies, especially after a reply was submitted
          if (_replySubmitted) {}

          // Update the comment and replies data
          setState(() {
            _currentComment = state.comment;
            _replies = _oldestFirstReplies(state.comment.replies);

            // Always show all replies if:
            // 1. A reply was just submitted, OR
            // 2. The user had manually expanded replies
            _showReplies = _showReplies || _replySubmitted;

            if (_showReplies) {
              _visibleReplies = _replies;
            } else {
              _updateVisibleReplies();
            }

            _loadingDetails = false;
            _requestInProgress = false;
            _hasError = false;
          });

          // Reset the flag only after we've handled everything
          _replySubmitted = false;
          _hideLoadingSpinner();
        }

        if (state is CommentDeletedState) {
          if (state.commentId == widget.comment.id) {
            // Show success message
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Comment deleted successfully'),
                duration: Duration(seconds: 2),
              ),
            );
            // Force reload the comments to ensure UI updates
            Future.delayed(const Duration(milliseconds: 100), () {
              if (mounted) {
                if (context.mounted) {
                  context.read<CommentBloc>().add(
                    LoadPostCommentsEvent(postId: widget.postId),
                  );
                }
              }
            });
          } else {}
        }
      },
      child:
          _isLoading
              ? Center(
                child: Image.asset(AppColors.logoPath, width: 50, height: 50),
              )
              : Padding(
                padding: EdgeInsets.only(
                  left: widget.isReply ? 36.0 : 16.0,
                  right: 16.0,
                  top: widget.isReply ? 8.0 : 12.0,
                  bottom: 4.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Comment content with author info
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Author avatar
                        FutureBuilder<String?>(
                          future: _avatarUrl(),
                          builder: (context, snapshot) {
                            // A failed lookup is asked again by the next build.
                            if (snapshot.hasError) _avatarUrlFutureFor = null;
                            final profileImageUrl = snapshot.data;

                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _openAuthorProfile,
                              child: CircleAvatar(
                                radius: 20,
                                backgroundImage:
                                    profileImageUrl != null &&
                                            profileImageUrl.isNotEmpty
                                        ? CachedNetworkImageProvider(
                                          profileImageUrl,
                                          cacheKey: stableImageCacheKey(
                                            profileImageUrl,
                                          ),
                                        )
                                        : null,
                                backgroundColor: AppColors.getSurface(context),
                                child:
                                    profileImageUrl == null ||
                                            profileImageUrl.isEmpty
                                        ? Icon(
                                          Icons.person,
                                          color: AppColors.getTextSecondary(
                                            context,
                                          ),
                                        )
                                        : null,
                              ),
                            );
                          },
                        ),
                        const SizedBox(width: 8),
                        // Comment content
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 260),
                                curve: Curves.easeOut,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color:
                                      _isFocusHighlightActive
                                          ? AppColors.getPrimary(
                                            context,
                                          ).withValues(alpha: 0.14)
                                          : AppColors.getSurface(context),
                                  borderRadius: BorderRadius.circular(16),
                                  border:
                                      _isFocusHighlightActive
                                          ? Border.all(
                                            color: AppColors.getPrimary(
                                              context,
                                            ),
                                            width: 1.2,
                                          )
                                          : null,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: double.infinity,
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              right: 30.0,
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Flexible(
                                                  child: GestureDetector(
                                                    behavior:
                                                        HitTestBehavior.opaque,
                                                    onTap: _openAuthorProfile,
                                                    child: AccountDisplayName(
                                                      realName:
                                                          _currentComment
                                                              .author
                                                              .fullName,
                                                      nickname:
                                                          _currentComment
                                                              .author
                                                              .profile
                                                              .userName,
                                                      useNickname:
                                                          _currentComment
                                                              .author
                                                              .profile
                                                              .useNickname,
                                                      authorId:
                                                          _currentComment
                                                              .author
                                                              .id,
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 14,
                                                      ),
                                                      softWrap: true,
                                                    ),
                                                  ),
                                                ),
                                                if (widget
                                                        .showReportedIndicator &&
                                                    _currentComment
                                                        .isReported) ...[
                                                  const SizedBox(width: 6),
                                                  _buildReportedBadge(context),
                                                ],
                                              ],
                                            ),
                                          ),

                                          // Popup menu (more button)
                                          if ((widget.allowCommentInteractions &&
                                                  _canDeleteComment) ||
                                              _canReportComment)
                                            Positioned(
                                              top: -15,
                                              right: -15,
                                              child: PopupMenuButton<String>(
                                                padding: EdgeInsets.zero,
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 0,
                                                      minHeight: 0,
                                                    ),
                                                icon: const Icon(
                                                  Icons.more_vert,
                                                  size: 18,
                                                ),
                                                onSelected: (value) {
                                                  if (value == 'delete') {
                                                    _handleDeleteComment();
                                                  } else if (value == 'edit') {
                                                    _handleEditComment();
                                                  } else if (value ==
                                                      'report') {
                                                    _handleReportComment();
                                                  }
                                                },
                                                itemBuilder: (context) {
                                                  final items =
                                                      <
                                                        PopupMenuEntry<String>
                                                      >[];
                                                  if (widget
                                                          .allowCommentInteractions &&
                                                      _canDeleteComment) {
                                                    items.add(
                                                      const PopupMenuItem(
                                                        value: 'edit',
                                                        child: Text('Edit'),
                                                      ),
                                                    );
                                                    items.add(
                                                      PopupMenuItem(
                                                        value: 'delete',
                                                        child: Text(
                                                          'Delete',
                                                          style: TextStyle(
                                                            color:
                                                                AppColors.errorColor(
                                                                  context,
                                                                ),
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                        ),
                                                      ),
                                                    );
                                                  }

                                                  if (_canReportComment) {
                                                    items.add(
                                                      const PopupMenuItem(
                                                        value: 'report',
                                                        child: Text('Report'),
                                                      ),
                                                    );
                                                  }

                                                  return items;
                                                },
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 4),

                                    // Use ClickableMentionText to render mentions as tappable links
                                    ClickableMentionText(
                                      content: _currentComment.content,
                                      mentionedUsers:
                                          _currentComment.mentionedUsers,
                                      isVerified: widget.isVerified,
                                      style: const TextStyle(fontSize: 14),
                                    ),

                                    if (_currentComment.imageFileId != null &&
                                        _currentComment.imageFileId!.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          top: 8.0,
                                        ),
                                        child: AppImage(
                                          containerName: 'user',
                                          fileId: _currentComment.imageFileId!,
                                          width: double.infinity,
                                          height: 200.0,
                                          fit: BoxFit.cover,
                                          shape: ImageShape.roundedRect,
                                          borderRadius: 12.0,
                                          placeholder: const Center(
                                            child: CircularProgressIndicator(),
                                          ),
                                          errorWidget: const Icon(
                                            Icons.broken_image,
                                            size: 40,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ), // Comment bubble container
                              // Reaction emojis display
                              if (_currentComment.reactionCounts.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: 8.0,
                                    top: 8.0,
                                  ),
                                  child: _buildReactionEmojis(),
                                ),

                              /// Action buttons and timestamp
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 8.0,
                                  top: 4.0,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // First row: timestamp, react, reply + trailing reactors
                                    Row(
                                      children: [
                                        Expanded(
                                          child: SingleChildScrollView(
                                            scrollDirection: Axis.horizontal,
                                            child: Row(
                                              children: [
                                                // Timestamp
                                                Text(
                                                  _formatTimestamp(
                                                    _currentComment.createdAt,
                                                  ),
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color:
                                                        AppColors.getTextHint(
                                                          context,
                                                        ),
                                                  ),
                                                ),
                                                const SizedBox(width: 16),
                                                // New Animated Reaction Button
                                                if (widget.isVerified)
                                                  NewAnimatedReactionButton(
                                                    contentId:
                                                        widget.comment.id,
                                                    contentType: 'comment',
                                                    currentReactionId:
                                                        _currentReaction,
                                                    onReactionSelected:
                                                        _handleNewReaction,
                                                    label: 'React',
                                                  ),
                                                if (widget.isVerified)
                                                  const SizedBox(width: 8),
                                                // Reply Link
                                                if (widget.isVerified &&
                                                    widget
                                                        .allowCommentInteractions)
                                                  InkWell(
                                                    onTap: () {
                                                      // A reply to a reply: the
                                                      // sheet knows the thread.
                                                      if (widget.isReply &&
                                                          widget.onReplyRequested !=
                                                              null) {
                                                        widget
                                                            .onReplyRequested!(
                                                          _currentComment,
                                                        );
                                                        return;
                                                      }
                                                      if (widget
                                                              .onReplyRequested !=
                                                          null) {
                                                        final storage =
                                                            CommentStorage();
                                                        storage
                                                            .setRepliesVisible(
                                                              widget.comment.id,
                                                            );
                                                        if (!_showReplies) {
                                                          setState(() {
                                                            _showReplies = true;
                                                          });
                                                        }

                                                        if (_replies
                                                            .isNotEmpty) {
                                                          setState(() {
                                                            _visibleReplies =
                                                                _replies;
                                                          });
                                                        } else if (_currentComment
                                                                    .replyCount >
                                                                0 &&
                                                            !_loadingDetails) {
                                                          _loadCommentDetails();
                                                        }

                                                        widget
                                                            .onReplyRequested!(
                                                          _currentComment,
                                                        );
                                                        return;
                                                      }

                                                      setState(() {
                                                        _showReplyInput =
                                                            !_showReplyInput;
                                                      });
                                                    },
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          4,
                                                        ),
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 8.0,
                                                            vertical: 4.0,
                                                          ),
                                                      child: const Text(
                                                        'Reply',
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          color:
                                                              AppColors.primary,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        if (widget.isReply)
                                          _buildCommentReactorAvatarStack(
                                            compactPlacement: widget.isVerified,
                                            alignTrailing: true,
                                          ),
                                        if (!widget.isReply)
                                          _buildCommentReactorAvatarStack(
                                            alignTrailing: true,
                                          ),
                                      ],
                                    ),
                                    // Second row: view/hide replies button (if has replies)
                                    if (_currentComment.replyCount > 0) ...[
                                      const SizedBox(height: 8),
                                      _loadingDetails
                                          ? Padding(
                                            padding: const EdgeInsets.only(
                                              left: 8.0,
                                            ),
                                            child: SizedBox(
                                              width: 12,
                                              height: 12,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: AppColors.getPrimary(
                                                  context,
                                                ),
                                              ),
                                            ),
                                          )
                                          : GestureDetector(
                                            onTap: () {
                                              final newValue = !_showReplies;
                                              final storage = CommentStorage();
                                              if (newValue) {
                                                storage.setRepliesVisible(
                                                  widget.comment.id,
                                                );
                                              } else {}
                                              setState(() {
                                                _showReplies = newValue;
                                                if (newValue &&
                                                    _replies.isNotEmpty) {
                                                  _updateVisibleReplies();
                                                }
                                                if (_showReplies) {
                                                  _loadingDetails = true;
                                                  if (widget
                                                      .comment
                                                      .replies
                                                      .isNotEmpty) {
                                                    _replies =
                                                        _oldestFirstReplies(
                                                          widget
                                                              .comment
                                                              .replies,
                                                        );
                                                    _updateVisibleReplies();
                                                    _loadingDetails = false;
                                                  } else {
                                                    _loadCommentDetails();
                                                  }
                                                }
                                              });
                                            },
                                            child: Padding(
                                              padding: const EdgeInsets.only(
                                                left: 8.0,
                                                top: 4.0,
                                                bottom: 4.0,
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    _showReplies
                                                        ? Icons
                                                            .keyboard_arrow_up
                                                        : Icons
                                                            .keyboard_arrow_down,
                                                    size: 16,
                                                    color:
                                                        AppColors.getTextSecondary(
                                                          context,
                                                        ),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    _showReplies
                                                        ? 'Hide ${_currentComment.replyCount} ${_currentComment.replyCount == 1 ? 'reply' : 'replies'}'
                                                        : 'View ${_currentComment.replyCount} ${_currentComment.replyCount == 1 ? 'reply' : 'replies'}',
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color:
                                                          AppColors.getTextSecondary(
                                                            context,
                                                          ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (widget.comment.isTemporary)
                      Padding(
                        padding: const EdgeInsets.only(top: 4.0, left: 40.0),
                        child: Text(
                          'Commenting...',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.getTextHint(context),
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                    if (_showReplyInput &&
                        widget.allowCommentInteractions &&
                        widget.onReplyRequested == null)
                      Padding(
                        padding: const EdgeInsets.only(left: 28.0, top: 4.0),
                        child: ReplyInput(
                          postId: widget.postId,
                          parentCommentId: _replyThreadParentId,
                          mentionUser:
                              widget.isReply ? _mentionOfThisAuthor : null,
                          onReplySubmitted: (content, mentionedUserIds) {
                            if (widget.isReply) {
                              // The new reply joins the thread of the comment
                              // this reply hangs from; that comment shows it.
                              setState(() => _showReplyInput = false);
                              context.read<CommentBloc>().add(
                                AddReplyEvent(
                                  postId: widget.postId,
                                  parentCommentId: _replyThreadParentId,
                                  content: content,
                                  mentionedUserIds: mentionedUserIds,
                                ),
                              );
                              return;
                            }
                            final storage = CommentStorage();
                            storage.setRepliesVisible(widget.comment.id);

                            setState(() {
                              _replySubmitted = true;
                              _showReplyInput = false;
                              _showReplies = true;
                              _loadingDetails = true;
                              _visibleReplies = _replies;
                              _currentComment = _currentComment.copyWith(
                                replyCount: _currentComment.replyCount + 1,
                              );
                            });
                            context.read<CommentBloc>().add(
                              AddReplyEvent(
                                postId: widget.postId,
                                parentCommentId: _currentComment.id,
                                content: content,
                                mentionedUserIds: mentionedUserIds,
                              ),
                            );
                          },
                          onCancel: () {
                            setState(() {
                              _showReplyInput = false;
                            });
                          },
                        ),
                      ),
                    if (_showReplies) _buildRepliesSection(),
                  ],
                ),
              ),
    );
  }

  Widget _buildRepliesSection() {
    // If loading, show loading indicator
    if (_loadingDetails) {
      return const Padding(
        padding: EdgeInsets.all(16.0),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
        ),
      );
    }

    // If error, show error message
    if (_hasError) {
      return Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _errorMessage,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.errorColor(context),
                fontStyle: FontStyle.italic,
              ),
            ),
            TextButton(
              onPressed: _loadCommentDetails,
              child: const Text('Try Again'),
            ),
          ],
        ),
      );
    }

    // If no replies, show empty message
    if (_replies.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16.0),
        child: Text(
          'No replies yet',
          style: TextStyle(
            fontSize: 12,
            color: AppColors.getTextHint(context),
            fontStyle: FontStyle.italic,
          ),
        ),
      );
    }

    // Show replies
    return Padding(
      padding: const EdgeInsets.only(left: 8.0, top: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header showing reply count
          Padding(
            padding: const EdgeInsets.only(bottom: 8.0, left: 8.0),
            child: Text(
              _visibleReplies.length == _replies.length
                  ? 'Showing all ${_visibleReplies.length} replies'
                  : 'Showing ${_visibleReplies.length} of ${_replies.length} replies',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.getPrimary(context),
              ),
            ),
          ),

          // List of replies
          ..._visibleReplies.map(
            (reply) => CommentItem(
              key: ValueKey(reply.id),
              comment: reply,
              postId: widget.postId,
              isReply: true,
              isVerified: widget.isVerified,
              allowCommentInteractions: widget.allowCommentInteractions,
              onReplyRequested: widget.onReplyRequested,
              onEdit: widget.onEdit,
              focusCommentId: widget.focusReplyId,
              commentRepository: widget.commentRepository,
              profileRepository: widget.profileRepository,
              reactionRepository: widget.reactionRepository,
              imageRepository: widget.imageRepository,
              onReportCompleted: widget.onReportCompleted,
            ),
          ),
          if (_replies.length > _visibleReplies.length)
            Padding(
              padding: const EdgeInsets.only(left: 8.0, top: 4.0),
              child: TextButton(
                onPressed: _showAllReplies,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8.0,
                    vertical: 4.0,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Builder(
                  builder:
                      (context) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'View ${_replies.length - _visibleReplies.length} more ${_replies.length - _visibleReplies.length == 1 ? 'reply' : 'replies'}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppColors.getPrimary(context),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.keyboard_arrow_down,
                            size: 16,
                            color: AppColors.getPrimary(context),
                          ),
                        ],
                      ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReactionEmojis() {
    if (_currentComment.reactionCounts.isEmpty) {
      return const SizedBox.shrink();
    }

    // Convert reaction IDs to emojis
    final reactionEmojis = <Widget>[];

    _currentComment.reactionCounts.forEach((reactionId, count) {
      if (count > 0) {
        final emoji = _getEmojiForReactionId(reactionId);
        if (emoji.isNotEmpty) {
          reactionEmojis.add(
            GestureDetector(
              onTap:
                  widget.isVerified
                      ? () {
                        // Toggle reaction when tapped
                        if (_currentReaction == reactionId) {
                          // User already has this reaction, remove it
                          _handleNewReaction(widget.comment.id, null);
                        } else {
                          // User doesn't have this reaction or has a different one, add/change it
                          _handleNewReaction(widget.comment.id, reactionId);
                        }
                      }
                      : null,
              child: Builder(
                builder:
                    (context) => Container(
                      margin: const EdgeInsets.only(right: 6.0, bottom: 2.0),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10.0,
                        vertical: 6.0,
                      ),
                      decoration: BoxDecoration(
                        color:
                            _currentReaction == reactionId
                                ? AppColors.getPrimary(
                                  context,
                                ).withValues(alpha: 0.2)
                                : AppColors.getBackground(context),
                        borderRadius: BorderRadius.circular(20.0),
                        border: Border.all(
                          color:
                              _currentReaction == reactionId
                                  ? AppColors.getPrimary(context)
                                  : AppColors.getDivider(context),
                          width: 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.getTextPrimary(
                              context,
                            ).withValues(alpha: 0.1),
                            blurRadius: 2.0,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(emoji, style: const TextStyle(fontSize: 18)),
                          if (count > 1) ...[
                            const SizedBox(width: 4.0),
                            Text(
                              '$count',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color:
                                    _currentReaction == reactionId
                                        ? AppColors.getPrimary(context)
                                        : AppColors.getTextSecondary(context),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
              ),
            ),
          );
        }
      }
    });

    if (reactionEmojis.isEmpty) {
      return const SizedBox.shrink();
    }

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth:
            MediaQuery.sizeOf(context).width - (widget.isReply ? 52.0 : 32.0),
      ),
      child: Wrap(spacing: 4.0, runSpacing: 4.0, children: reactionEmojis),
    );
  }

  Widget _buildCommentReactorAvatarStack({
    bool compactPlacement = false,
    bool alignTrailing = false,
  }) {
    if (_reactorSummaryFuture == null) {
      return const SizedBox.shrink();
    }

    return FutureBuilder<dynamic>(
      future: _reactorSummaryFuture,
      builder: (context, snapshot) {
        final avatars = _extractRecentCommentReactorAvatars(snapshot.data);
        if (avatars.isEmpty) {
          return const SizedBox.shrink();
        }

        const avatarSize = 20.0;
        final step = avatarSize * 0.28;
        final visibleAvatars =
            avatars.length > 3 ? avatars.sublist(0, 3) : avatars;
        final stackWidth = avatarSize + ((visibleAvatars.length - 1) * step);

        return Padding(
          padding: EdgeInsets.only(
            left: alignTrailing ? 0 : (compactPlacement ? 6 : 10),
          ),
          child: Transform.translate(
            offset: const Offset(0, -1),
            child: SizedBox(
              width: stackWidth,
              height: avatarSize,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = 0; i < visibleAvatars.length; i++)
                    Positioned(
                      left: i * step,
                      child: _buildCommentReactorAvatarBubble(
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

  Widget _buildCommentReactorAvatarBubble({
    required _CommentReactorAvatarData avatar,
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
          fontSize: 9.5,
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
        border: Border.all(color: Colors.white, width: 1.1),
      ),
      child: ClipOval(
        child:
            avatar.profilePic.isEmpty
                ? placeholder
                : AppImage(
                  key: ValueKey(
                    'comment_reactor_avatar_${avatar.profilePic}_${avatar.initial}',
                  ),
                  containerName: 'user',
                  fileId: avatar.profilePic,
                  width: size,
                  height: size,
                  shape: ImageShape.circle,
                  enableFullscreenView: false,
                  rendition: 'thumb',
                  placeholder: placeholder,
                  errorWidget: placeholder,
                ),
      ),
    );
  }

  List<_CommentReactorAvatarData> _extractRecentCommentReactorAvatars(
    dynamic data,
  ) {
    final map = _asMap(data);
    if (map == null) return const <_CommentReactorAvatarData>[];

    final reactions = map['reactions'];
    if (reactions is! List) return const <_CommentReactorAvatarData>[];

    final avatars = <_CommentReactorAvatarData>[];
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
        final avatar = _CommentReactorAvatarData(
          profilePic: profilePic,
          initial: initial,
        );
        final dedupeKey = '${avatar.profilePic}|${avatar.initial}';
        if (seenKeys.add(dedupeKey)) {
          avatars.add(avatar);
        }
      }

      if (avatars.length >= 3) break;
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

  String _getEmojiForReactionId(String reactionId) {
    // Map reaction IDs to emojis - these should match your actual reaction IDs
    switch (reactionId.toLowerCase()) {
      case 'like':
      case '967e19b0-69b4-45cb-a667-ebfbb7bf026c': // Like UUID if used
        return '👍';
      case 'love':
      case 'f1f735ad-1e44-451a-8478-cf9caa394e28': // Love UUID if used
        return '❤️';
      case 'funny':
      case 'haha':
      case 'c162fdb4-a46d-42eb-b7d8-98496f270be8': // Funny UUID if used
        return '😂';
      case 'sad':
      case 'f2fba8b1-bf13-4f0f-a618-11594c525c5c': // Sad UUID if used
        return '😢';
      case 'angry':
        return '😡';
      case 'wow':
        return '😮';
      default:
        // If the reactionId doesn't match known patterns, try to find it in available reactions

        return ''; // Return empty string for unknown reactions
    }
  }

  Widget _buildReportedBadge(BuildContext context) {
    final labelColor = const Color.fromRGBO(255, 233, 233, 0.95);
    final border = const Color.fromRGBO(255, 77, 79, 0.7);
    final fill = const Color.fromRGBO(255, 77, 79, 0.18);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.flag_outlined, size: 10, color: labelColor),
          const SizedBox(width: 2),
          Text(
            'Reported',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w600,
              color: labelColor,
            ),
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(DateTime timestamp) {
    final now = DateTime.now();
    final difference = now.difference(timestamp);

    if (difference.inDays > 365) {
      return DateFormat.yMMMd().format(timestamp);
    } else if (difference.inDays > 30) {
      final months = (difference.inDays / 30).floor();
      return '$months ${months == 1 ? 'month' : 'months'} ago';
    } else if (difference.inDays > 0) {
      return '${difference.inDays} ${difference.inDays == 1 ? 'day' : 'days'} ago';
    } else if (difference.inHours > 0) {
      return '${difference.inHours} ${difference.inHours == 1 ? 'hour' : 'hours'} ago';
    } else if (difference.inMinutes > 0) {
      return '${difference.inMinutes} ${difference.inMinutes == 1 ? 'minute' : 'minutes'} ago';
    } else {
      return 'Just now';
    }
  }

  // ReactionType _getCurrentReactionType() {
  //   if (_currentReaction != null && _currentReaction!.isNotEmpty) {
  //     switch (_currentReaction) {
  //       case '967e19b0-69b4-45cb-a667-ebfbb7bf026c':
  //         return ReactionType.like;
  //       case 'f1f735ad-1e44-451a-8478-cf9caa394e28':
  //         return ReactionType.love;
  //       case 'c162fdb4-a46d-42eb-b7d8-98496f270be8':
  //         return ReactionType.haha;
  //       case 'f2fba8b1-bf13-4f0f-a618-11594c525c5c':
  //         return ReactionType.sad;
  //       default:
  //         return ReactionType.none;
  //     }
  //   }
  //   return ReactionType.none;
  // }
}

final class _CommentReactorAvatarData {
  const _CommentReactorAvatarData({
    required this.profilePic,
    required this.initial,
  });

  final String profilePic;
  final String initial;
}

// Extension to capitalize the first letter of a string
extension StringExtension on String {
  String capitalize() {
    return '${this[0].toUpperCase()}${substring(1)}';
  }
}
