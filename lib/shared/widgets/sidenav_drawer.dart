import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/utils/auth_capability_helper.dart';
import 'package:veryfyd/features/connection/blocs/connections_bloc.dart';
import 'package:veryfyd/features/invite/pages/invite_friends_page.dart';
import 'package:veryfyd/features/connection/models/connection_list_model.dart';
import 'package:veryfyd/features/connection/services/connections_cache.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/pages/creator_studio_dashboard_page.dart';
import 'package:veryfyd/features/post/pages/saved_posts_page.dart';
import 'package:veryfyd/features/profile/pages/user_profile_view.dart';
import 'package:veryfyd/features/profile/pages/verification_documents_page.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/features/connection/pages/connection_request_page.dart';
import 'package:veryfyd/features/group/pages/groups_page.dart';
import 'package:veryfyd/features/help_desk/pages/help_desk_page.dart';
import 'package:veryfyd/features/settings/pages/account_settings_page.dart';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';
import 'package:veryfyd/shared/widgets/fullscreen_video_player.dart';

/// The Verification entry of the side menu. Set to false to hide it;
/// the page and its route are untouched either way.
const bool _showVerificationMenu = true;

class SideNavDrawer extends StatelessWidget {
  const SideNavDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final drawerWidth =
        (MediaQuery.of(context).size.width * 0.82)
            .clamp(280.0, 360.0)
            .toDouble();

