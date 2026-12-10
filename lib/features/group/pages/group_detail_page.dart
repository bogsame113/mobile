// ignore_for_file: use_build_context_synchronously

import 'dart:io';
import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:veryfyd/core/utils/pulse_animation.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/utils/auth_capability_helper.dart';
import 'package:veryfyd/features/connection/models/connection_list_model.dart';
import 'package:veryfyd/features/connection/services/connections_cache.dart';
// import 'package:veryfyd/features/connection/pages/invite_links_manage_page.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/models/group_top_member_model.dart';
import 'package:veryfyd/features/group/pages/community_audit_log_page.dart';
import 'package:veryfyd/features/group/pages/community_analytics_page.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/features/group/utils/group_reputation.dart';
import 'package:veryfyd/features/group/widgets/ranked_members_sheet.dart';
import 'package:veryfyd/features/group/widgets/top_contributions_section.dart';
import 'package:veryfyd/features/group/widgets/top_members_strip.dart';
import 'package:veryfyd/features/group/pages/pending_posts_page.dart';
import 'package:veryfyd/features/post/bloc/post_creation_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_creation_state.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/pages/create_post_page.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/features/profile/repositories/verification_repository.dart';
import 'package:veryfyd/shared/image-picker/repositories/image_picker_repository.dart';
import 'package:veryfyd/shared/image-picker/services/custom_media_picker_service.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';
import 'package:veryfyd/shared/controllers/profanity_highlight_controller.dart';
import 'package:veryfyd/shared/widgets/report_bottom_sheet.dart';

class GroupDetailPage extends StatefulWidget {
  final Group group;

  /// When true, the Pending Join Requests sheet opens automatically after
  /// the page finishes its initial load. Used when navigating from a
  /// community-join notification.
  final bool openPendingJoinRequestsOnLoad;
  final bool openPendingPostsOnLoad;

  const GroupDetailPage({
    super.key,
    required this.group,
    this.openPendingJoinRequestsOnLoad = false,
    this.openPendingPostsOnLoad = false,
  });

  @override
  State<GroupDetailPage> createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends State<GroupDetailPage>
    with SingleTickerProviderStateMixin {
  static const int _pageSize = 10;

  final GroupRepository _groupRepository = GroupRepository();
  final ProfileRepository _profileRepository = ProfileRepository();
  final VerificationRepository _verificationRepository =
      VerificationRepository();

  List<GroupTopMember> _topMembers = const <GroupTopMember>[];
  Map<String, bool> _verifiedById = const <String, bool>{};
  List<Post> _topContributions = const <Post>[];
  final ApiClient _apiClient = GetIt.instance<ApiClient>();
  final ScrollController _scrollController = ScrollController();
  late final AnimationController _scrollToTopArrowController;
  bool _showScrollToTopArrow = false;
  static const double _scrollToTopRevealOffset = 280;
  static const Color _scrollToTopAccent = Color(0xFFF6CF4A);
  final List<Post> _posts = <Post>[];

  late Group _group;
  bool _isLoadingInitial = true;
  bool _isLoadingMore = false;
  bool _hasNextPage = false;
  int _currentPage = 1;
  String? _errorMessage;
  bool _isLoadingConnections = false;
  bool _hasLoadedConnections = false;
  List<Connection> _connections = const <Connection>[];
  bool _isLeavingGroup = false;
  bool _isJoiningGroup = false;
  bool _isCancellingRequest = false;
  bool _isDescriptionExpanded = false;
  bool _hasModerationMembers = false;

  // Pending posts (only populated for users who can moderate the community)
  final List<Post> _pendingPosts = [];
  int _pendingPostsTotal = 0;
  final Set<String> _processingPendingPostIds = {};

  static const String _menuCreatePost = 'create_post';
  static const String _menuEditGroup = 'edit_group';
  static const String _menuInviteConnections = 'invite_connections';
  // static const String _menuInviteViaLink = 'invite_via_link';
  static const String _menuLeaveGroup = 'leave_group';
  static const String _menuDeleteGroup = 'delete_group';
  static const String _menuPendingPosts = 'pending_posts';
  static const String _menuJoinGroup = 'join_group';
  static const String _menuCancelJoinRequest = 'cancel_join_request';
  static const String _menuPendingJoinRequests = 'pending_join_requests';
  static const String _menuAnalytics = 'analytics';
  static const String _menuAuditLog = 'audit_log';
  static const String _menuReportGroup = 'report_group';

  bool get _canCreatePosts => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canCreatePosts,
  );

  Color _primaryActionForeground(BuildContext context) {
    return ThemeData.estimateBrightnessForColor(
              AppColors.getPrimary(context),
            ) ==
            Brightness.dark
        ? Colors.white
        : Colors.black87;
  }

