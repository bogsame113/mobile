import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/constants/colors.dart';
import '../bloc/comment_bloc.dart';
import '../bloc/comment_event.dart';
import '../bloc/comment_state.dart';
import '../models/comment_model.dart';
import '../repositories/comment_repository.dart';
import '../../profile/repositories/profile_repository.dart';
import '../../reaction/repositories/reaction_repository.dart';
import '../../../shared/image/repositories/image_repository.dart';
import '../utils/comment_storage.dart';
import 'comment_item.dart';
import 'comment_input.dart';

class CommentsBottomSheet extends StatefulWidget {
  final String postId;
  final bool isVerified;
  final ScrollController? scrollController;
  final String? focusCommentId;
  final String? focusReplyId;
  final bool showReportedIndicator;
  final bool allowNewComments;
  final String? disabledMessage;
  final CommentRepository? commentRepository;
  final ProfileRepository? profileRepository;
  final ReactionRepository? reactionRepository;
  final ImageRepository? imageRepository;

  const CommentsBottomSheet({
    super.key,
    required this.postId,
    this.isVerified = false,
    this.scrollController,
    this.focusCommentId,
    this.focusReplyId,
    this.showReportedIndicator = false,
    this.allowNewComments = true,
    this.disabledMessage,
    this.commentRepository,
    this.profileRepository,
    this.reactionRepository,
    this.imageRepository,
  });

  static Future<void> show(
    BuildContext context,
    String postId, {
    bool isVerified = false,
    double initialChildSize = 0.60,
    double minChildSize = 0.25,
    double maxChildSize = 0.95,
    String? focusCommentId,
    String? focusReplyId,
    bool showReportedIndicator = false,
    bool allowNewComments = true,
    String? disabledMessage,
  }) async {
    final minSize = minChildSize.clamp(0.10, 1.00).toDouble();
    final maxSize = maxChildSize.clamp(minSize, 1.00).toDouble();
    final initialSize = initialChildSize.clamp(minSize, maxSize).toDouble();
    final sheetController = DraggableScrollableController();

    try {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true, // Important to make it take up partial screen
        backgroundColor:
            Colors
                .transparent, // Make background transparent for rounded corners
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (BuildContext context) {
          final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
          if (keyboardOpen) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!sheetController.isAttached ||
                  sheetController.size >= maxSize) {
                return;
              }
              sheetController.animateTo(
                maxSize,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
              );
            });
          }
          return DraggableScrollableSheet(
            controller: sheetController,
            initialChildSize: keyboardOpen ? maxSize : initialSize,
            minChildSize: keyboardOpen ? maxSize : minSize,
            maxChildSize: maxSize,
            expand: false,
            builder: (context, scrollController) {
              return CommentsBottomSheet(
                postId: postId,
                isVerified: isVerified,
                scrollController: scrollController,
                focusCommentId: focusCommentId,
                focusReplyId: focusReplyId,
                showReportedIndicator: showReportedIndicator,
                allowNewComments: allowNewComments,
                disabledMessage: disabledMessage,
              );
            },
          );
        },
      );
    } finally {
      sheetController.dispose();
    }
  }

  @override
  State<CommentsBottomSheet> createState() => _CommentsBottomSheetState();
}

class _CommentsBottomSheetState extends State<CommentsBottomSheet> {
  Comment? _editingComment;
  Comment? _replyingToComment;
  // A comment of this user was just added: show the bottom of the list.
  bool _scrollToEndAfterSubmit = false;