    return Consumer<ThemeService>(
      builder: (context, themeService, child) {
        final isDark = themeService.isDarkMode;
        final drawerColor = AppColors.getSurface(context);
        final subtleTextColor =
            isDark
                ? const Color(0xFF9EA4B7)
                : AppColors.getTextSecondary(context);
        final dividerColor = AppColors.getDivider(
          context,
        ).withValues(alpha: isDark ? 0.65 : 0.9);

        final user = context.watch<UserProvider>().user;
        final capabilities = AuthCapabilityHelper.capabilitiesOf(context);
        final firstName = user.firstName?.trim() ?? '';
        final lastName = user.lastName?.trim() ?? '';
        final fullName = '$firstName $lastName'.trim();
        final userName = user.profile?.userName?.trim() ?? '';
        final displayName =
            fullName.isNotEmpty
                ? fullName
                : (userName.isNotEmpty ? '@$userName' : 'Veryfyd User');
        final subtitle = userName.isNotEmpty ? '@$userName' : 'Veryfyd Member';

        return Drawer(
          width: drawerWidth,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(26),
              bottomLeft: Radius.circular(26),
            ),
          ),
          backgroundColor: drawerColor,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Image.asset(AppColors.logoPath, width: 22, height: 22),
                      const SizedBox(width: 8),
                      Text(
                        'Veryfyd',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: AppColors.getTextPrimary(context),
                          letterSpacing: -0.4,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      CircularProfilePicture(
                        imageUrl: user.profile?.profilePic,
                        radius: 22,
                        useAppImage: true,
                        containerName: 'user',
                        backgroundColor: AppColors.getCardSurface(context),
                        iconColor: AppColors.getTextHint(context),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.getTextPrimary(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: subtleTextColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    height: 1,
                    color: dividerColor,
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        _navItem(
                          icon: Icons.home_rounded,
                          label: 'Feeds',
                          routeNames: const ['/', '/home'],
                          context: context,
                          isDark: isDark,
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.of(context).pushNamed('/home');
                          },
                        ),
                        _navItem(
                          icon: Icons.people_alt_rounded,
                          label: 'Connections',
                          routeNames: const ['/connections'],
                          context: context,
                          isDark: isDark,
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                settings: const RouteSettings(
                                  name: '/connections',
                                ),
                                builder:
                                    (context) => BlocProvider(
                                      create:
                                          (context) => ConnectionsBloc(
                                            apiClient: ApiClient.shared(),
                                            profileRepository:
                                                ProfileRepository(),
                                          ),
                                      child: const ConnectionRequestPage(
                                        initialTabIndex: 2,
                                      ),
                                    ),
                              ),
                            );
                          },
                        ),
                        _navItem(
                          icon: Icons.person_add_alt_1_outlined,
                          label: 'Invite Friends',
                          routeNames: const ['/invite-friends'],
                          context: context,
                          isDark: isDark,
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                settings: const RouteSettings(
                                  name: '/invite-friends',
                                ),
                                builder: (context) => const InviteFriendsPage(),
                              ),
                            );
                          },
                        ),
                        if (capabilities.hasFullUnlimitedSystemAccess ||
                            capabilities.canViewNetworksAndGroups)
                          _navItem(
                            icon: Icons.groups_2_outlined,
                            label: 'Communities',
                            routeNames: const ['/groups'],
                            context: context,
                            isDark: isDark,
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  settings: const RouteSettings(
                                    name: '/groups',
                                  ),
                                  builder: (context) => const GroupsPage(),
                                ),
                              );
                            },
                          ),
                        if (capabilities.hasFullUnlimitedSystemAccess ||
                            capabilities.canAddMinor)
                          _navItem(
                            icon: Icons.family_restroom_outlined,
                            label: 'Manage Children',
                            routeNames: const ['/manage-children'],
                            context: context,
                            isDark: isDark,
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.of(
                                context,
                              ).pushNamed('/manage-children');
                            },
                          ),
                        _navItem(
                          icon: Icons.bookmark_border_rounded,
                          label: 'Saved Posts',
                          routeNames: const ['/saved-posts'],
                          context: context,
                          isDark: isDark,
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                settings: const RouteSettings(
                                  name: '/saved-posts',
                                ),
                                builder: (context) => const SavedPostsPage(),
                              ),
                            );
                          },
                        ),
                        if (capabilities.hasFullUnlimitedSystemAccess ||
                            capabilities.canAccessAnalytics)
                          _navItem(
                            icon: Icons.insights_rounded,
                            label: 'Creator Studio',
                            routeNames: const ['/creator-studio'],
                            context: context,
                            isDark: isDark,
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  settings: const RouteSettings(
                                    name: '/creator-studio',
                                  ),
                                  builder:
                                      (context) =>
                                          const CreatorStudioDashboardPage(),
                                ),
                              );
                            },
                          ),
                        _navItem(
                          icon: Icons.person_outline_rounded,
                          label: 'Profile',
                          routeNames: const ['/profile'],
                          context: context,
                          isDark: isDark,
                          onTap: () {
                            if (!AuthCapabilityHelper.hasAccess(
                              context,
                              (capabilities) => capabilities.canViewOwnProfile,
                            )) {
                              AuthCapabilityHelper.showLevelRestrictionDialog(
                                context,
                                message:
                                    'Your account does not currently allow viewing your own profile.',
                              );
                              return;
                            }

                            Navigator.pop(context);
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                settings: const RouteSettings(name: '/profile'),
                                builder:
                                    (context) => MultiBlocProvider(
                                      providers: [
                                        BlocProvider<ConnectionsBloc>(
                                          create:
                                              (_) => ConnectionsBloc(
                                                apiClient: ApiClient.shared(),
                                                profileRepository:
                                                    ProfileRepository(),
                                              ),
                                        ),
                                      ],
                                      child: const UserProfileViewPage(),
                                    ),
                              ),
                            );
                          },
                        ),
                        if (_showVerificationMenu)
                          _navItem(
                            icon: Icons.verified_user_outlined,
                            label: 'Verification',
                            routeNames: const ['/verification-documents'],
                            context: context,
                            isDark: isDark,
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  settings: const RouteSettings(
                                    name: '/verification-documents',
                                  ),
                                  builder:
                                      (_) => const VerificationDocumentsPage(),
                                ),
                              );
                            },
                          ),
                        _navItem(
                          icon: Icons.settings_outlined,
                          label: 'Settings',
                          routeNames: const ['/settings'],
                          context: context,
                          isDark: isDark,
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                settings: const RouteSettings(
                                  name: '/settings',
                                ),
                                builder:
                                    (context) => const AccountSettingsPage(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          height: 1,
                          color: AppColors.getDivider(
                            context,
                          ).withValues(alpha: isDark ? 0.65 : 0.9),
                        ),
                        const SizedBox(height: 10),
                        _suggestedConnectionsShortcut(
                          context: context,
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                settings: const RouteSettings(
                                  name: '/connections',
                                ),
                                builder:
                                    (context) => BlocProvider(
                                      create:
                                          (context) => ConnectionsBloc(
                                            apiClient: ApiClient.shared(),
                                            profileRepository:
                                                ProfileRepository(),
                                          ),
                                      child: const ConnectionRequestPage(),
                                    ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _friendsShortcut(
                                context: context,
                                onTap: () {
                                  Navigator.pop(context);
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      settings: const RouteSettings(
                                        name: '/connections',
                                      ),
                                      builder:
                                          (context) => BlocProvider(
                                            create:
                                                (context) => ConnectionsBloc(
                                                  apiClient: ApiClient.shared(),
                                                  profileRepository:
                                                      ProfileRepository(),
                                                ),
                                            child: const ConnectionRequestPage(
                                              initialTabIndex: 2,
                                            ),
                                          ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _squareShortcut(
                                context: context,
                                icon: Icons.movie_creation_outlined,
                                label: 'Videos',
                                onTap: () {
                                  final navigator = Navigator.of(context);
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );
                                  navigator.pop();
                                  unawaited(
                                    _openRandomVideoShortcut(
                                      navigator: navigator,
                                      messenger: messenger,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    height: 1,
                    color: dividerColor,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _footerAction(
                          context: context,
                          icon: Icons.support_agent_rounded,
                          label: 'Help Desk',
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                settings: const RouteSettings(
                                  name: '/help-desk',
                                ),
                                builder:
                                    (context) =>
                                        HelpDeskPage(userName: userName),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _footerAction(
                          context: context,
                          icon: Icons.logout_rounded,
                          label: 'Log Out',
                          onTap: () {
                            Navigator.pop(context);
                            _confirmLogout(context);
                          },
                          isDestructive: true,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openRandomVideoShortcut({
    required NavigatorState navigator,
    required ScaffoldMessengerState messenger,
  }) async {
    try {
      final videoItems = await _loadVideoFeedItemsForShortcut();
      if (videoItems.isEmpty) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('No videos available right now.')),
          );
        return;
      }

      final firstItem = videoItems.first;
      await prewarmFullscreenVideoFeed(
        containerName: 'user',
        videoFeedItems: videoItems,
        currentVideoFileId: firstItem.fileId,
      );
      await navigator.push(
        MaterialPageRoute(
          builder:
              (_) => FullScreenVideoPlayer(
                videoUrl: '',
                videoFeedItems: videoItems,
                currentVideoFileId: firstItem.fileId,
                containerName: 'user',
                hydrateWithGlobalFeed: true,
              ),
        ),
      );
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Unable to open videos right now.')),
        );
    }
  }

  Future<List<VideoFeedItem>> _loadVideoFeedItemsForShortcut() async {
    final repository = PostRepository(apiClient: ApiClient.shared());
    final videoItems = <VideoFeedItem>[];
    final seen = <String>{};

    const pageSize = 20;
    const maxPagesToScan = 5;
    var currentPage = 1;
    var hasNextPage = true;

    while (hasNextPage && currentPage <= maxPagesToScan) {
      final response = await repository.getPostsPaginated(
        currentPage,
        pageSize,
      );
      for (final post in response.items) {
        final authorId = post.author.id.trim();
        final authorFullName = post.author.fullName.trim();
        final authorProfilePic = post.author.profile.profilePic.trim();
        final postContent = post.content.trim();

        for (final mediaEntry in post.images) {
          final videoId = _extractVideoFileId(mediaEntry);
          if (videoId == null || videoId.isEmpty) continue;
          if (!seen.add(videoId)) continue;

          videoItems.add(
            VideoFeedItem(
              fileId: videoId,
              postId: post.id.trim().isEmpty ? null : post.id.trim(),
              authorId: authorId.isEmpty ? null : authorId,
              authorFullName: authorFullName.isEmpty ? null : authorFullName,
            authorNickname: post.author.profile.userName,
            authorUseNickname: post.author.profile.useNickname,
              authorProfilePicFileId:
                  authorProfilePic.isEmpty ? null : authorProfilePic,
              authorUserLevel: post.author.userLevel,
              postContent: postContent.isEmpty ? null : postContent,
              commentCount: post.commentsCount,
              shareCount: post.shareCount,
              viewCount: post.viewCount,
            ),
          );
        }
      }

      hasNextPage = response.hasNextPage;
      currentPage++;
    }

    return videoItems;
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
      // Non-JSON media entries are handled below.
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

  bool _isDirectUrl(String value) {
    return value.startsWith('http://') || value.startsWith('https://');
  }

  Widget _suggestedConnectionsShortcut({
    required BuildContext context,
    required VoidCallback onTap,
  }) {
    final textColor = AppColors.getTextPrimary(context);
    final borderColor = AppColors.getDivider(context).withValues(alpha: 0.85);

    return SizedBox(
      width: double.infinity,
      height: 96,
      child: Material(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.person_add_alt_1_outlined,
                  size: 24,
                  color: textColor,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Suggested Connections',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _friendsShortcut({
    required BuildContext context,
    required VoidCallback onTap,
  }) {
    final textColor = AppColors.getTextPrimary(context);
    final borderColor = AppColors.getDivider(context).withValues(alpha: 0.85);
    final overlayColor = AppColors.getCardSurface(
      context,
    ).withValues(alpha: 0.62);

    return AspectRatio(
      aspectRatio: 1,
      child: Material(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: const _AutoSlidingFriendAvatars(),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          overlayColor.withValues(alpha: 0.5),
                          overlayColor,
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.group_outlined, size: 24, color: textColor),
                      const Spacer(),
                      Text(
                        'Connections',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textColor,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _squareShortcut({
    required BuildContext context,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final textColor = AppColors.getTextPrimary(context);
    final borderColor = AppColors.getDivider(context).withValues(alpha: 0.85);

    return AspectRatio(
      aspectRatio: 1,
      child: Material(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 24, color: textColor),
                const Spacer(),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _navItem({
    required IconData icon,
    required String label,
    required List<String> routeNames,
    required BuildContext context,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final String? currentRoute = ModalRoute.of(context)?.settings.name;
    final bool isActive =
        currentRoute != null &&
        routeNames.any((route) => currentRoute == route);
    final highlightColor =
        isDark ? const Color(0xFF0D1018) : const Color(0xFFF4EEF9);
    final iconColor =
        isActive
            ? AppColors.getPrimary(context)
            : AppColors.getTextPrimary(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: isActive ? highlightColor : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: isActive ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 22, color: iconColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: iconColor,
                  ),
                ),
              ),
              if (isActive)
                Icon(
                  Icons.circle,
                  size: 8,
                  color: AppColors.getPrimary(context),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _footerAction({
    required BuildContext context,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isDestructive = false,
  }) {
    final baseColor =
        isDestructive
            ? AppColors.errorColor(context)
            : AppColors.getTextPrimary(context);
    final borderColor = AppColors.getDivider(context).withValues(alpha: 0.85);

    return Material(
      color: AppColors.getCardSurface(context),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: baseColor),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      color: baseColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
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

  void _confirmLogout(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Logout'),
          content: const Text('Are you sure you want to logout?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                context.read<AuthBloc>().add(AuthLogoutEvent());
                Navigator.of(context).pushReplacementNamed('/login');
              },
              child: Text(
                'Logout',
                style: TextStyle(color: AppColors.errorColor(context)),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AutoSlidingFriendAvatars extends StatefulWidget {
  const _AutoSlidingFriendAvatars();

  @override
  State<_AutoSlidingFriendAvatars> createState() =>
      _AutoSlidingFriendAvatarsState();
}

class _AutoSlidingFriendAvatarsState extends State<_AutoSlidingFriendAvatars> {
  static const int _pageSize = 20;
  static const int _maxAvatarCount = 12;

  final ApiClient _apiClient = ApiClient.shared();
  late final PageController _pageController;

  Timer? _autoSlideTimer;
  int _pageIndex = 1000;
  bool _isLoading = true;
  List<String> _avatarFileIds = const [];

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _pageIndex);
    _loadFriendAvatars();
  }

  @override
  void dispose() {
    _autoSlideTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadFriendAvatars() async {
    try {
      // The avatars only need the first few: read them from the shared list.
      final connections =
          (await ConnectionsCache.instance.ensureLoaded()).take(_pageSize);
      final avatarFileIds = <String>[];

      for (final connection in connections) {
        if (connection.shouldBeHidden) continue;
        final fileId = connection.profilePic.trim();
        if (fileId.isEmpty || avatarFileIds.contains(fileId)) continue;
        avatarFileIds.add(fileId);
        if (avatarFileIds.length >= _maxAvatarCount) break;
      }

      if (!mounted) return;
      setState(() {
        _avatarFileIds = avatarFileIds;
        _isLoading = false;
      });
      _startAutoSlide();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _avatarFileIds = const [];
        _isLoading = false;
      });
    }
  }

  void _startAutoSlide() {
    _autoSlideTimer?.cancel();
    if (_avatarFileIds.length < 2) return;

    _autoSlideTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted || !_pageController.hasClients) return;

      _pageIndex++;
      _pageController.animateToPage(
        _pageIndex,
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.getDivider(context).withValues(alpha: 0.3),
        ),
      );
    }

    if (_avatarFileIds.isEmpty) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.getDivider(context).withValues(alpha: 0.25),
        ),
      );
    }

    return PageView.builder(
      controller: _pageController,
      physics: const NeverScrollableScrollPhysics(),
      itemBuilder: (context, index) {
        final fileId = _avatarFileIds[index % _avatarFileIds.length];
        return AppImage(
          fileId: fileId,
          containerName: 'user',
          fit: BoxFit.cover,
          enableFullscreenView: false,
          placeholder: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.getDivider(context).withValues(alpha: 0.3),
            ),
          ),
          errorWidget: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.getDivider(context).withValues(alpha: 0.25),
            ),
          ),
        );
      },
    );
  }
}
