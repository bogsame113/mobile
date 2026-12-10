import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/constants/colors.dart';
import '../../../core/utils/push_notification_banner.dart';
import '../../../core/api/api_client.dart';
import '../../../data/provider/user_provider.dart';
import '../../announcement/widgets/announcements_section.dart';
import '../../../shared/widgets/circular_profile_picture.dart';
import '../../group/pages/group_detail_page.dart';
import '../../group/pages/groups_page.dart';
import '../../group/repositories/group_repository.dart';
import '../../post/pages/post_detail.dart';
import '../../post/repositories/post_repository.dart';
import '../../profile/pages/verification_documents_page.dart';
import '../../profile/pages/user_profile_view.dart';
import '../bloc/notification_bloc.dart';
import '../bloc/notification_event.dart';
import '../bloc/notification_state.dart';
import '../models/notification_model.dart';
import '../utils/notification_navigation_helper.dart';
import '../utils/notification_presentation_helper.dart';
import 'report_feedback_page.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  final ScrollController _scrollController = ScrollController();
  final NotificationNavigationHelper _navigationHelper =
      NotificationNavigationHelper();
  final GroupRepository _groupRepository = GroupRepository();
  NotificationFilter _selectedFilter = NotificationFilter.all;

  @override
  void initState() {
    super.initState();
    context.read<NotificationBloc>().add(
      const LoadNotificationsEvent(showLoading: true, reset: true),
    );
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.position.pixels;
    if (currentScroll >= maxScroll * 0.85) {
      context.read<NotificationBloc>().add(const LoadMoreNotificationsEvent());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.getSurface(context),
      appBar: AppBar(
        title: Text(
          'Notifications',
          style: TextStyle(
            color: AppColors.getTextPrimary(context),
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: AppColors.getSurface(context),
        elevation: 0,
        iconTheme: IconThemeData(color: AppColors.getTextPrimary(context)),
        actions: [
          BlocBuilder<NotificationBloc, NotificationState>(
            buildWhen: (previous, current) =>
                (previous is NotificationLoadedState ? previous.unreadCount : 0) !=
                (current is NotificationLoadedState ? current.unreadCount : 0),
            builder: (context, state) {
              if (state is NotificationLoadedState && state.unreadCount > 0) {
                return TextButton(
                  onPressed: () {
                    context.read<NotificationBloc>().add(
                      const MarkAllNotificationsReadEvent(),
                    );
                  },
                  child: Text(
                    'Mark all read',
                    style: TextStyle(
                      color: AppColors.getPrimary(context),
                      fontSize: 14,
                    ),
                  ),
                );
              }
              return const SizedBox.shrink();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // the admin's announcements first, then the usual notifications
          const AnnouncementsSection(),
          Expanded(child: _buildNotificationsBody()),
        ],
      ),
    );
  }

  Widget _buildNotificationsBody() {
    return BlocBuilder<NotificationBloc, NotificationState>(
        builder: (context, state) {
          if (state is NotificationLoadingState) {
            return const Center(child: CircularProgressIndicator());
          } else if (state is NotificationLoadedState) {
            if (state.notifications.isEmpty) {
              return _buildEmptyState();
            }
            final filterCounts =
                NotificationPresentationHelper.buildFilterCounts(
                  state.notifications,
                );
            final entries = _buildNotificationEntries(state.notifications);

            return Column(
              children: [
                _buildFilterBar(filterCounts),
                Expanded(
                  child:
                      entries.isEmpty
                          ? _buildFilteredEmptyState()
                          : RefreshIndicator(
                            onRefresh: () async {
                              context.read<NotificationBloc>().add(
                                const LoadNotificationsEvent(
                                  showLoading: false,
                                  reset: true,
                                ),
                              );
                            },
                            child: ListView.builder(
                              addAutomaticKeepAlives: false,
                              controller: _scrollController,
                              itemCount: entries.length,
                              itemBuilder: (context, index) {
                                final entry = entries[index];
                                if (entry.sectionTitle != null) {
                                  return _buildSectionHeader(
                                    entry.sectionTitle!,
                                  );
                                }
                                return _buildNotificationTile(
                                  entry.notification!,
                                );
                              },
                            ),
                          ),
                ),
              ],
            );
          } else if (state is NotificationErrorState) {
            return _buildErrorState(state.message);
          }
          return const Center(child: CircularProgressIndicator());
        },
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.notifications_none,
            size: 80,
            color: AppColors.getTextHint(context),
          ),
          const SizedBox(height: 16),
          Text(
            'No notifications yet',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w500,
              color: AppColors.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            "You'll see notifications here when someone interacts with your posts",
            style: TextStyle(
              fontSize: 14,
              color: AppColors.getTextHint(context),
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildFilteredEmptyState() {
    final label = NotificationPresentationHelper.filterLabel(_selectedFilter);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.filter_alt_off_rounded,
              size: 72,
              color: AppColors.getTextHint(context),
            ),
            const SizedBox(height: 16),
            Text(
              'No $label notifications',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Try another filter or pull to refresh for newer activity.',
              style: TextStyle(
                fontSize: 14,
                color: AppColors.getTextSecondary(context),
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.error_outline,
            size: 80,
            color: AppColors.errorColor(context),
          ),
          const SizedBox(height: 16),
          Text(
            'Something went wrong',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32.0),
            child: Text(
              message,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.getTextSecondary(context),
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: () {
              context.read<NotificationBloc>().add(
                const LoadNotificationsEvent(showLoading: true, reset: true),
              );
            },
            style: AppButtonStyles.primary(context),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  List<_NotificationListEntry> _buildNotificationEntries(
    List<NotificationItem> notifications,
  ) {
    final entries = <_NotificationListEntry>[];
    final ordered = NotificationPresentationHelper.sortByNewestFirst(
      notifications
          .where(
            (item) => NotificationPresentationHelper.matchesFilter(
              item,
              _selectedFilter,
            ),
          )
          .toList(),
    );

    if (ordered.isEmpty) return entries;

    final now = DateTime.now();
    final today = <NotificationItem>[];
    final earlier = <NotificationItem>[];

    for (final notification in ordered) {
      if (NotificationPresentationHelper.isToday(notification, now: now)) {
        today.add(notification);
      } else {
        earlier.add(notification);
      }
    }

    if (today.isNotEmpty) {
      entries.add(const _NotificationListEntry.section('Today'));
      for (final notification in today) {
        entries.add(_NotificationListEntry.item(notification));
      }
    }

    if (earlier.isNotEmpty) {
      entries.add(const _NotificationListEntry.section('Earlier'));
      for (final notification in earlier) {
        entries.add(_NotificationListEntry.item(notification));
      }
    }

    return entries;
  }

  Widget _buildSectionHeader(String title) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      color: AppColors.getSurface(context),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: AppColors.getTextSecondary(context),
        ),
      ),
    );
  }

  Widget _buildFilterBar(Map<NotificationFilter, int> counts) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      color: AppColors.getSurface(context),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final filter in NotificationPresentationHelper.filterOrder)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  selected: _selectedFilter == filter,
                  label: Text(
                    '${NotificationPresentationHelper.filterLabel(filter)} (${counts[filter] ?? 0})',
                  ),
                  onSelected: (_) {
                    setState(() {
                      _selectedFilter = filter;
                    });
                  },
                  labelStyle: TextStyle(
                    color:
                        _selectedFilter == filter
                            ? AppButtonStyles.foreground
                            : AppColors.getTextPrimary(context),
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                  checkmarkColor: AppButtonStyles.foreground,
                  selectedColor: AppColors.getPrimary(context),
                  backgroundColor: AppColors.getCardSurface(context),
                  shape: StadiumBorder(
                    side: BorderSide(
                      color:
                          _selectedFilter == filter
                              ? AppColors.getPrimary(context)
                              : AppColors.getDivider(context),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotificationTile(NotificationItem notification) {
    final profilePic = notification.actor.profilePictureUrl;
    final isReported = _isReportedNotification(notification);
    final isVerificationRejected =
        NotificationPresentationHelper.resolveKind(notification) ==
        NotificationKind.verificationRejected;
    final primaryText = NotificationPresentationHelper.buildPrimaryText(
      notification,
    );
    final previewText = NotificationPresentationHelper.buildPreviewText(
      notification,
    );

    return InkWell(
      onTap: () {
        _handleNotificationTap(notification);
      },
      child: Container(
        color:
            notification.isRead
                ? Colors.transparent
                : AppColors.getPrimary(context).withValues(alpha: 0.05),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // "Reported" notifications are system/admin-originated (no
            // social actor — see NotificationActorDto.id being nullable),
            // so the warning-triangle icon stands in for the actor avatar
            // instead of a person placeholder.
            isVerificationRejected
                ? _buildVerificationRejectedAvatar()
                : isReported
                ? _buildReportedAvatar()
                : _buildAvatar(profilePic),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _buildTypeChip(notification),
                      if (notification.actorCount > 1)
                        _buildActorCountChip(notification.actorCount),
                      Text(
                        notification.relativeTime,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.getTextHint(context),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    primaryText,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          notification.isRead
                              ? FontWeight.normal
                              : FontWeight.w600,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                  if (previewText.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.getCardSurface(context),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.getDivider(context),
                          ),
                        ),
                        child: Text(
                          previewText,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.getTextSecondary(context),
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (!notification.isRead)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: AppColors.getPrimary(context),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTypeChip(NotificationItem notification) {
    final kind = NotificationPresentationHelper.resolveKind(notification);
    final accent =
        kind == NotificationKind.reaction
            ? _reactionAccentColor(notification)
            : _notificationKindColor(kind);
    final isReactionChip = kind == NotificationKind.reaction;
    final label =
        isReactionChip
            ? NotificationPresentationHelper.reactionLabel(notification)
            : NotificationPresentationHelper.kindLabel(kind);
    final emoji = NotificationPresentationHelper.reactionEmoji(notification);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isReactionChip)
            Text(emoji, style: const TextStyle(fontSize: 14))
          else
            Icon(_notificationKindIcon(kind), size: 14, color: accent),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActorCountChip(int actorCount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.getDivider(context)),
      ),
      child: Text(
        '$actorCount people',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: AppColors.getTextSecondary(context),
        ),
      ),
    );
  }

  Future<void> _handleNotificationTap(NotificationItem notification) async {
    if (!notification.isRead) {
      context.read<NotificationBloc>().add(
        MarkNotificationReadEvent(notification.id),
      );
    }

    if (NotificationNavigationHelper.opensVerificationDocuments(
      notification,
    )) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder:
              (_) => VerificationDocumentsPage(
                initialDocumentType:
                    NotificationNavigationHelper.verificationDocumentType(
                      notification,
                    ),
              ),
        ),
      );
      return;
    }

    if (_isReportedNotification(notification)) {
      await _openReportFeedback(notification);
      return;
    }

    if (_isFollowNotification(notification)) {
      await _openUserProfile(notification.actor.id);
      return;
    }

    if (_opensCommunityJoinRequests(notification)) {
      await _openCommunityJoinRequests(notification);
      return;
    }

    if (_opensCommunityPendingPosts(notification)) {
      await _openCommunity(notification, openPendingPostsOnLoad: true);
      return;
    }

    if (_opensMyCommunities(notification)) {
      await _openMyCommunities();
      return;
    }

    if (_opensCommunityDetail(notification)) {
      await _openCommunity(notification);
      return;
    }

    final isMentionNotification = _isMentionNotification(notification);
    final isCommentNotification = _isCommentNotification(notification);

    if (isMentionNotification || isCommentNotification) {
      final target = await _navigationHelper.resolveTarget(notification);
      if (target == null) {
        final fallbackPostId = _extractPostId(notification);
        if (isCommentNotification &&
            fallbackPostId != null &&
            fallbackPostId.isNotEmpty) {
          await _openPostDetails(fallbackPostId, openCommentsSheetOnLoad: true);
          return;
        }
        if (isMentionNotification) {
          _showMentionSnackBar(notification);
          return;
        }
      } else {
        await _openPostDetails(
          target.postId,
          openCommentsSheetOnLoad:
              target.focusCommentId != null &&
              target.focusCommentId!.isNotEmpty,
          focusCommentId: target.focusCommentId,
          focusReplyId: target.focusReplyId,
        );
        return;
      }
    }

    final postId = _extractPostId(notification);
    if (isCommentNotification) {
      if (postId != null && postId.isNotEmpty) {
        await _openPostDetails(postId, openCommentsSheetOnLoad: true);
        return;
      }
      _showCommentSnackBar(notification, postId: postId);
      return;
    }

    if (postId != null && postId.isNotEmpty) {
      await _openPostDetails(postId);
    }
  }

  bool _isMentionNotification(NotificationItem notification) {
    return NotificationNavigationHelper.isMentionNotification(notification);
  }

  bool _isReplyMentionNotification(NotificationItem notification) {
    if (!_isMentionNotification(notification)) return false;

    final type = notification.type.toLowerCase();
    final contentType = notification.content?.type.toLowerCase() ?? '';
    final text =
        '${notification.message} ${notification.displayText}'.toLowerCase();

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
    final text =
        '${notification.message} ${notification.displayText}'.toLowerCase();

    return type.contains('comment') ||
        contentType.contains('comment') ||
        text.contains('comment');
  }

  bool _isCommentNotification(NotificationItem notification) {
    if (_isMentionNotification(notification)) return false;
    return NotificationNavigationHelper.isCommentNotification(notification);
  }

  bool _isFollowNotification(NotificationItem notification) {
    return NotificationPresentationHelper.resolveKind(notification) ==
        NotificationKind.follow;
  }

  bool _opensCommunityJoinRequests(NotificationItem notification) {
    return NotificationNavigationHelper.opensCommunityJoinRequests(
      notification,
    );
  }

  bool _opensCommunityPendingPosts(NotificationItem notification) {
    return NotificationNavigationHelper.opensCommunityPendingPosts(
      notification,
    );
  }

  bool _opensMyCommunities(NotificationItem notification) {
    return NotificationNavigationHelper.opensMyCommunities(notification);
  }

  bool _opensCommunityDetail(NotificationItem notification) {
    return NotificationNavigationHelper.opensCommunityDetail(notification);
  }

  bool _isReportedNotification(NotificationItem notification) {
    return NotificationPresentationHelper.resolveKind(notification) ==
        NotificationKind.reported;
  }

  Future<void> _openCommunityJoinRequests(NotificationItem notification) async {
    await _openCommunity(notification, openPendingJoinRequestsOnLoad: true);
  }

  Future<void> _openMyCommunities() async {
    if (!mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/groups'),
        builder:
            (_) => const GroupsPage(initialTabIndex: GroupsPage.myTabIndex),
      ),
    );
  }

  Future<void> _openCommunity(
    NotificationItem notification, {
    bool openPendingJoinRequestsOnLoad = false,
    bool openPendingPostsOnLoad = false,
  }) async {
    final orgId =
        NotificationNavigationHelper.extractCommunityId(notification)?.trim() ??
        '';
    if (orgId.isEmpty) return;

    try {
      final group = await _groupRepository.getGroupById(orgId);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => GroupDetailPage(
            group: group,
            openPendingJoinRequestsOnLoad: openPendingJoinRequestsOnLoad,
            openPendingPostsOnLoad: openPendingPostsOnLoad,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open community.')),
      );
    }
  }

  String? _extractPostId(NotificationItem notification) {
    return NotificationNavigationHelper.extractPostId(notification);
  }

  String _buildCommentMessage(NotificationItem notification) {
    final preview = notification.content?.preview?.trim() ?? '';
    if (preview.isNotEmpty) return preview;

    final message = notification.message.trim();
    if (message.isNotEmpty) return message;

    return 'New comment on your post';
  }

  String _buildMentionMessage(NotificationItem notification) {
    final preview = notification.content?.preview?.trim() ?? '';
    if (preview.isNotEmpty) return preview;

    final message = notification.message.trim();
    if (message.isNotEmpty) return message;

    if (_isReplyMentionNotification(notification)) {
      return 'You were mentioned in a reply to a comment';
    }
    if (_isCommentMentionNotification(notification)) {
      return 'You were mentioned in a comment';
    }
    return 'You were mentioned in a post';
  }

  void _showCommentSnackBar(NotificationItem notification, {String? postId}) {
    final message = _buildCommentMessage(notification);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 3),
        action:
            postId != null && postId.isNotEmpty
                ? SnackBarAction(
                  label: 'Go to post',
                  onPressed: () {
                    _openPostDetails(postId);
                  },
                )
                : null,
      ),
    );
  }

  void _showMentionSnackBar(NotificationItem notification) {
    final message = _buildMentionMessage(notification);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
  }

  Future<void> _openPostDetails(
    String postId, {
    bool openCommentsSheetOnLoad = false,
    String? focusCommentId,
    String? focusReplyId,
  }) async {
    final normalizedPostId = postId.trim();
    if (normalizedPostId.isEmpty) return;

    try {
      final postRepository = PostRepository(apiClient: ApiClient.shared());
      await postRepository.getPostById(normalizedPostId);
    } catch (_) {
      if (!mounted) return;
      PushNotificationBanner.show(
        messenger: ScaffoldMessenger.maybeOf(context),
        message: 'Post is unavailable',
      );
      return;
    }

    if (!mounted) return;
    final isVerified = context.read<UserProvider>().user.isVerified;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => PostDetailPage(
              postId: normalizedPostId,
              isVerified: isVerified,
              openCommentsSheetOnLoad: openCommentsSheetOnLoad,
              focusCommentId: focusCommentId,
              focusReplyId: focusReplyId,
            ),
      ),
    );
  }

  Future<void> _openUserProfile(String userId) async {
    final normalizedUserId = userId.trim();
    if (normalizedUserId.isEmpty || !mounted) return;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UserProfileViewPage(userId: normalizedUserId),
      ),
    );
  }

  Future<void> _openReportFeedback(NotificationItem notification) async {
    final entityId = notification.content?.id.trim() ?? '';
    if (entityId.isEmpty || !mounted) return;
    final entityType = notification.content?.type.trim() ?? 'post';

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReportFeedbackPage(
          entityType: entityType,
          entityId: entityId,
        ),
      ),
    );
  }

  Widget _buildAvatar(String? profilePic) {
    if (profilePic != null && profilePic.isNotEmpty) {
      return CircularProfilePicture(
        imageUrl: profilePic,
        radius: 22,
        useAppImage: true,
        containerName: 'user',
        backgroundColor: AppColors.getCardSurface(context),
        iconColor: AppColors.getTextSecondary(context),
        fallbackChild: Icon(
          Icons.person,
          size: 22,
          color: AppColors.getTextSecondary(context),
        ),
      );
    }
    return _buildDefaultAvatar();
  }

  Widget _buildDefaultAvatar() {
    return CircleAvatar(
      radius: 22,
      backgroundColor: AppColors.getCardSurface(context),
      child: Icon(
        Icons.person,
        size: 22,
        color: AppColors.getTextSecondary(context),
      ),
    );
  }

  Widget _buildReportedAvatar() {
    return CircleAvatar(
      radius: 22,
      backgroundColor: Colors.redAccent.withValues(alpha: 0.15),
      child: const Icon(
        Icons.warning_rounded,
        size: 22,
        color: Colors.redAccent,
      ),
    );
  }

  Widget _buildVerificationRejectedAvatar() {
    return CircleAvatar(
      radius: 22,
      backgroundColor: Colors.redAccent.withValues(alpha: 0.15),
      child: const Icon(
        Icons.badge_outlined,
        size: 22,
        color: Colors.redAccent,
      ),
    );
  }

  IconData _notificationKindIcon(NotificationKind kind) {
    return switch (kind) {
      NotificationKind.reaction => Icons.favorite_rounded,
      NotificationKind.comment => Icons.chat_bubble_rounded,
      NotificationKind.mention => Icons.alternate_email_rounded,
      NotificationKind.follow => Icons.person_add_alt_1_rounded,
      NotificationKind.share => Icons.repeat_rounded,
      NotificationKind.joinCommunity => Icons.group_add_rounded,
      NotificationKind.communityInvite => Icons.mark_email_unread_rounded,
      NotificationKind.communityJoinApproved => Icons.verified_rounded,
      NotificationKind.communityJoinDeclined => Icons.info_outline_rounded,
      NotificationKind.communityPendingPost => Icons.pending_actions_rounded,
      NotificationKind.communityPostApproved => Icons.publish_rounded,
      NotificationKind.communityPostRejected => Icons.block_rounded,
      NotificationKind.communityNewPost => Icons.forum_rounded,
      NotificationKind.reported => Icons.warning_rounded,
      NotificationKind.verificationRejected => Icons.badge_outlined,
      NotificationKind.system => Icons.notifications_active_rounded,
      NotificationKind.other => Icons.notifications_rounded,
    };
  }

  Color _notificationKindColor(NotificationKind kind) {
    return switch (kind) {
      NotificationKind.reaction => Colors.pinkAccent,
      NotificationKind.comment => Colors.blueAccent,
      NotificationKind.mention => Colors.deepPurpleAccent,
      NotificationKind.follow => Colors.teal,
      NotificationKind.share => Colors.orangeAccent,
      NotificationKind.joinCommunity => Colors.green,
      NotificationKind.communityInvite => Colors.green,
      NotificationKind.communityJoinApproved => Colors.green,
      NotificationKind.communityJoinDeclined => AppColors.getTextSecondary(context),
      NotificationKind.communityPendingPost => Colors.deepOrangeAccent,
      NotificationKind.communityPostApproved => Colors.green,
      NotificationKind.communityPostRejected => Colors.redAccent,
      NotificationKind.communityNewPost => Colors.blueAccent,
      NotificationKind.reported => Colors.redAccent,
      NotificationKind.verificationRejected => Colors.redAccent,
      NotificationKind.system => AppColors.getPrimary(context),
      NotificationKind.other => AppColors.getTextSecondary(context),
    };
  }

  Color _reactionAccentColor(NotificationItem notification) {
    final reactionName = notification.reaction?.name.trim().toLowerCase() ?? '';
    return switch (reactionName) {
      'like' => Colors.blue,
      'love' => Colors.pinkAccent,
      'haha' || 'funny' || 'wow' || 'sad' => Colors.amber.shade700,
      'angry' => Colors.deepOrange,
      _ => Colors.pinkAccent,
    };
  }
}

final class _NotificationListEntry {
  const _NotificationListEntry._({this.sectionTitle, this.notification});

  const _NotificationListEntry.section(String title)
    : this._(sectionTitle: title);
  const _NotificationListEntry.item(NotificationItem notification)
    : this._(notification: notification);

  final String? sectionTitle;
  final NotificationItem? notification;
}
