import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/constants/colors.dart';
import '../bloc/comment_bloc.dart';
import '../bloc/comment_event.dart';
import '../bloc/comment_state.dart';
import '../models/comment_model.dart';
import 'comment_item.dart';
import 'comment_input.dart';

class CommentsWidget extends StatefulWidget {
  final String postId;

  const CommentsWidget({super.key, required this.postId});

  @override
  State<CommentsWidget> createState() => _CommentsWidgetState();
}

class _CommentsWidgetState extends State<CommentsWidget> {
  List<Comment> _topLevelComments = [];
  Comment? _editingComment;
  final ScrollController _scrollController = ScrollController();
  // A comment of this user was just added: show the bottom of the list.
  bool _scrollToEndAfterSubmit = false;

  @override
  void initState() {
    super.initState();
    // Load comments when widget is built
    context.read<CommentBloc>().add(
      LoadPostCommentsEvent(postId: widget.postId),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController
          .animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          )
          .then((_) {
            // Rows are built lazily, so the end may have moved while scrolling.
            if (!mounted || !_scrollController.hasClients) return;
            final end = _scrollController.position.maxScrollExtent;
            if (_scrollController.offset < end) _scrollController.jumpTo(end);
          });
    });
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
    return Scaffold(
      appBar: AppBar(
        // backgroundColor removed - let theme handle it automatically
        title: Text(
          _editingComment != null ? 'Edit Comment' : 'Comments',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (_editingComment != null) {
              _onCancelEdit();
            } else {
              Navigator.pop(context);
            }
          },
        ),
      ),
      body: BlocListener<CommentBloc, CommentState>(
        listener: (context, state) {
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
        },
        child: Column(
          children: [
            // Comments list with granular updates
            Expanded(
              child: BlocConsumer<CommentBloc, CommentState>(
                listener: (context, state) {
                  if (state is CommentSubmittedState &&
                      state.comment.parentCommentId == null &&
                      state.comment.postId == widget.postId) {
                    _scrollToEndAfterSubmit = true;
                  }
                  // ONLY handle CommentLoadedState - exactly like delete does
                  if (state is CommentLoadedState &&
                      state.postId == widget.postId) {
                    final newTopLevelComments =
                        state.comments
                            .where((c) => c.parentCommentId == null)
                            .toList();
                    final uniqueComments = <String, Comment>{};
                    for (final comment in newTopLevelComments) {
                      uniqueComments.putIfAbsent(comment.id, () => comment);
                    }

                    setState(() {
                      _topLevelComments = uniqueComments.values.toList();
                    });
                    if (_scrollToEndAfterSubmit) {
                      _scrollToEndAfterSubmit = false;
                      _scrollToEnd();
                    }
                  }
                },
                builder: (context, state) {
                  if (state is CommentLoadingState &&
                      _topLevelComments.isEmpty) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (_topLevelComments.isEmpty &&
                      state is! CommentLoadingState) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.chat_bubble_outline,
                            size: 64,
                            color: Colors.grey[300],
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'No comments yet',
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.grey[600],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Be the first to comment',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey[500],
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  if (state is CommentErrorState && _topLevelComments.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.error_outline,
                            size: 48,
                            color: AppColors.error,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Error loading comments',
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.grey[700],
                            ),
                          ),
                          const SizedBox(height: 8),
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
                  }

                  return ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.only(bottom: 16),
                    itemCount: _topLevelComments.length,
                    itemBuilder: (context, index) {
                      return CommentItem(
                        key: ValueKey(_topLevelComments[index].id),
                        comment: _topLevelComments[index],
                        postId: widget.postId,
                        onEdit: _onEditComment,
                      );
                    },
                  );
                },
              ),
            ),

            // Comment input at the bottom
            CommentInput(
              postId: widget.postId,
              editingComment: _editingComment,
              onCancelEdit: _onCancelEdit,
              onCommentSubmitted:
                  _editingComment != null
                      ? _onUpdateSubmitted
                      : (content, imageFileId, mentionedUserIds) {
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
          ],
        ),
      ),
    );
  }
}