  @override
  void initState() {
    super.initState();
    context.read<CommentBloc>().add(
      LoadPostCommentsEvent(postId: widget.postId),
    );
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final controller = widget.scrollController;
      if (!mounted || controller == null || !controller.hasClients) return;
      controller
          .animateTo(
            controller.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          )
          .then((_) {
            // Rows are built lazily, so the end may have moved while scrolling.
            if (!mounted || !controller.hasClients) return;
            final end = controller.position.maxScrollExtent;
            if (controller.offset < end) controller.jumpTo(end);
          });
    });
  }

  void _onEditComment(Comment comment) {
    setState(() {
      _editingComment = comment;
      _replyingToComment = null;
    });
  }

  void _onCancelEdit() {
    setState(() {
      _editingComment = null;
    });
  }

  void _onReplyRequested(Comment comment) {
    if (!widget.allowNewComments) {
      return;
    }

    final storage = CommentStorage();
    storage.setRepliesVisible(comment.id);

    setState(() {
      _replyingToComment = comment;
      _editingComment = null;
    });
  }

  void _onCancelReply() {
    setState(() {
      _replyingToComment = null;
    });
  }

  void _onUpdateSubmitted(
    String content,
    String? imageFileId,
    List<String>? mentionedUserIds,
  ) {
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

  @override
  Widget build(BuildContext context) {
    // Only the two insets that are used: any other change of the media
    // (size, text scale) does not rebuild the sheet and its list.
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final inputBottomInset =
        keyboardInset > 0
            ? keyboardInset
            : MediaQuery.paddingOf(context).bottom;

    return BlocListener<CommentBloc, CommentState>(
      listener: (context, state) {
        if (state is CommentSubmittedState &&
            state.comment.parentCommentId == null &&
            state.comment.postId == widget.postId) {
          _scrollToEndAfterSubmit = true;
        } else if (state is CommentLoadedState &&
            state.postId == widget.postId &&
            _scrollToEndAfterSubmit) {
          _scrollToEndAfterSubmit = false;
          _scrollToEnd();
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
        // Handle CommentUpdatingState - show loading indicator
        if (state is CommentUpdatingState) {
          // Loading indicator is handled by CommentInput's isSubmitting state
        }
      },
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.getCardSurface(context),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: Column(
          children: [
            // Drag handle to make it clear the sheet is draggable
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 8),
              child: Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),

            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _editingComment != null
                        ? 'Edit Comment'
                        : _replyingToComment != null
                        ? 'Reply'
                        : 'Comments',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      if (_editingComment != null) {
                        _onCancelEdit();
                      } else if (_replyingToComment != null) {
                        _onCancelReply();
                      } else {
                        Navigator.pop(context);
                      }
                    },
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
            ),

            const Divider(),

            // Comments list
            Expanded(
              child: BlocBuilder<CommentBloc, CommentState>(
                // Only the states that say what the list shows. The others
                // (submitting, inserted, details loading, reaction and count
                // updates, ...) are for the rows, which listen themselves;
                // building them here replaced the whole list with an empty box
                // and made every row again when the next list arrived.
                buildWhen:
                    (previous, current) =>
                        current is CommentLoadingState ||
                        current is CommentErrorState ||
                        (current is CommentLoadedState &&
                            current.postId == widget.postId),
                builder: (context, state) {
                  // The bloc is shared: a list of another post that is still
                  // its state when the sheet opens is not built, only waited
                  // out until this post's own load starts.
                  if (state is CommentLoadingState ||
                      (state is CommentLoadedState &&
                          state.postId != widget.postId)) {
                    return const Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    );
                  } else if (state is CommentLoadedState) {
                    final comments = state.comments;

                    if (comments.isEmpty) {
                      return Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.chat_bubble_outline,
                              size: 48,
                              color: Colors.grey[300],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'No comments yet',
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    // Show only top-level comments
                    final topLevelComments =
                        comments
                            .where((c) => c.parentCommentId == null)
                            .toList();
                    final uniqueComments = <String, Comment>{};
                    for (final comment in topLevelComments) {
                      uniqueComments.putIfAbsent(comment.id, () => comment);
                    }
                    final displayComments = uniqueComments.values.toList();

                    return ListView.builder(
                      controller:
                          widget
                              .scrollController, // Use the passed scrollController
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: displayComments.length,
                      itemBuilder: (context, index) {
                        final comment = displayComments[index];
                        final navigator = Navigator.of(context);
                        return CommentItem(
                          key: ValueKey(comment.id),
                          comment: comment,
                          postId: widget.postId,
                          isVerified: widget.isVerified,
                          onEdit: _onEditComment,
                          onReplyRequested: _onReplyRequested,
                          focusCommentId: widget.focusCommentId,
                          focusReplyId: widget.focusReplyId,
                          showReportedIndicator: widget.showReportedIndicator,
                          allowCommentInteractions: widget.allowNewComments,
                          commentRepository: widget.commentRepository,
                          profileRepository: widget.profileRepository,
                          reactionRepository: widget.reactionRepository,
                          imageRepository: widget.imageRepository,
                          onReportCompleted: () {
                            if (mounted) {
                              navigator.pop();
                            }
                          },
                        );
                      },
                    );
                  } else if (state is CommentErrorState) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.error_outline,
                            size: 32,
                            color: AppColors.error,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Error loading comments',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey[700],
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              context.read<CommentBloc>().add(
                                LoadPostCommentsEvent(postId: widget.postId),
                              );
                            },
                            child: const Text('Try Again'),
                          ),
                        ],
                      ),
                    );
                  } else {
                    return const SizedBox.shrink();
                  }
                },
              ),
            ),

            if (widget.allowNewComments)
              AnimatedPadding(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                padding: EdgeInsets.only(bottom: inputBottomInset),
                child: CommentInput(
                  postId: widget.postId,
                  validationSnackBarAtTop: true,
                  editingComment: _editingComment,
                  replyingToComment: _replyingToComment,
                  onCancelEdit: _onCancelEdit,
                  onCancelReply: _onCancelReply,
                  onCommentSubmitted: (content, imageFileId, mentionedUserIds) {
                    if (_editingComment != null) {
                      _onUpdateSubmitted(
                        content,
                        imageFileId,
                        mentionedUserIds,
                      );
                      return;
                    }

                    if (_replyingToComment != null) {
                      // A reply to a reply stays in the thread of the comment
                      // it hangs from.
                      final parentCommentId =
                          _replyingToComment!.parentCommentId ??
                          _replyingToComment!.id;
                      final storage = CommentStorage();
                      storage.setRepliesVisible(parentCommentId);

                      context.read<CommentBloc>().add(
                        AddReplyEvent(
                          postId: widget.postId,
                          parentCommentId: parentCommentId,
                          content: content,
                          mentionedUserIds: mentionedUserIds,
                        ),
                      );

                      setState(() {
                        _replyingToComment = null;
                      });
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
              )
            else
              Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, inputBottomInset + 12),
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
                        widget.disabledMessage ??
                            'New comments are unavailable for this post.',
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
        ),
      ),
    );
  }
}
