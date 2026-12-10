import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';

class PendingPostsPage extends StatefulWidget {
  final String groupId;
  final String groupName;
  final PostRepository postRepository;
  final GroupRepository groupRepository;

  PendingPostsPage({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.postRepository,
    GroupRepository? groupRepository,
  }) : groupRepository = groupRepository ?? GroupRepository();

  @override
  State<PendingPostsPage> createState() => _PendingPostsPageState();
}

class _PendingPostsPageState extends State<PendingPostsPage> {
  List<Post> _posts = [];
  bool _isLoading = true;
  String? _error;
  bool _hasNextPage = false;
  int _currentPage = 1;
  bool _isLoadingMore = false;
  final Set<String> _processingPostIds = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool reset = true}) async {
    if (reset) {
      setState(() {
        _isLoading = true;
        _error = null;
        _currentPage = 1;
      });
    } else {
      setState(() => _isLoadingMore = true);
    }

    try {
      final response = await widget.postRepository.getPendingGroupPosts(
        widget.groupId,
        pageNumber: reset ? 1 : _currentPage,
        pageSize: 20,
      );
      setState(() {
        if (reset) {
          _posts = response.items;
        } else {
          _posts = [..._posts, ...response.items];
        }
        _hasNextPage = response.hasNextPage;
        _currentPage = (reset ? 1 : _currentPage) + 1;
        _isLoading = false;
        _isLoadingMore = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _isLoading = false;
        _isLoadingMore = false;
      });
    }
  }

  Future<void> _approve(Post post) async {
    if (_processingPostIds.contains(post.id)) return;
    setState(() => _processingPostIds.add(post.id));
    try {
      await widget.postRepository.approvePost(post.id);
      await _recordAudit(
        actionType: 'post_approved',
        post: post,
        previousValue: 'pending',
        newValue: 'approved',
      );
      setState(() {
        _posts.removeWhere((p) => p.id == post.id);
        _processingPostIds.remove(post.id);
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Post approved and published.',
              style: TextStyle(color: AppColors.getOnPrimary(context)),
            ),
            backgroundColor: AppColors.getPrimary(context),
          ),
        );
      }
    } catch (e) {
      setState(() => _processingPostIds.remove(post.id));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to approve: $e'),
            backgroundColor: AppColors.errorColor(context),
          ),
        );
      }
    }
  }

  Future<void> _reject(Post post) async {
    if (_processingPostIds.contains(post.id)) return;
    setState(() => _processingPostIds.add(post.id));
    try {
      await widget.postRepository.rejectPost(post.id);
      await _recordAudit(
        actionType: 'post_rejected',
        post: post,
        previousValue: 'pending',
        newValue: 'rejected',
      );
      setState(() {
        _posts.removeWhere((p) => p.id == post.id);
        _processingPostIds.remove(post.id);
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Post declined.'),
            backgroundColor: Colors.orange.shade700,
          ),
        );
      }
    } catch (e) {
      setState(() => _processingPostIds.remove(post.id));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to decline: $e'),
            backgroundColor: AppColors.errorColor(context),
          ),
        );
      }
    }
  }

  Future<void> _recordAudit({
    required String actionType,
    required Post post,
    String? previousValue,
    String? newValue,
  }) async {
    try {
      final title = post.title.trim();
      final content = post.content.trim();
      await widget.groupRepository.recordCommunityModerationAction(
        groupId: widget.groupId,
        actionType: actionType,
        targetId: post.id,
        targetUserId: post.author.id,
        previousValue: previousValue,
        newValue: newValue,
        metadata: {
          if (title.isNotEmpty) 'postTitle': title,
          if (title.isEmpty && content.isNotEmpty)
            'postTitle':
                content.length > 80 ? '${content.substring(0, 80)}...' : content,
        },
      );
    } catch (_) {
      // Audit writes are best-effort from the client after moderation succeeds.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(
        backgroundColor: AppColors.getSurface(context),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pending Posts',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            Text(
              widget.groupName,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.getTextSecondary(context),
              ),
            ),
          ],
        ),
        iconTheme: IconThemeData(color: AppColors.getTextPrimary(context)),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: AppColors.getPrimary(context)),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 48,
                  color: AppColors.getTextSecondary(context)),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.getTextSecondary(context)),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => _load(),
                child: const Text('Try Again'),
              ),
            ],
          ),
        ),
      );
    }

    if (_posts.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_outline, size: 64,
                color: AppColors.getPrimary(context).withValues(alpha: 0.5)),
            const SizedBox(height: 16),
            Text(
              'No pending posts',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'All member posts are approved.',
              style: TextStyle(color: AppColors.getTextSecondary(context)),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(),
      color: AppColors.getPrimary(context),
      child: ListView.builder(
        itemCount: _posts.length + (_hasNextPage ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == _posts.length) {
            if (!_isLoadingMore) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _load(reset: false);
              });
            }
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: CircularProgressIndicator(
                    color: AppColors.getPrimary(context)),
              ),
            );
          }

          final post = _posts[index];
          final isProcessing = _processingPostIds.contains(post.id);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Full PostCard with interactions hidden
              PostCard(
                post: post,
                showInteractions: false,
                showGroupHeader: false,
                showFullContentByDefault: true,
              ),

              // Approve / Decline action row
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: isProcessing
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: AppColors.getPrimary(context),
                            ),
                          ),
                        ),
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _reject(post),
                              icon: const Icon(Icons.close, size: 18),
                              label: const Text('Decline'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.errorColor(context),
                                side: BorderSide(
                                    color: AppColors.errorColor(context)),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => _approve(post),
                              icon: const Icon(Icons.check, size: 18),
                              label: const Text('Approve'),
                              style: AppButtonStyles.primary(context).merge(FilledButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                              )),
                            ),
                          ),
                        ],
                      ),
              ),

              // Divider between posts
              Divider(
                height: 8,
                thickness: 8,
                color: AppColors.getBackground(context),
              ),
            ],
          );
        },
      ),
    );
  }
}