  bool get _canManageGroups => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canCreateGroups,
  );

  bool get _canInviteUsers => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canInviteOtherUsers,
  );

  bool get _canViewGroups => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canViewNetworksAndGroups,
  );

  bool get _canJoinGroup => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canJoinGroup,
  );

  @override
  void initState() {
    super.initState();
    _group = widget.group;
    _scrollToTopArrowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _scrollController.addListener(_onScroll);
    if (_canViewGroups) {
      _loadGroupData(reset: true);
    } else {
      _isLoadingInitial = false;
    }
    if (_group.canAdministrate && _canInviteUsers) {
      _loadConnections();
    }
    if (widget.openPendingJoinRequestsOnLoad && _group.canAdministrate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openPendingJoinRequestsSheet();
      });
    }
    if (widget.openPendingPostsOnLoad && _group.canAdministrate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openPendingPostsPage();
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _scrollToTopArrowController.dispose();
    super.dispose();
  }

  Future<GroupTopMembersResponse?> _loadTopMembersSafe(String groupId) async {
    try {
      return await _groupRepository.getGroupTopMembers(
        groupId: groupId,
        limit: 10,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadGroupData({required bool reset}) async {
    if (!_canViewGroups) {
      if (mounted) {
        setState(() {
          _isLoadingInitial = false;
          _isLoadingMore = false;
          _errorMessage = null;
          _posts.clear();
        });
      }
      return;
    }

    if (_isLoadingMore) {
      return;
    }

    if (reset) {
      setState(() {
        _isLoadingInitial = true;
        _errorMessage = null;
      });
    } else {
      setState(() {
        _isLoadingMore = true;
      });
    }

    final nextPage = reset ? 1 : _currentPage + 1;

    // Skip posts fetch for non-members of private/invite-only communities — the
    // backend enforces this too, but we avoid the redundant round-trip here.
    final bool canViewPosts = _group.isJoined || _group.isPublic;
    final emptyPostsResponse = PaginatedPostsResponse(
      items: const <Post>[],
      currentPage: nextPage,
      pageSize: _pageSize,
      totalCount: 0,
      totalPages: 0,
      hasPreviousPage: false,
      hasNextPage: false,
    );

    final emptyPendingPostsResponse = PaginatedPostsResponse(
      items: const <Post>[],
      currentPage: 1,
      pageSize: 20,
      totalCount: 0,
      totalPages: 0,
      hasPreviousPage: false,
      hasNextPage: false,
    );

    try {
      final results = await Future.wait<dynamic>([
        _groupRepository.getGroupById(_group.id),
        canViewPosts
            ? _groupRepository.getGroupPosts(
              groupId: _group.id,
              pageNumber: nextPage,
              pageSize: _pageSize,
              includeHidden: _group.canModerate,
            )
            : Future<PaginatedPostsResponse>.value(emptyPostsResponse),
        reset
            ? _loadTopMembersSafe(_group.id)
            : Future<GroupTopMembersResponse?>.value(null),
        reset
            ? _groupRepository
                .getGroupMembers(
                  groupId: _group.id,
                  pageNumber: 1,
                  pageSize: 50,
                )
                .catchError(
                  (_) => const PaginatedGroupMembersResponse(
                    items: [],
                    currentPage: 1,
                    pageSize: 50,
                    totalCount: 0,
                    totalPages: 0,
                    hasPreviousPage: false,
                    hasNextPage: false,
                  ),
                )
            : Future<PaginatedGroupMembersResponse>.value(
              const PaginatedGroupMembersResponse(
                items: [],
                currentPage: 1,
                pageSize: 50,
                totalCount: 0,
                totalPages: 0,
                hasPreviousPage: false,
                hasNextPage: false,
              ),
            ),
        // Fetch pending posts on initial load for moderators/admins
        reset && _group.canModerate
            ? PostRepository()
                .getPendingGroupPosts(_group.id, pageNumber: 1, pageSize: 20)
                .catchError((_) => emptyPendingPostsResponse)
            : Future<PaginatedPostsResponse>.value(emptyPendingPostsResponse),
      ]);

      final freshGroup = results[0] as Group;
      final postsResponse = results[1] as PaginatedPostsResponse;
      final topMembersResponse = results[2] as GroupTopMembersResponse?;
      final membersResponse = results[3] as PaginatedGroupMembersResponse;
      final pendingPostsResponse = results[4] as PaginatedPostsResponse;

      // Check if any non-creator member has admin or moderator role
      final hasModerationMembers = membersResponse.items.any(
        (m) =>
            !m.isCreator &&
            (CommunityRole.fromString(m.role) == CommunityRole.admin ||
                CommunityRole.fromString(m.role) == CommunityRole.moderator),
      );

      final mergedPosts =
          reset
              ? postsResponse.items
              : <Post>[..._posts, ...postsResponse.items];

      final nextTopMembers =
          reset
              ? (topMembersResponse?.members ?? const <GroupTopMember>[])
              : _topMembers;

      final topMemberIds = nextTopMembers.map((m) => m.userId).toSet();
      final pinned = GroupReputation.selectTopContributions(
        posts: mergedPosts.where((post) => !post.isHiddenInCommunity).toList(),
        topMemberIds: topMemberIds,
      );

      final displayedIds =
          <String>{
            ...nextTopMembers.take(3).map((m) => m.userId),
            ...pinned.map((p) => p.author.id),
          }.toList();
      final verified =
          displayedIds.isEmpty
              ? <String, bool>{}
              : await _verificationRepository.getBulkVerification(displayedIds);

      if (!mounted) {
        return;
      }

      setState(() {
        _group = freshGroup;
        if (reset) {
          _posts
            ..clear()
            ..addAll(postsResponse.items);
          _pendingPosts
            ..clear()
            ..addAll(pendingPostsResponse.items);
          _pendingPostsTotal = pendingPostsResponse.totalCount;
          _processingPendingPostIds.clear();
        } else {
          _posts.addAll(postsResponse.items);
        }
        _topMembers = nextTopMembers;
        _verifiedById = verified;
        _topContributions = pinned;
        _currentPage = postsResponse.currentPage;
        _hasNextPage = postsResponse.hasNextPage;
        if (reset) _hasModerationMembers = hasModerationMembers;
        _isLoadingInitial = false;
        _isLoadingMore = false;
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isLoadingInitial = false;
        _isLoadingMore = false;
        _errorMessage = error.toString();
      });
    }
  }

  Future<void> _refresh() async {
    if (!_canViewGroups) {
      return;
    }

    await _loadGroupData(reset: true);
    if (_group.canAdministrate && _canInviteUsers) {
      await _loadConnections(forceReload: true);
    }
  }

  void _handlePostDeleted(String postId) {
    final trimmedPostId = postId.trim();
    if (trimmedPostId.isEmpty) return;

    // Remove immediately for instant visual feedback. Do NOT call _refresh()
    // here — onPostDeleted fires before the delete API starts, so a server
    // fetch at this point would bring the post back. The local removal is
    // sufficient; the list will be accurate the next time the page loads.
    if (mounted) {
      setState(() {
        _posts.removeWhere((post) => post.id.trim() == trimmedPostId);
      });
    }
  }

  bool _canModerateCommunityPost(Post post) {
    if (!_group.canModerate) return false;

    final actorRole =
        _group.isCreator ? CommunityRole.creator : _group.currentUserRole;
    if (actorRole != CommunityRole.moderator) {
      return true;
    }

    final authorRole = CommunityRole.fromString(post.authorCommunityRole);
    return authorRole != CommunityRole.creator &&
        authorRole != CommunityRole.admin;
  }

  void _replacePost(Post updatedPost) {
    final index = _posts.indexWhere((post) => post.id == updatedPost.id);
    if (index == -1) return;

    setState(() {
      _posts[index] = updatedPost;
      _sortCommunityPosts(_posts);
      _topContributions = GroupReputation.selectTopContributions(
        posts: _posts.where((post) => !post.isHiddenInCommunity).toList(),
        topMemberIds: _topMembers.map((member) => member.userId).toSet(),
      );
    });
  }

  Future<void> _recordCommunityModerationAudit({
    required String actionType,
    required Post post,
    String? previousValue,
    String? newValue,
  }) async {
    try {
      final title = post.title.trim();
      final content = post.content.trim();
      await _groupRepository.recordCommunityModerationAction(
        groupId: _group.id,
        actionType: actionType,
        targetId: post.id,
        targetUserId: post.author.id,
        previousValue: previousValue,
        newValue: newValue,
        metadata: {
          if (title.isNotEmpty) 'postTitle': title,
          if (title.isEmpty && content.isNotEmpty)
            'postTitle':
                content.length > 80
                    ? '${content.substring(0, 80)}...'
                    : content,
        },
      );
    } catch (_) {
      // Audit writes should not undo a moderation action that already succeeded.
    }
  }

  void _sortCommunityPosts(List<Post> posts) {
    posts.sort((a, b) {
      if (a.isPinned != b.isPinned) {
        return b.isPinned ? 1 : -1;
      }

      final aDate = a.isPinned ? (a.pinnedAt ?? a.publishedAt) : a.publishedAt;
      final bDate = b.isPinned ? (b.pinnedAt ?? b.publishedAt) : b.publishedAt;
      return bDate.compareTo(aDate);
    });
  }

  Future<void> _toggleCommunityPostVisibility(Post post, bool hide) async {
    try {
      final repository = PostRepository();
      if (hide) {
        await repository.hidePost(post.id);
      } else {
        await repository.showPost(post.id);
      }
      await _recordCommunityModerationAudit(
        actionType: hide ? 'post_hidden' : 'post_shown',
        post: post,
        previousValue: hide ? 'visible' : 'hidden',
        newValue: hide ? 'hidden' : 'visible',
      );

      if (!mounted) return;
      _replacePost(
        post.copyWith(approvalStatus: hide ? 'rejected' : 'approved'),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            hide
                ? 'Post hidden from the community.'
                : 'Post shown in the community.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            hide ? 'Failed to hide post: $e' : 'Failed to show post: $e',
          ),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    }
  }

  Future<void> _deleteCommunityPost(Post post) async {
    // PostBloc outlives this page: read it now so the event still reaches it
    // if the page is closed while the DELETE is in flight.
    final postBloc = context.read<PostBloc>();
    try {
      await PostRepository().deletePost(post.id);
      // The delete bypassed PostBloc, so tell it: the home feed drops the
      // post and keeps it out of later pages (#2559).
      postBloc.add(PostDeletedExternallyEvent(postId: post.id));
      await _recordCommunityModerationAudit(
        actionType: 'post_deleted',
        post: post,
      );

      if (!mounted) return;
      _handlePostDeleted(post.id);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Post deleted from the community.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to delete post: $e'),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    }
  }

  Future<void> _toggleCommunityPostComments(Post post, bool enabled) async {
    try {
      await PostRepository().setPostCommentsEnabled(post.id, enabled);
      await _recordCommunityModerationAudit(
        actionType: enabled ? 'comments_enabled' : 'comments_disabled',
        post: post,
        previousValue: (!enabled).toString(),
        newValue: enabled.toString(),
      );

      if (!mounted) return;
      _replacePost(post.copyWith(commentsEnabled: enabled));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enabled ? 'Comments turned on.' : 'Comments turned off.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update comments: $e'),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    }
  }

  Future<void> _toggleCommunityPostLock(Post post, bool locked) async {
    try {
      await PostRepository().setPostLocked(post.id, locked);
      await _recordCommunityModerationAudit(
        actionType: locked ? 'post_locked' : 'post_unlocked',
        post: post,
        previousValue: (!locked).toString(),
        newValue: locked.toString(),
      );

      if (!mounted) return;
      _replacePost(post.copyWith(isLocked: locked));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(locked ? 'Post locked.' : 'Post unlocked.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update lock state: $e'),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    }
  }

  Future<void> _toggleCommunityPostPin(Post post, bool pinned) async {
    try {
      final pinState = await PostRepository().setCommunityPostPinned(
        post.id,
        pinned,
      );
      await _recordCommunityModerationAudit(
        actionType: pinState.isPinned ? 'post_pinned' : 'post_unpinned',
        post: post,
        previousValue: (!pinState.isPinned).toString(),
        newValue: pinState.isPinned.toString(),
      );

      if (!mounted) return;
      _replacePost(
        post.copyWith(
          isPinned: pinState.isPinned,
          pinnedAt: pinState.pinnedAt ?? post.pinnedAt,
        ),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(pinState.isPinned ? 'Post pinned.' : 'Post unpinned.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update pin: $e'),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;

    final pixels = _scrollController.position.pixels;
    final shouldShow = pixels > _scrollToTopRevealOffset;
    if (shouldShow != _showScrollToTopArrow && mounted) {
      setState(() {
        _showScrollToTopArrow = shouldShow;
        _scrollToTopArrowController.pulseWhile(shouldShow);
      });
    }

    if (_isLoadingInitial || _isLoadingMore || !_hasNextPage) return;
    if (pixels >= _scrollController.position.maxScrollExtent - 240) {
      _loadGroupData(reset: false);
    }
  }

  Widget _buildScrollToTopButton() {
    final safeBottomInset = MediaQuery.of(context).padding.bottom;
    return Positioned(
      right: 14,
      bottom: safeBottomInset + 84,
      child: IgnorePointer(
        ignoring: !_showScrollToTopArrow,
        child: AnimatedSlide(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          offset: _showScrollToTopArrow ? Offset.zero : const Offset(0, 0.2),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: _showScrollToTopArrow ? 1.0 : 0.0,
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
                  onTap: () {
                    if (_scrollController.hasClients) {
                      _scrollController.animateTo(
                        0,
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeInOut,
                      );
                    }
                  },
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
                                  _scrollToTopAccent.withValues(alpha: 0.28),
                                  _scrollToTopAccent.withValues(alpha: 0.0),
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: _scrollToTopAccent.withValues(
                                    alpha: 0.18,
                                  ),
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
                              color: _scrollToTopAccent,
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
                                color: _scrollToTopAccent.withValues(
                                  alpha: 0.94,
                                ),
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
    );
  }

  Widget _buildCreatePostButton(BuildContext context) {
    const buttonSize = 56.0;
    return BlocBuilder<PostCreationBloc, PostCreationState>(
      buildWhen: (previous, current) {
        final prevInProgress = previous is PostCreationInProgress;
        final currInProgress = current is PostCreationInProgress;
        if (prevInProgress != currInProgress) return true;
        if (previous is PostCreationInProgress &&
            current is PostCreationInProgress) {
          return previous.progress != current.progress ||
              previous.stage != current.stage;
        }
        return false;
      },
      builder: (context, creationState) {
        final inProgress = creationState is PostCreationInProgress;
        final progressValue =
            creationState is PostCreationInProgress &&
                    creationState.stage == PostCreationStage.uploadingMedia
                ? creationState.progress
                : creationState is PostCreationInProgress &&
                    creationState.stage == PostCreationStage.creatingPost
                ? 1.0
                : creationState is PostCreationInProgress
                ? 0.0
                : null;
        final progressText =
            progressValue != null
                ? '${(progressValue * 100).clamp(0, 100).toStringAsFixed(0)}%'
                : '';

        return Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            overlayColor: AppButtonStyles.overlay,
            onTap: inProgress ? null : _openCreateGroupPost,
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
                    color: AppColors.getPrimary(context).withValues(alpha: 0.4),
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
                                value: progressValue,
                                strokeWidth: 4,
                                strokeAlign:
                                    CircularProgressIndicator.strokeAlignInside,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  AppButtonStyles.foreground,
                                ),
                                backgroundColor: AppButtonStyles.foreground
                                    .withValues(alpha: 0.20),
                              ),
                            ),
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
        );
      },
    );
  }

  Future<void> _openCreateGroupPost() async {
    if (!_canCreatePosts) {
      AuthCapabilityHelper.showLevelRestrictionDialog(
        context,
        message:
            'Your account does not currently allow creating community posts.',
      );
      return;
    }

    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder:
            (_) => CreatePostPage(
              groupId: _group.id,
              groupName: _group.name,
              groupCoverPhotoFileId:
                  _group.coverPhotoUrl.trim().isNotEmpty
                      ? _group.coverPhotoUrl
                      : null,
              titleText: 'Create Community Post',
              submitLabel: 'Post to Community',
            ),
      ),
    );

    if (result == CreatePostPage.startedResult && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Posting to community in the background.',
            style: TextStyle(color: AppColors.getOnPrimary(context)),
          ),
          backgroundColor: AppColors.getPrimary(context),
        ),
      );
    }
  }

  Future<void> _loadConnections({bool forceReload = false}) async {
    if (!_canViewGroups || !_canInviteUsers) {
      return;
    }

    if (_isLoadingConnections || (_hasLoadedConnections && !forceReload)) {
      return;
    }

    setState(() {
      _isLoadingConnections = true;
    });

    try {
      // The same first 100 as before, from the shared list.
      final all = await ConnectionsCache.instance.ensureLoaded();
      final seenUserIds = <String>{};
      final visibleConnections =
          all.take(100).where((connection) {
              final userId = connection.userId.trim();
              if (userId.isEmpty || connection.shouldBeHidden) {
                return false;
              }

              return seenUserIds.add(userId);
            }).toList()
            ..sort(
              (left, right) => left.fullName.trim().toLowerCase().compareTo(
                right.fullName.trim().toLowerCase(),
              ),
            );

      if (!mounted) {
        return;
      }

      setState(() {
        _connections = visibleConnections;
        _isLoadingConnections = false;
        _hasLoadedConnections = true;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isLoadingConnections = false;
        _hasLoadedConnections = false;
      });
    }
  }

  Future<void> _openInviteMembersSheet() async {
    if (!_group.canAdministrate) {
      return;
    }

    if (!_canInviteUsers) {
      AuthCapabilityHelper.showLevelRestrictionDialog(
        context,
        message: 'Your account does not currently allow inviting users.',
      );
      return;
    }

    if (!_hasLoadedConnections) {
      await _loadConnections(forceReload: true);
    }

    if (!mounted) {
      return;
    }

    if (_isLoadingConnections) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Loading your connections. Please try again.'),
          backgroundColor: AppColors.getTextSecondary(context),
        ),
      );
      return;
    }

    if (!_hasLoadedConnections) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Unable to load your connections right now. Please try again.',
          ),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
      return;
    }

    if (_connections.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'No connected users are available to invite yet.',
          ),
          backgroundColor: AppColors.getTextSecondary(context),
        ),
      );
      return;
    }

    final TextEditingController searchController = TextEditingController();
    final Set<String> selectedUserIds = <String>{};
    var isSubmitting = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.getBackground(context),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, modalSetState) {
            final query = searchController.text.trim().toLowerCase();
            final filteredConnections =
                _connections.where((connection) {
                  final fullName = connection.fullName.trim().toLowerCase();
                  final userName = connection.userName.trim().toLowerCase();
                  final email = connection.email.trim().toLowerCase();

                  return query.isEmpty ||
                      fullName.contains(query) ||
                      userName.contains(query) ||
                      email.contains(query);
                }).toList();

            final selectedConnections =
                _connections
                    .where(
                      (connection) =>
                          selectedUserIds.contains(connection.userId),
                    )
                    .toList();

            Future<void> submitInvites() async {
              if (isSubmitting || selectedUserIds.isEmpty) {
                return;
              }

              modalSetState(() {
                isSubmitting = true;
              });

              try {
                final invitedCount = await _groupRepository.inviteMembers(
                  groupId: _group.id,
                  userIds: selectedUserIds.toList(growable: false),
                );

                if (!mounted) {
                  return;
                }

                Navigator.of(sheetContext).pop();
                await _loadConnections(forceReload: true);
                await _loadGroupData(reset: true);

                if (!mounted) {
                  return;
                }

                final message =
                    invitedCount > 0
                        ? '$invitedCount ${invitedCount == 1 ? 'connection was' : 'connections were'} invited.'
                        : 'Those connections were already invited or already in the community.';
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      message,
                      style: TextStyle(color: AppColors.getOnPrimary(context)),
                    ),
                    backgroundColor: AppColors.getPrimary(context),
                  ),
                );
              } catch (error) {
                if (!mounted) {
                  return;
                }

                modalSetState(() {
                  isSubmitting = false;
                });

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(error.toString()),
                    backgroundColor: AppColors.errorColor(context),
                  ),
                );
              }
            }

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  top: 16,
                  bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Invite Connections',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppColors.getTextPrimary(context),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed:
                              isSubmitting
                                  ? null
                                  : () => Navigator.of(sheetContext).pop(),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Invite people from your network to join this community.',
                      style: TextStyle(
                        height: 1.4,
                        color: AppColors.getTextSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: searchController,
                      enabled: !isSubmitting,
                      onChanged: (_) => modalSetState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Search your connections',
                        prefixIcon: const Icon(Icons.search_rounded),
                        filled: true,
                        fillColor: AppColors.getCardSurface(context),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(
                            color: AppColors.getDivider(context),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(
                            color: AppColors.getDivider(context),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(
                            color: AppColors.getPrimary(context),
                            width: 1.4,
                          ),
                        ),
                      ),
                    ),
                    if (selectedConnections.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final connection in selectedConnections)
                            InputChip(
                              label: Text(
                                connection.fullName.trim().isEmpty
                                    ? connection.email
                                    : connection.fullName.trim(),
                              ),
                              onDeleted:
                                  isSubmitting
                                      ? null
                                      : () {
                                        modalSetState(() {
                                          selectedUserIds.remove(
                                            connection.userId,
                                          );
                                        });
                                      },
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 320,
                      child:
                          filteredConnections.isEmpty
                              ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 24,
                                  ),
                                  child: Text(
                                    'No connections matched your search.',
                                    style: TextStyle(
                                      color: AppColors.getTextSecondary(
                                        context,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                              : Container(
                                constraints: const BoxConstraints(
                                  maxHeight: 320,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.getCardSurface(context),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: AppColors.getDivider(
                                      context,
                                    ).withValues(alpha: 0.85),
                                  ),
                                ),
                                child: ListView.separated(
                                  shrinkWrap: true,
                                  itemCount: filteredConnections.length,
                                  separatorBuilder:
                                      (_, _) => Divider(
                                        height: 1,
                                        color: AppColors.getDivider(context),
                                      ),
                                  itemBuilder: (context, index) {
                                    final connection =
                                        filteredConnections[index];
                                    final isSelected = selectedUserIds.contains(
                                      connection.userId,
                                    );
                                    final title =
                                        connection.fullName.trim().isEmpty
                                            ? connection.email
                                            : connection.fullName.trim();
                                    final userName = connection.userName.trim();
                                    final subtitle =
                                        userName.isNotEmpty
                                            ? userName.startsWith('@')
                                                ? userName
                                                : '@$userName'
                                            : connection.email;

                                    return ListTile(
                                      enabled: !isSubmitting,
                                      onTap:
                                          isSubmitting
                                              ? null
                                              : () {
                                                modalSetState(() {
                                                  if (!selectedUserIds.add(
                                                    connection.userId,
                                                  )) {
                                                    selectedUserIds.remove(
                                                      connection.userId,
                                                    );
                                                  }
                                                });
                                              },
                                      leading: CircularProfilePicture(
                                        imageUrl: connection.profilePic,
                                        radius: 20,
                                        useAppImage: true,
                                        containerName: 'user',
                                        backgroundColor: AppColors.getSurface(
                                          context,
                                        ),
                                        iconColor: AppColors.getTextSecondary(
                                          context,
                                        ),
                                      ),
                                      title: Text(
                                        title,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.getTextPrimary(
                                            context,
                                          ),
                                        ),
                                      ),
                                      subtitle: Text(
                                        subtitle,
                                        style: TextStyle(
                                          color: AppColors.getTextSecondary(
                                            context,
                                          ),
                                        ),
                                      ),
                                      trailing: Checkbox(
                                        value: isSelected,
                                        activeColor: AppColors.getPrimary(
                                          context,
                                        ),
                                        onChanged:
                                            isSubmitting
                                                ? null
                                                : (_) {
                                                  modalSetState(() {
                                                    if (!selectedUserIds.add(
                                                      connection.userId,
                                                    )) {
                                                      selectedUserIds.remove(
                                                        connection.userId,
                                                      );
                                                    }
                                                  });
                                                },
                                      ),
                                    );
                                  },
                                ),
                              ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed:
                            isSubmitting || selectedUserIds.isEmpty
                                ? null
                                : submitInvites,
                        icon:
                            isSubmitting
                                ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                                : const Icon(Icons.person_add_alt_1_outlined),
                        label: Text(
                          isSubmitting
                              ? 'Inviting...'
                              : selectedUserIds.isEmpty
                              ? 'Select connections'
                              : 'Send Invites',
                        ),
                        style: AppButtonStyles.primary(context).merge(
                          FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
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

    searchController.dispose();
  }

  /// Returns an error message if [text] contains profane words, null otherwise.
  /// Uses per-token scanning so words surrounded by special characters are
  /// caught (e.g. "#badword" or "badword!").
  String? _profanityError(String text, String fieldName) {
    if (text.trim().isEmpty) return null;
    if (!ProfanityHighlightController.containsProfanity(text)) return null;
    return '$fieldName contains inappropriate words';
  }

  Future<void> _openEditGroupSheet() async {
    if (!_group.canAdministrate) {
      return;
    }

    if (!_canManageGroups) {
      AuthCapabilityHelper.showLevelRestrictionDialog(
        context,
        message: 'Your account does not currently allow editing communities.',
      );
      return;
    }

    final nameController = ProfanityHighlightController(text: _group.name);
    final descriptionController = ProfanityHighlightController(
      text: _group.description,
    );
    final tagController = ProfanityHighlightController();
    final formKey = GlobalKey<FormState>();
    final nameFieldKey = GlobalKey<FormFieldState<String>>();
    final descriptionFieldKey = GlobalKey<FormFieldState<String>>();
    var accessType = _group.accessType;
    var isSubmitting = false;
    File? selectedCoverPhoto;
    double? coverUploadProgress;
    bool isPickingCoverPhoto = false;
    final List<String> editTags = List<String>.from(_group.tags);
    String? tagError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.getBackground(context),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, modalSetState) {
            Future<void> pickCoverPhoto() async {
              if (isSubmitting || isPickingCoverPhoto) return;
              modalSetState(() => isPickingCoverPhoto = true);
              try {
                final image = await CustomMediaPickerService.pickSingleImage(
                  context,
                );
                if (image != null) {
                  modalSetState(() {
                    selectedCoverPhoto = image;
                    coverUploadProgress = null;
                  });
                }
              } finally {
                modalSetState(() => isPickingCoverPhoto = false);
              }
            }

            Future<void> submit() async {
              if (isSubmitting) return;
              if (!formKey.currentState!.validate()) {
                // Scroll to first invalid field
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  GlobalKey<FormFieldState<String>>? target;
                  if (nameFieldKey.currentState?.hasError == true) {
                    target = nameFieldKey;
                  } else if (descriptionFieldKey.currentState?.hasError ==
                      true) {
                    target = descriptionFieldKey;
                  }
                  final ctx = target?.currentContext;
                  if (ctx != null) {
                    Scrollable.ensureVisible(
                      ctx,
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeInOut,
                    );
                  }
                });
                return;
              }
              if (tagError != null) {
                return;
              }

              modalSetState(() {
                isSubmitting = true;
              });

              try {
                String? coverPhotoUrl;
                if (selectedCoverPhoto != null) {
                  coverPhotoUrl = await ImagePickerRepository().uploadImage(
                    'user',
                    selectedCoverPhoto!,
                    onProgress: (progress) {
                      modalSetState(() => coverUploadProgress = progress);
                    },
                  );
                }

                final updatedGroup = await _groupRepository.updateGroup(
                  groupId: _group.id,
                  name: nameController.text,
                  description: descriptionController.text,
                  accessType: accessType,
                  coverPhotoUrl: coverPhotoUrl ?? _group.coverPhotoUrl,
                  tags: List.unmodifiable(editTags),
                );

                if (!mounted) {
                  return;
                }

                setState(() {
                  _group = updatedGroup;
                });

                Navigator.of(sheetContext).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Community details updated.',
                      style: TextStyle(color: AppColors.getOnPrimary(context)),
                    ),
                    backgroundColor: AppColors.getPrimary(context),
                  ),
                );
              } catch (error) {
                if (!mounted) {
                  return;
                }

                modalSetState(() {
                  isSubmitting = false;
                });

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(error.toString()),
                    backgroundColor: AppColors.errorColor(context),
                  ),
                );
              }
            }

            InputDecoration inputDecoration(String hintText) {
              return InputDecoration(
                hintText: hintText,
                filled: true,
                fillColor: AppColors.getCardSurface(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: AppColors.getDivider(context)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: AppColors.getDivider(context)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(
                    color: AppColors.getPrimary(context),
                    width: 1.4,
                  ),
                ),
              );
            }

            return SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Sticky title bar — matches the AppBar on the create page.
                  Container(
                    padding: const EdgeInsets.only(top: 40),
                    decoration: BoxDecoration(
                      color:
                          Theme.of(context).appBarTheme.backgroundColor ??
                          AppColors.getSurface(context),
                      border: Border(
                        bottom: BorderSide(
                          color: AppColors.getDivider(context),
                        ),
                      ),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Text(
                          'Edit Community',
                          style:
                              Theme.of(context).appBarTheme.titleTextStyle ??
                              TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: AppColors.getTextPrimary(context),
                              ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: IconButton(
                            onPressed:
                                isSubmitting
                                    ? null
                                    : () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.arrow_back),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Scrollable form content.
                  Flexible(
                    child: Form(
                      key: formKey,
                      child: ListView(
                        shrinkWrap: true,
                        padding: EdgeInsets.only(
                          left: 16,
                          right: 16,
                          top: 16,
                          bottom:
                              MediaQuery.of(sheetContext).viewInsets.bottom +
                              16,
                        ),
                        children: [
                          Text(
                            'Update the name, description, and visibility of your community.',
                            style: TextStyle(
                              height: 1.4,
                              color: AppColors.getTextSecondary(context),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            key: nameFieldKey,
                            controller: nameController,
                            enabled: !isSubmitting,
                            maxLength: 200,
                            decoration: inputDecoration('Community name'),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Community name is required.';
                              }
                              final trimmed = value.trim();
                              if (trimmed.length < 3) {
                                return 'Community name must be at least 3 characters.';
                              }
                              final profanityError = _profanityError(
                                trimmed,
                                'Community name',
                              );
                              if (profanityError != null) return profanityError;
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            key: descriptionFieldKey,
                            controller: descriptionController,
                            enabled: !isSubmitting,
                            minLines: 4,
                            maxLines: 6,
                            maxLength: 1000,
                            decoration: inputDecoration('Description'),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return null;
                              }
                              return _profanityError(
                                value.trim(),
                                'Description',
                              );
                            },
                          ),
                          const SizedBox(height: 12),
                          // Tags section
                          Text(
                            'Tags',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.getTextPrimary(context),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Add tags to help people discover your community (up to 10).',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.getTextSecondary(context),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: tagController,
                                  enabled: !isSubmitting,
                                  onChanged: (_) {
                                    if (tagError != null) {
                                      modalSetState(() => tagError = null);
                                    }
                                  },
                                  onSubmitted: (raw) {
                                    final tag = raw
                                        .trim()
                                        .replaceAll(RegExp(r'\s+'), '')
                                        .toLowerCase()
                                        .replaceAll(RegExp(r'^#+'), '');
                                    if (tag.isNotEmpty &&
                                        !editTags.contains(tag) &&
                                        editTags.length < 10) {
                                      final profanityError = _profanityError(
                                        tag,
                                        'Tag',
                                      );
                                      if (profanityError != null) {
                                        modalSetState(
                                          () => tagError = profanityError,
                                        );
                                        return;
                                      }
                                      modalSetState(() => tagError = null);
                                      modalSetState(() => editTags.add(tag));
                                      tagController.clear();
                                    }
                                  },
                                  textInputAction: TextInputAction.done,
                                  decoration: inputDecoration(
                                    '#tagname',
                                  ).copyWith(
                                    prefixText: '# ',
                                    prefixStyle: TextStyle(
                                      color: AppColors.getPrimary(context),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed:
                                    isSubmitting
                                        ? null
                                        : () {
                                          final raw = tagController.text;
                                          final tag = raw
                                              .trim()
                                              .replaceAll(RegExp(r'\s+'), '')
                                              .toLowerCase()
                                              .replaceAll(RegExp(r'^#+'), '');
                                          if (tag.isNotEmpty &&
                                              !editTags.contains(tag) &&
                                              editTags.length < 10) {
                                            final profanityError =
                                                _profanityError(tag, 'Tag');
                                            if (profanityError != null) {
                                              modalSetState(
                                                () => tagError = profanityError,
                                              );
                                              return;
                                            }
                                            modalSetState(
                                              () => tagError = null,
                                            );
                                            modalSetState(
                                              () => editTags.add(tag),
                                            );
                                            tagController.clear();
                                          }
                                        },
                                style: AppButtonStyles.primary(context).merge(
                                  FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 14,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                ),
                                child: const Text('Add'),
                              ),
                            ],
                          ),
                          if (tagError != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 6, left: 12),
                              child: Text(
                                tagError!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.errorColor(context),
                                ),
                              ),
                            ),
                          if (editTags.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children:
                                  editTags
                                      .map(
                                        (tag) => InputChip(
                                          label: Text('#$tag'),
                                          labelStyle: TextStyle(
                                            fontSize: 13,
                                            color: AppColors.getPrimary(
                                              context,
                                            ),
                                            fontWeight: FontWeight.w600,
                                          ),
                                          backgroundColor: AppColors.getPrimary(
                                            context,
                                          ).withValues(alpha: 0.1),
                                          side: BorderSide(
                                            color: AppColors.getPrimary(
                                              context,
                                            ).withValues(alpha: 0.3),
                                          ),
                                          deleteIconColor: AppColors.getPrimary(
                                            context,
                                          ),
                                          onDeleted:
                                              isSubmitting
                                                  ? null
                                                  : () => modalSetState(
                                                    () => editTags.remove(tag),
                                                  ),
                                        ),
                                      )
                                      .toList(),
                            ),
                          ],
                          const SizedBox(height: 12),
                          // Cover photo section
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppColors.getCardSurface(context),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: AppColors.getDivider(
                                  context,
                                ).withValues(alpha: 0.85),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: AppColors.getPrimary(
                                          context,
                                        ).withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Icon(
                                        Icons.image_outlined,
                                        color: AppColors.getPrimary(context),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Cover photo',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.getTextPrimary(
                                                context,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Banner image shown on the community page.',
                                            style: TextStyle(
                                              height: 1.35,
                                              color: AppColors.getTextSecondary(
                                                context,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: AspectRatio(
                                    aspectRatio: 16 / 9,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if (selectedCoverPhoto != null)
                                          Image.file(
                                            selectedCoverPhoto!,
                                            fit: BoxFit.cover,
                                          )
                                        else if (_group.coverPhotoUrl
                                            .trim()
                                            .isNotEmpty)
                                          AppImage(
                                            containerName: 'user',
                                            fileId: _group.coverPhotoUrl,
                                            fit: BoxFit.cover,
                                            borderRadius: 0,
                                          )
                                        else
                                          Container(
                                            color: AppColors.getSurface(
                                              context,
                                            ),
                                            child: Center(
                                              child: Icon(
                                                Icons
                                                    .add_photo_alternate_outlined,
                                                size: 40,
                                                color: AppColors.getTextHint(
                                                  context,
                                                ),
                                              ),
                                            ),
                                          ),
                                        if (coverUploadProgress != null &&
                                            coverUploadProgress! > 0 &&
                                            coverUploadProgress! < 1)
                                          Align(
                                            alignment: Alignment.bottomCenter,
                                            child: LinearProgressIndicator(
                                              value: coverUploadProgress,
                                              color: AppColors.getPrimary(
                                                context,
                                              ),
                                              backgroundColor: Colors.black
                                                  .withValues(alpha: 0.2),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed:
                                            isSubmitting || isPickingCoverPhoto
                                                ? null
                                                : pickCoverPhoto,
                                        icon:
                                            isPickingCoverPhoto
                                                ? const SizedBox(
                                                  width: 16,
                                                  height: 16,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                )
                                                : Icon(
                                                  (selectedCoverPhoto != null ||
                                                          _group.coverPhotoUrl
                                                              .trim()
                                                              .isNotEmpty)
                                                      ? Icons.swap_horiz_rounded
                                                      : Icons.upload_rounded,
                                                ),
                                        label: Text(
                                          (selectedCoverPhoto != null ||
                                                  _group.coverPhotoUrl
                                                      .trim()
                                                      .isNotEmpty)
                                              ? 'Change cover'
                                              : 'Add cover',
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppColors.getCardSurface(context),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: AppColors.getDivider(
                                  context,
                                ).withValues(alpha: 0.85),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Visibility',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.getTextPrimary(context),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                ...[
                                  (
                                    type: CommunityAccessType.public,
                                    icon: Icons.public,
                                    label: 'Public',
                                    description:
                                        'Anyone on Veryfyd can discover and join.',
                                  ),
                                  (
                                    type: CommunityAccessType.private,
                                    icon: Icons.lock_outline,
                                    label: 'Private',
                                    description:
                                        'Visible in search but requires approval.',
                                  ),
                                  (
                                    type: CommunityAccessType.inviteOnly,
                                    icon: Icons.visibility_off_outlined,
                                    label: 'Invite-Only',
                                    description:
                                        'Hidden from search. Join via invitation only.',
                                  ),
                                ].map((opt) {
                                  final isSelected = accessType == opt.type;
                                  return GestureDetector(
                                    onTap:
                                        isSubmitting
                                            ? null
                                            : () => modalSetState(
                                              () => accessType = opt.type,
                                            ),
                                    child: AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 150,
                                      ),
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            isSelected
                                                ? AppColors.getPrimary(
                                                  context,
                                                ).withValues(alpha: 0.08)
                                                : AppColors.getSurface(context),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color:
                                              isSelected
                                                  ? AppColors.getPrimary(
                                                    context,
                                                  )
                                                  : AppColors.getDivider(
                                                    context,
                                                  ).withValues(alpha: 0.85),
                                          width: isSelected ? 1.5 : 1,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            opt.icon,
                                            size: 18,
                                            color:
                                                isSelected
                                                    ? AppColors.getPrimary(
                                                      context,
                                                    )
                                                    : AppColors.getTextSecondary(
                                                      context,
                                                    ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  opt.label,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 13,
                                                    color:
                                                        isSelected
                                                            ? AppColors.getPrimary(
                                                              context,
                                                            )
                                                            : AppColors.getTextPrimary(
                                                              context,
                                                            ),
                                                  ),
                                                ),
                                                Text(
                                                  opt.description,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color:
                                                        AppColors.getTextSecondary(
                                                          context,
                                                        ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (isSelected)
                                            Icon(
                                              Icons.check_circle_rounded,
                                              color: AppColors.getPrimary(
                                                context,
                                              ),
                                              size: 18,
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: isSubmitting ? null : submit,
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.getPrimary(context),
                                foregroundColor: _primaryActionForeground(
                                  context,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child:
                                  isSubmitting
                                      ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color:
                                              AppButtonStyles
                                                  .disabledForeground,
                                        ),
                                      )
                                      : const Text('Save Changes'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    nameController.dispose();
    descriptionController.dispose();
    tagController.dispose();
  }

  Future<void> _openMembersSheet() async {
    if (_group.memberCount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('This community has no members yet.'),
          backgroundColor: AppColors.getTextSecondary(context),
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.getBackground(context),
      builder: (sheetContext) {
        return RankedMembersSheet(
          groupId: _group.id,
          memberCount: _group.memberCount,
          topMembers: _topMembers,
          groupRepository: _groupRepository,
          verificationRepository: _verificationRepository,
          currentUserRole: _group.currentUserRole,
          currentUserId: context.read<UserProvider>().user.id ?? '',
        );
      },
    );
  }

  Future<void> _confirmDeleteGroup() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Delete community?'),
            content: const Text(
              'This will permanently delete the community and all its content. '
              'This action cannot be undone.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.errorColor(context),
                ),
                child: const Text('Delete'),
              ),
            ],
          ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await _groupRepository.deleteGroup(_group.id);
      if (!mounted) return;
      Navigator.of(context).pop(); // back to communities list
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Community deleted.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to delete community: $e'),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    }
  }

  Future<void> _leaveGroup() async {
    if (_isLeavingGroup || !_group.isJoined) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(
            _group.isCreator
                ? 'Leave community as creator?'
                : 'Leave community?',
          ),
          content: Text(
            _group.isCreator
                ? 'You are the creator of this community. Leaving will remove your membership, and it may also remove the community if no other joined members remain.'
                : 'You will stop being a member of this community and will need a new invitation if it is private.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.errorColor(context),
              ),
              child: const Text('Leave Community'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    setState(() {
      _isLeavingGroup = true;
    });

    try {
      await _groupRepository.leaveGroup(_group.id);

      if (!mounted) {
        return;
      }

      // If the user was added by someone else, offer to block & report them.
      final invitedBy = _group.invitedBy;
      if (invitedBy != null && invitedBy.id.isNotEmpty) {
        await _showBlockReportInviterSheet(invitedBy);
        if (!mounted) return;
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'You left the community.',
              style: TextStyle(color: AppColors.getOnPrimary(context)),
            ),
            backgroundColor: AppColors.getPrimary(context),
          ),
        );
      }

      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString()),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLeavingGroup = false;
        });
      }
    }
  }

  Future<void> _showBlockReportInviterSheet(GroupUser inviter) async {
    final reasonController = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.getBackground(context),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (_, setState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                20 + MediaQuery.of(sheetContext).viewInsets.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.getDivider(context),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    '${inviter.fullName} added you to this community.',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Would you like to block and report them? You can add a reason below.',
                    style: TextStyle(
                      height: 1.45,
                      color: AppColors.getTextSecondary(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: reasonController,
                    maxLines: 3,
                    maxLength: 300,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      hintText: 'Reason (optional)',
                      hintStyle: TextStyle(
                        color: AppColors.getTextHint(context),
                      ),
                      filled: true,
                      fillColor: AppColors.getSurface(context),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: AppColors.getDivider(context),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: AppColors.getDivider(context),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: AppColors.getPrimary(context),
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                    style: TextStyle(color: AppColors.getTextPrimary(context)),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        final reason = reasonController.text.trim();
                        Navigator.of(sheetContext).pop();
                        _blockAndReportInviter(
                          inviter,
                          reason: reason.isEmpty ? null : reason,
                        );
                      },
                      icon: const Icon(Icons.block_rounded),
                      label: Text('Block & Report ${inviter.fullName}'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.errorColor(context),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.getTextPrimary(context),
                        side: BorderSide(color: AppColors.getDivider(context)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('Skip'),
                    ),
                  ),
                  const SafeArea(top: false, child: SizedBox.shrink()),
                ],
              ),
            );
          },
        );
      },
    );
    reasonController.dispose();
  }

  Future<void> _blockAndReportInviter(
    GroupUser inviter, {
    String? reason,
  }) async {
    if (!mounted) return;
    try {
      await Future.wait([
        _profileRepository.blockUser(inviter.id),
        _profileRepository.reportUser(
          inviter.id,
          reason: reason ?? 'Added me to a community without my consent',
        ),
      ]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${inviter.fullName} has been blocked and reported.',
            style: TextStyle(color: AppColors.getOnPrimary(context)),
          ),
          backgroundColor: AppColors.getPrimary(context),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'You left the community.',
            style: TextStyle(color: AppColors.getOnPrimary(context)),
          ),
          backgroundColor: AppColors.getPrimary(context),
        ),
      );
    }
  }

  Future<void> _joinGroup() async {
    if (_isJoiningGroup || _group.isJoined || _group.isJoinRequestPending) {
      return;
    }

    if (!_canJoinGroup) {
      AuthCapabilityHelper.showLevelRestrictionDialog(
        context,
        message: 'Your account does not currently allow joining communities.',
      );
      return;
    }

    if (!_canViewGroups) {
      AuthCapabilityHelper.showLevelRestrictionDialog(
        context,
        message: 'Your account does not currently allow accessing groups.',
      );
      return;
    }

    setState(() {
      _isJoiningGroup = true;
    });

    try {
      await _groupRepository.joinGroup(_group.id);
      await _loadGroupData(reset: true);

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Your join request was sent.',
            style: TextStyle(color: AppColors.getOnPrimary(context)),
          ),
          backgroundColor: AppColors.getPrimary(context),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString()),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isJoiningGroup = false;
        });
      }
    }
  }

  Future<void> _cancelJoinRequest() async {
    if (_isCancellingRequest || !_group.isJoinRequestPending) return;

    setState(() => _isCancellingRequest = true);

    try {
      await _groupRepository.cancelJoinRequest(_group.id);
      await _loadGroupData(reset: true);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Your join request has been withdrawn.'),
          backgroundColor: AppColors.getTextSecondary(context),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString()),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    } finally {
      if (mounted) setState(() => _isCancellingRequest = false);
    }
  }

  Future<void> _openPendingJoinRequestsSheet() async {
    if (!_group.canAdministrate) {
      return;
    }

    if (!_canManageGroups) {
      AuthCapabilityHelper.showLevelRestrictionDialog(
        context,
        message: 'Your account does not currently allow managing groups.',
      );
      return;
    }

    final Set<String> processingUserIds = <String>{};
    // Asked once when the sheet opens. A future made inside the builder below
    // was made again by every modalSetState (each tap on accept or decline),
    // asking the server for up to 100 requests each time.
    final pendingRequests = _groupRepository.getPendingJoinRequests(
      groupId: _group.id,
      pageNumber: 1,
      pageSize: 100,
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.getBackground(context),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, modalSetState) {
            Future<void> handleRequest(
              GroupMember member, {
              required bool accept,
            }) async {
              if (processingUserIds.contains(member.userId)) {
                return;
              }

              modalSetState(() {
                processingUserIds.add(member.userId);
              });

              try {
                await _groupRepository.respondToJoinRequest(
                  groupId: _group.id,
                  userId: member.userId,
                  accept: accept,
                );

                if (!mounted) {
                  return;
                }

                await _loadGroupData(reset: true);

                if (!mounted) {
                  return;
                }

                Navigator.of(sheetContext).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  buildPendingJoinRequestResultSnackBar(
                    context,
                    message:
                        accept
                            ? '${member.user.fullName} joined the community.'
                            : 'Join request declined.',
                    accepted: accept,
                  ),
                );
              } catch (error) {
                if (!mounted) {
                  return;
                }

                modalSetState(() {
                  processingUserIds.remove(member.userId);
                });

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(error.toString()),
                    backgroundColor: AppColors.errorColor(context),
                  ),
                );
              }
            }

            return SafeArea(
              child: FractionallySizedBox(
                heightFactor: 0.82,
                child: FutureBuilder<PaginatedGroupMembersResponse>(
                  future: pendingRequests,
                  builder: (context, snapshot) {
                    final requests =
                        snapshot.data?.items
                            .where((member) => member.isJoinRequest)
                            .toList() ??
                        const <GroupMember>[];
                    final totalCount =
                        snapshot.data?.totalCount ??
                        _group.pendingJoinRequestCount;

                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Pending Join Requests',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.getTextPrimary(context),
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed:
                                    () => Navigator.of(sheetContext).pop(),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$totalCount pending',
                            style: TextStyle(
                              color: AppColors.getTextSecondary(context),
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (snapshot.connectionState ==
                              ConnectionState.waiting)
                            Expanded(
                              child: Center(
                                child: CircularProgressIndicator(
                                  color: AppColors.getPrimary(context),
                                ),
                              ),
                            )
                          else if (snapshot.hasError)
                            Expanded(
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                  ),
                                  child: Text(
                                    snapshot.error.toString(),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      height: 1.4,
                                      color: AppColors.getTextSecondary(
                                        context,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            )
                          else if (requests.isEmpty)
                            Expanded(
                              child: Center(
                                child: Text(
                                  'No pending join requests right now.',
                                  style: TextStyle(
                                    color: AppColors.getTextSecondary(context),
                                  ),
                                ),
                              ),
                            )
                          else
                            Expanded(
                              child: ListView.separated(
                                itemCount: requests.length,
                                separatorBuilder:
                                    (_, _) => Divider(
                                      height: 1,
                                      color: AppColors.getDivider(context),
                                    ),
                                itemBuilder: (context, index) {
                                  final member = requests[index];
                                  final isBusy = processingUserIds.contains(
                                    member.userId,
                                  );
                                  final requestedOn =
                                      member.invitedOn?.toLocal() ??
                                      DateTime.now();

                                  return ListTile(
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 0,
                                      vertical: 4,
                                    ),
                                    leading: CircularProfilePicture(
                                      imageUrl: member.user.profilePic,
                                      radius: 22,
                                      useAppImage: true,
                                      containerName: 'user',
                                      backgroundColor: AppColors.getSurface(
                                        context,
                                      ),
                                      iconColor: AppColors.getTextSecondary(
                                        context,
                                      ),
                                    ),
                                    title: Text(
                                      member.user.fullName,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.getTextPrimary(
                                          context,
                                        ),
                                      ),
                                    ),
                                    subtitle: Text(
                                      'Requested ${DateFormat('MMM d, y').format(requestedOn)}',
                                      style: TextStyle(
                                        color: AppColors.getTextSecondary(
                                          context,
                                        ),
                                      ),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        TextButton(
                                          onPressed:
                                              isBusy
                                                  ? null
                                                  : () => handleRequest(
                                                    member,
                                                    accept: false,
                                                  ),
                                          style: TextButton.styleFrom(
                                            foregroundColor:
                                                AppColors.errorColor(context),
                                          ),
                                          child: const Text('Decline'),
                                        ),
                                        const SizedBox(width: 8),
                                        FilledButton(
                                          onPressed:
                                              isBusy
                                                  ? null
                                                  : () => handleRequest(
                                                    member,
                                                    accept: true,
                                                  ),
                                          style:
                                              pendingJoinRequestAcceptButtonStyle(
                                                context,
                                              ),
                                          child:
                                              isBusy
                                                  ? SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child: CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color:
                                                          pendingJoinRequestAcceptForegroundColor(
                                                            context,
                                                          ),
                                                    ),
                                                  )
                                                  : const Text('Accept'),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _handleMenuSelection(String value) async {
    switch (value) {
      case _menuCreatePost:
        await _openCreateGroupPost();
        break;
      case _menuEditGroup:
        await _openEditGroupSheet();
        break;
      case _menuInviteConnections:
        await _openInviteMembersSheet();
        break;
      // case _menuInviteViaLink:
      //   await _openInviteViaLink();
      //   break;
      case _menuDeleteGroup:
        _confirmDeleteGroup();
        break;
      case _menuLeaveGroup:
        await _leaveGroup();
        break;
      case _menuJoinGroup:
        await _joinGroup();
        break;
      case _menuCancelJoinRequest:
        await _cancelJoinRequest();
        break;
      case _menuPendingJoinRequests:
        await _openPendingJoinRequestsSheet();
        break;
      case _menuPendingPosts:
        _openPendingPostsPage();
        break;
      case _menuAnalytics:
        await _openCommunityAnalytics();
        break;
      case _menuAuditLog:
        await _openCommunityAuditLog();
        break;
      case _menuReportGroup:
        await _reportGroup();
        break;
    }
  }

  Future<void> _openCommunityAnalytics() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CommunityAnalyticsPage(groupId: _group.id),
      ),
    );
  }

  Future<void> _openCommunityAuditLog() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CommunityAuditLogPage(groupId: _group.id),
      ),
    );
  }

  // Future<void> _openInviteViaLink() async {
  //   await Navigator.of(context).push(
  //     MaterialPageRoute<void>(
  //       builder: (_) => InviteLinksManagePage(group: _group),
  //     ),
  //   );
  // }

  Future<void> _approvePendingPost(Post post) async {
    if (_processingPendingPostIds.contains(post.id)) return;
    setState(() => _processingPendingPostIds.add(post.id));
    try {
      await PostRepository().approvePost(post.id);
      await _recordCommunityModerationAudit(
        actionType: 'post_approved',
        post: post,
        previousValue: 'pending',
        newValue: 'approved',
      );
      if (!mounted) return;
      setState(() {
        _pendingPosts.removeWhere((p) => p.id == post.id);
        _pendingPostsTotal = (_pendingPostsTotal - 1).clamp(
          0,
          _pendingPostsTotal,
        );
        _processingPendingPostIds.remove(post.id);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Post approved and published.',
            style: TextStyle(color: AppColors.getOnPrimary(context)),
          ),
          backgroundColor: AppColors.getPrimary(context),
        ),
      );
      _refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() => _processingPendingPostIds.remove(post.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to approve: $e'),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    }
  }

  Future<void> _rejectPendingPost(Post post) async {
    if (_processingPendingPostIds.contains(post.id)) return;
    setState(() => _processingPendingPostIds.add(post.id));
    try {
      await PostRepository().rejectPost(post.id);
      await _recordCommunityModerationAudit(
        actionType: 'post_rejected',
        post: post,
        previousValue: 'pending',
        newValue: 'rejected',
      );
      if (!mounted) return;
      setState(() {
        _pendingPosts.removeWhere((p) => p.id == post.id);
        _pendingPostsTotal = (_pendingPostsTotal - 1).clamp(
          0,
          _pendingPostsTotal,
        );
        _processingPendingPostIds.remove(post.id);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Post declined.'),
          backgroundColor: Colors.orange.shade700,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _processingPendingPostIds.remove(post.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to decline: $e'),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    }
  }

  void _openPendingPostsPage() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder:
            (_) => PendingPostsPage(
              groupId: _group.id,
              groupName: _group.name,
              postRepository: PostRepository(),
            ),
      ),
    );
  }

  Future<void> _reportGroup() async {
    final reason = await showReportBottomSheet(
      context,
      title: 'Report Community',
      description:
          'Reports are confidential. Let us know if this community violates our guidelines.',
      submitLabel: 'Report',
    );

    if (!mounted || reason == null) {
      return;
    }

    try {
      await _groupRepository.reportGroup(_group.id, reason: reason);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Report submitted. Thanks for helping keep Veryfyd safe.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Unable to submit report. Please try again.'),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isVerified = context.watch<UserProvider>().user.isVerified;
    final canViewGroups = _canViewGroups;

    return BlocListener<PostCreationBloc, PostCreationState>(
      listener: (context, state) {
        if (state is PostCreationSuccess) {
          if (state.post.isPendingApproval) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Your post is pending moderator approval before it appears in the community.',
                ),
                duration: Duration(seconds: 4),
              ),
            );
          }
          _refresh();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.getBackground(context),
        appBar: AppBar(
          title: Text(_group.name),
          actions:
              canViewGroups
                  ? [
                    PopupMenuButton<String>(
                      onSelected: _handleMenuSelection,
                      itemBuilder: (context) {
                        final items = <PopupMenuEntry<String>>[
                          if (_group.isJoined)
                            const PopupMenuItem<String>(
                              value: _menuCreatePost,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.edit_outlined),
                                title: Text('Create Community Post'),
                              ),
                            ),
                        ];

                        if (_group.isCreator) {
                          items.add(
                            const PopupMenuItem<String>(
                              value: _menuAnalytics,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.insights_rounded),
                                title: Text('Community Analytics'),
                              ),
                            ),
                          );
                        }

                        if (_group.canAdministrate) {
                          items.add(
                            const PopupMenuItem<String>(
                              value: _menuEditGroup,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.edit_note_rounded),
                                title: Text('Edit Community'),
                              ),
                            ),
                          );

                          items.add(
                            PopupMenuItem<String>(
                              value: _menuInviteConnections,
                              enabled: !_isLoadingConnections,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading:
                                    _isLoadingConnections
                                        ? SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.getPrimary(
                                              context,
                                            ),
                                          ),
                                        )
                                        : const Icon(
                                          Icons.person_add_alt_1_outlined,
                                        ),
                                title: Text(
                                  _isLoadingConnections
                                      ? 'Loading Connections'
                                      : 'Invite Connections',
                                ),
                              ),
                            ),
                          );

                          // if (_canInviteUsers) {
                          //   items.add(
                          //     const PopupMenuItem<String>(
                          //       value: _menuInviteViaLink,
                          //       child: ListTile(
                          //         contentPadding: EdgeInsets.zero,
                          //         leading: Icon(Icons.link_rounded),
                          //         title: Text('Invite via link'),
                          //       ),
                          //     ),
                          //   );
                          // }

                          if (_group.pendingJoinRequestCount > 0) {
                            items.add(
                              PopupMenuItem<String>(
                                value: _menuPendingJoinRequests,
                                child: ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    Icons.person_search_outlined,
                                  ),
                                  title: Text(
                                    'Pending Join Requests (${_group.pendingJoinRequestCount})',
                                  ),
                                ),
                              ),
                            );
                          }
                        }

                        if (_group.canModerate) {
                          items.add(
                            const PopupMenuItem<String>(
                              value: _menuPendingPosts,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.pending_actions_outlined),
                                title: Text('Pending Posts'),
                              ),
                            ),
                          );

                          items.add(
                            const PopupMenuItem<String>(
                              value: _menuAuditLog,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.receipt_long_outlined),
                                title: Text('Audit Log'),
                              ),
                            ),
                          );
                        }

                        if (!_group.isJoined &&
                            !_group.isJoinRequestPending &&
                            !_group.isInviteOnly) {
                          items.add(
                            PopupMenuItem<String>(
                              value: _menuJoinGroup,
                              enabled: !_isJoiningGroup,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading:
                                    _isJoiningGroup
                                        ? SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.getPrimary(
                                              context,
                                            ),
                                          ),
                                        )
                                        : const Icon(Icons.login_rounded),
                                title: Text(
                                  _isJoiningGroup
                                      ? 'Sending Request...'
                                      : 'Request to Join',
                                ),
                              ),
                            ),
                          );
                        }

                        if (_group.isJoinRequestPending) {
                          items.add(
                            PopupMenuItem<String>(
                              value: _menuCancelJoinRequest,
                              enabled: !_isCancellingRequest,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.cancel_outlined,
                                  color: AppColors.errorColor(context),
                                ),
                                title: Text(
                                  _isCancellingRequest
                                      ? 'Cancelling...'
                                      : 'Cancel Join Request',
                                  style: TextStyle(
                                    color: AppColors.errorColor(context),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        if (!_group.isCreator) {
                          items.add(
                            PopupMenuItem<String>(
                              value: _menuReportGroup,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.flag_outlined,
                                  color: AppColors.errorColor(context),
                                ),
                                title: Text(
                                  'Report Community',
                                  style: TextStyle(
                                    color: AppColors.errorColor(context),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        if (_group.canAdministrate && !_group.isCreator) {
                          items.add(
                            PopupMenuItem<String>(
                              value: _menuDeleteGroup,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.delete_forever_outlined,
                                  color: AppColors.errorColor(context),
                                ),
                                title: Text(
                                  'Delete Community',
                                  style: TextStyle(
                                    color: AppColors.errorColor(context),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        if (_group.isJoined) {
                          items.add(
                            PopupMenuItem<String>(
                              value: _menuLeaveGroup,
                              enabled: !_isLeavingGroup,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading:
                                    _isLeavingGroup
                                        ? SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.errorColor(
                                              context,
                                            ),
                                          ),
                                        )
                                        : Icon(
                                          Icons.exit_to_app_rounded,
                                          color: AppColors.errorColor(context),
                                        ),
                                title: Text(
                                  _isLeavingGroup
                                      ? 'Leaving Community...'
                                      : 'Leave Community',
                                  style: TextStyle(
                                    color: AppColors.errorColor(context),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        return items;
                      },
                      icon: const Icon(Icons.more_vert),
                    ),
                  ]
                  : const [],
        ),
        floatingActionButton:
            _group.isJoined ? _buildCreatePostButton(context) : null,
        body: Stack(
          children: [
            RefreshIndicator(
              color: AppColors.getPrimary(context),
              onRefresh: _refresh,
              child:
                  canViewGroups
                      ? _buildBody(context, isVerified: isVerified)
                      : ListView(
                        padding: const EdgeInsets.fromLTRB(24, 48, 24, 120),
                        children: [
                          Center(
                            child: Text(
                              'Your account does not currently allow accessing groups.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                          ),
                        ],
                      ),
            ),
            if (_group.isJoined) _buildScrollToTopButton(),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, {required bool isVerified}) {
    if (_isLoadingInitial) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
        children: [
          _buildHeaderCard(context),
          const SizedBox(height: 16),
          for (var index = 0; index < 3; index++) _buildPostSkeleton(context),
        ],
      );
    }

    if (_errorMessage != null && _posts.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
        children: [
          _buildHeaderCard(context),
          const SizedBox(height: 24),
          _buildEmptyState(
            context,
            icon: Icons.error_outline,
            title: 'Unable to load this community',
            message: _errorMessage!,
            actionLabel: 'Try Again',
            onPressed: () => _loadGroupData(reset: true),
          ),
        ],
      );
    }

    if (_posts.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
        children: [
          _buildHeaderCard(context),
          if (_pendingPosts.isNotEmpty) ...[
            const SizedBox(height: 20),
            _buildPendingPostsSection(context, isVerified: isVerified),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 18),
          _buildEmptyState(
            context,
            icon:
                !_group.isJoined && !_group.isPublic
                    ? Icons.lock_outline
                    : Icons.feed_outlined,
            title:
                _group.isJoined
                    ? 'No community posts yet'
                    : _group.isJoinRequestPending
                    ? 'Join request pending'
                    : _group.isPublic
                    ? 'No posts yet'
                    : 'Content restricted',
            message:
                _group.isJoined
                    ? 'Start the conversation by publishing the first post in this community.'
                    : _group.isJoinRequestPending
                    ? 'Your request is waiting for the community creator to approve it.'
                    : _group.isPublic
                    ? 'Join this public community to take part and start sharing posts.'
                    : _group.isInviteOnly
                    ? 'This is an invite-only community. You need an invitation to join.'
                    : 'This community is private. Request to join to view posts and connect with members.',
            actionLabel:
                _group.isJoined
                    ? 'Create Community Post'
                    : _group.isJoinRequestPending
                    ? (_isCancellingRequest
                        ? 'Cancelling...'
                        : 'Cancel Request')
                    : _group.isInviteOnly
                    ? null
                    : _isJoiningGroup
                    ? 'Sending Request...'
                    : 'Request to Join',
            onPressed:
                _group.isJoined
                    ? _openCreateGroupPost
                    : _group.isJoinRequestPending
                    ? (_isCancellingRequest ? () {} : _cancelJoinRequest)
                    : (_group.isInviteOnly || _isJoiningGroup)
                    ? () {}
                    : _joinGroup,
          ),
        ],
      );
    }

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.only(top: 16, bottom: 120),
      itemCount: 1 + _posts.length + (_hasNextPage || _isLoadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeaderCard(context),
                if (_hasModerationMembers) ...[
                  if (_topMembers.isNotEmpty &&
                      (_group.isJoined || _group.isPublic)) ...[
                    const SizedBox(height: 18),
                    TopMembersStrip(
                      topMembers: _topMembers,
                      verifiedById: _verifiedById,
                      onSeeAll: _openMembersSheet,
                    ),
                  ],
                  if (_topContributions.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    TopContributionsSection(
                      contributions: _topContributions,
                      isVerified: isVerified,
                      onPostDeleted: _handlePostDeleted,
                    ),
                  ],
                ],
                if (_pendingPosts.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _buildPendingPostsSection(context, isVerified: isVerified),
                ],
              ],
            ),
          );
        }

        final postIndex = index - 1;
        if (postIndex >= _posts.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: CircularProgressIndicator(
                color: AppColors.getPrimary(context),
              ),
            ),
          );
        }

        return PostCard(
          post: _posts[postIndex],
          isVerified: isVerified,
          showGroupHeader: false,
          canModerateCommunityPost: _canModerateCommunityPost(
            _posts[postIndex],
          ),
          onCommunityPostVisibilityChanged: _toggleCommunityPostVisibility,
          onCommunityPostCommentsChanged: _toggleCommunityPostComments,
          onCommunityPostPinnedChanged: _toggleCommunityPostPin,
          onCommunityPostLockedChanged: _toggleCommunityPostLock,
          onCommunityPostDeleted: _deleteCommunityPost,
          onPostDeleted: _handlePostDeleted,
        );
      },
    );
  }

  Widget _buildPendingPostsSection(
    BuildContext context, {
    required bool isVerified,
  }) {
    final primary = AppColors.getPrimary(context);
    final hasMore = _pendingPostsTotal > _pendingPosts.length;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.errorColor(context).withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Row(
              children: [
                Icon(
                  Icons.pending_actions_outlined,
                  size: 18,
                  color: AppColors.errorColor(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Pending Posts ($_pendingPostsTotal)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                ),
                if (hasMore)
                  TextButton(
                    onPressed: () => _openPendingPostsPage(),
                    style: TextButton.styleFrom(
                      foregroundColor: primary,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('View all'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: AppColors.getDivider(context)),
          // Post list
          for (final post in _pendingPosts) ...[
            PostCard(
              post: post,
              showInteractions: false,
              showGroupHeader: false,
              showFullContentByDefault: true,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child:
                  _processingPendingPostIds.contains(post.id)
                      ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: SizedBox(
                            width: 26,
                            height: 26,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: primary,
                            ),
                          ),
                        ),
                      )
                      : Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _rejectPendingPost(post),
                              icon: const Icon(Icons.close, size: 18),
                              label: const Text('Decline'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.errorColor(context),
                                side: BorderSide(
                                  color: AppColors.errorColor(context),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => _approvePendingPost(post),
                              icon: const Icon(Icons.check, size: 18),
                              label: const Text('Approve'),
                              style: FilledButton.styleFrom(
                                backgroundColor: primary,
                                foregroundColor: _primaryActionForeground(
                                  context,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
            ),
            if (post != _pendingPosts.last)
              Divider(height: 1, color: AppColors.getDivider(context)),
          ],
        ],
      ),
    );
  }

  Widget _buildHeaderCard(BuildContext context) {
    final createdLabel = DateFormat(
      'MMM d, y',
    ).format(_group.createdAt.toLocal());
    final surfaceTint =
        Color.lerp(
          AppColors.getCardSurface(context),
          AppColors.getPrimary(context).withValues(alpha: 0.14),
          0.6,
        ) ??
        AppColors.getCardSurface(context);

    final hasCover = _group.coverPhotoUrl.trim().isNotEmpty;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: surfaceTint,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: AppColors.getDivider(context).withValues(alpha: 0.85),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasCover)
            Stack(
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: AppImage(
                    containerName: 'user',
                    fileId: _group.coverPhotoUrl,
                    fit: BoxFit.cover,
                    borderRadius: 0,
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Color(0xCC000000)],
                      ),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _group.name,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _group.isInviteOnly
                              ? 'Invite-Only community'
                              : _group.isPublic
                              ? 'Public community'
                              : 'Private community',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.75),
                          ),
                        ),
                        if (_group.description.trim().isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            _group.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: Colors.white.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          Padding(
            padding: EdgeInsets.only(
              top: hasCover ? 14 : 18,
              left: 18,
              right: 18,
              bottom: 18,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!hasCover) ...[
                  Row(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: AppColors.getPrimary(
                            context,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Icon(
                          _group.isInviteOnly
                              ? Icons.visibility_off_outlined
                              : _group.isPublic
                              ? Icons.groups_2_outlined
                              : Icons.lock_outline,
                          color: AppColors.getPrimary(context),
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _group.name,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: AppColors.getTextPrimary(context),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _group.isPublic
                                  ? 'Public community'
                                  : 'Private community',
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_group.description.trim().isNotEmpty) ...[
                    const SizedBox(height: 16),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final descStyle = DefaultTextStyle.of(
                          context,
                        ).style.merge(
                          TextStyle(
                            height: 1.45,
                            color: AppColors.getTextSecondary(context),
                          ),
                        );
                        final span = TextSpan(
                          text: _group.description,
                          style: descStyle,
                        );
                        final tp = TextPainter(
                          text: span,
                          maxLines: 3,
                          textDirection: Directionality.of(context),
                        )..layout(maxWidth: constraints.maxWidth);
                        final isOverflowing = tp.didExceedMaxLines;

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _group.description,
                              maxLines: _isDescriptionExpanded ? null : 3,
                              overflow:
                                  _isDescriptionExpanded
                                      ? TextOverflow.visible
                                      : TextOverflow.ellipsis,
                              style: descStyle,
                            ),
                            if (isOverflowing) ...[
                              const SizedBox(height: 4),
                              GestureDetector(
                                onTap:
                                    () => setState(() {
                                      _isDescriptionExpanded =
                                          !_isDescriptionExpanded;
                                    }),
                                child: Text(
                                  _isDescriptionExpanded
                                      ? 'See less'
                                      : 'See more',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.getPrimary(context),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 14),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildMetaChip(
                      context,
                      Icons.group_outlined,
                      _group.isJoined || _group.isPublic
                          ? '${_group.memberCount} members'
                          : 'Members hidden',
                      onTap:
                          _group.isJoined || _group.isPublic
                              ? _openMembersSheet
                              : null,
                    ),
                    _buildMetaChip(
                      context,
                      Icons.schedule_outlined,
                      createdLabel,
                    ),
                    if (_group.isCreator)
                      _buildMetaChip(
                        context,
                        Icons.verified_outlined,
                        'You created this',
                      ),
                  ],
                ),
                if (_group.tags.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children:
                        _group.tags
                            .map(
                              (tag) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.getPrimary(
                                    context,
                                  ).withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: AppColors.getPrimary(
                                      context,
                                    ).withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Text(
                                  '#$tag',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.getPrimary(context),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetaChip(
    BuildContext context,
    IconData icon,
    String label, {
    VoidCallback? onTap,
  }) {
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.getSurface(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppColors.getTextSecondary(context)),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.getTextPrimary(context),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) {
      return chip;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: chip,
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String message,
    String? actionLabel,
    VoidCallback? onPressed,
  }) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.getDivider(context).withValues(alpha: 0.85),
        ),
      ),
      child: Column(
        children: [
          Icon(icon, size: 36, color: AppColors.getPrimary(context)),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              height: 1.4,
              color: AppColors.getTextSecondary(context),
            ),
          ),
          if (actionLabel != null) ...[
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onPressed,
              icon: const Icon(Icons.add_comment_outlined),
              label: Text(actionLabel),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.getPrimary(context),
                foregroundColor: _primaryActionForeground(context),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPostSkeleton(BuildContext context) {
    return Container(
      height: 220,
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: AppColors.getDivider(context).withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(22),
      ),
    );
  }
}

@visibleForTesting
Color pendingJoinRequestAcceptForegroundColor(BuildContext context) =>
    AppColors.getOnPrimary(context);

@visibleForTesting
ButtonStyle pendingJoinRequestAcceptButtonStyle(BuildContext context) {
  final backgroundColor = AppColors.getPrimary(context);
  final foregroundColor = pendingJoinRequestAcceptForegroundColor(context);
  return FilledButton.styleFrom(
    backgroundColor: backgroundColor,
    foregroundColor: foregroundColor,
    disabledBackgroundColor: backgroundColor,
    disabledForegroundColor: foregroundColor,
  );
}

@visibleForTesting
SnackBar buildPendingJoinRequestResultSnackBar(
  BuildContext context, {
  required String message,
  required bool accepted,
}) {
  final backgroundColor =
      accepted
          ? AppColors.getPrimary(context)
          : AppColors.getTextSecondary(context);
  final foregroundColor =
      ThemeData.estimateBrightnessForColor(backgroundColor) == Brightness.dark
          ? Colors.white
          : Colors.black87;

  return SnackBar(
    content: Text(message, style: TextStyle(color: foregroundColor)),
    backgroundColor: backgroundColor,
  );
}
