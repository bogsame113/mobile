import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/utils/pulse_animation.dart';
import 'package:veryfyd/features/announcement/services/announcement_coordinator.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/profile/pages/user_profile_view.dart';
import '../../../core/constants/colors.dart';
import '../../../core/api/api_client.dart';
import '../../post/pages/create_post_page.dart';
import '../../../core/services/vchat_launcher.dart';
import '../../connection/blocs/connections_bloc.dart';
import '../../../data/provider/user_provider.dart';
import '../../profile/repositories/profile_repository.dart';
import '../../notification/bloc/notification_bloc.dart';
import '../../notification/bloc/notification_state.dart';
import '../../notification/pages/notifications_page.dart';
import '../../auth/utils/auth_capability_helper.dart';
import '../../../shared/widgets/circular_profile_picture.dart';

class BottomBar extends StatefulWidget {
  final int currentIndex;
  final VoidCallback? onCreatePostPressed;
  final VoidCallback? onHomePressed;
  final bool showCreatePostButton;

  const BottomBar({
    super.key,
    required this.currentIndex,
    this.onCreatePostPressed,
    this.onHomePressed,
    this.showCreatePostButton = true,
  });

  @override
  State<BottomBar> createState() => _BottomBarState();
}

class _BottomBarState extends State<BottomBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _notificationHeartbeatController;

  void _showCapabilityMessage(String message) {
    AuthCapabilityHelper.showLevelRestrictionDialog(context, message: message);
  }

  @override
  void initState() {
    super.initState();
    _notificationHeartbeatController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void dispose() {
    _notificationHeartbeatController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.getSurface(context),
        boxShadow: [
          BoxShadow(
            color: AppColors.getTextPrimary(context).withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildNavItem(0, Icons.home_outlined, context),
              _buildNotificationBell(context),
              widget.showCreatePostButton
                  ? _buildCreatePostButton(context)
                  : const SizedBox(width: 56, height: 56),
              _buildNavItem(3, Icons.chat_bubble_outline, context),
              _buildProfileItem(context),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openMessengerChat(BuildContext context) async {
    if (!AuthCapabilityHelper.hasAccess(
      context,
      (capabilities) => capabilities.canMakeCallsAndVideoCalls,
    )) {
      _showCapabilityMessage(
        'Your account does not currently allow chat or call access.',
      );
      return;
    }

    final currentUserId =
        Provider.of<UserProvider>(context, listen: false).user.id;
    final opened = await VChatLauncher.open(currentUserId);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to open VChat or its app store listing.'),
        ),
      );
    }
  }

  Widget _buildNavItem(int index, IconData icon, BuildContext context) {
    final isSelected = index == widget.currentIndex;

    return GestureDetector(
      onTap: () {
        if (index == 3) {
          _openMessengerChat(context);
          return;
        }
        if (index == widget.currentIndex) {
          switch (index) {
            case 0:
              widget.onHomePressed?.call();
              break;
          }
        } else {
          switch (index) {
            case 0:
              break;
          }
        }
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        child: Icon(
          icon,
          color:
              isSelected
                  ? AppColors.getPrimary(context)
                  : AppColors.getTextSecondary(context),
          size: 28,
        ),
      ),
    );
  }

  Widget _buildNotificationBell(BuildContext context) {
    final isSelected = 1 == widget.currentIndex;
    const bellIconSize = 24.0;

    return GestureDetector(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            settings: const RouteSettings(name: '/notifications'),
            builder: (context) => const NotificationsPage(),
          ),
        );
      },
      child: ValueListenableBuilder<int>(
       valueListenable: AnnouncementCoordinator.shared.unseen,
       builder: (context, unseenAnnouncements, _) => BlocBuilder<NotificationBloc, NotificationState>(
        builder: (context, state) {
          int unreadCount = 0;
          if (state is NotificationLoadedState) {
            unreadCount = state.unreadCount;
          }
          // announcements the admin published that the person has not yet seen in the bell count too
          unreadCount += unseenAnnouncements;
          final hasUnread = unreadCount > 0;
          _notificationHeartbeatController.pulseWhileAfterFrame(
            hasUnread,
            isMounted: () => mounted,
          );
          final iconColor =
              isSelected
                  ? AppColors.getPrimary(context)
                  : AppColors.getTextSecondary(context);

          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                child:
                    hasUnread
                        ? AnimatedBuilder(
                          animation: _notificationHeartbeatController,
                          builder: (context, _) {
                            final t = Curves.easeInOut.transform(
                              _notificationHeartbeatController.value,
                            );
                            final ringColor = AppColors.errorColor(context);
                            final bellShakeWave = math.sin(
                              _notificationHeartbeatController.value *
                                  math.pi *
                                  6,
                            );
                            final bellAngle =
                                (math.pi / 180) * (5.0 * bellShakeWave);
                            final bellLift = -0.7 * t;

                            return Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.center,
                              children: [
                                ...List<Widget>.generate(3, (index) {
                                  final size = 24.0 - (index * 2.5) + (1.2 * t);
                                  final ringAlpha = (0.44 -
                                          (index * 0.13) +
                                          (0.2 * t))
                                      .clamp(0.08, 1.0);
                                  return Container(
                                    width: size,
                                    height: size,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: ringColor.withValues(
                                          alpha: ringAlpha,
                                        ),
                                        width: 1,
                                      ),
                                    ),
                                  );
                                }),
                                Transform.translate(
                                  offset: Offset(0, bellLift),
                                  child: Transform.rotate(
                                    angle: bellAngle,
                                    child: Icon(
                                      Icons.notifications_outlined,
                                      color: iconColor,
                                      size: bellIconSize,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        )
                        : Icon(
                          Icons.notifications_outlined,
                          color: iconColor,
                          size: bellIconSize,
                        ),
              ),
              if (hasUnread)
                Positioned(
                  top: 6,
                  right: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 18,
                      minHeight: 16,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.errorColor(context),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.getSurface(context),
                        width: 1.5,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        unreadCount > 99 ? '99+' : unreadCount.toString(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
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

  Widget _buildCreatePostButton(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: AppColors.getPrimary(context),
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: AppColors.getPrimary(context).withValues(alpha: 0.4),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipOval(
        child: IconButton(
          style: AppButtonStyles.circularPrimary(context),
          icon: const Icon(
            Icons.add,
            color: AppButtonStyles.foreground,
            size: 30,
          ),
          onPressed:
              widget.onCreatePostPressed ??
              () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (context) => const CreatePostPage()),
                );
              },
        ),
      ),
    );
  }

  Widget _buildProfileItem(BuildContext context) {
    final isSelected = 4 == widget.currentIndex;

    return GestureDetector(
      onTap: () {
        if (!AuthCapabilityHelper.hasAccess(
          context,
          (capabilities) => capabilities.canViewOwnProfile,
        )) {
          _showCapabilityMessage(
            'Your account does not currently allow viewing your own profile.',
          );
          return;
        }

        Navigator.push(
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
                  child: const UserProfileViewPage(),
                ),
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(8),
        child: Consumer<UserProvider>(
          builder: (context, userProvider, child) {
            final profilePicFileId = userProvider.user.profile?.profilePic;

            return Stack(
              children: [
                if (profilePicFileId != null && profilePicFileId.isNotEmpty)
                  CircularProfilePicture(
                    key: ValueKey('bottom_bar_profile_$profilePicFileId'),
                    imageUrl: profilePicFileId,
                    radius: 14,
                    useAppImage: true,
                    containerName: 'user',
                    backgroundColor:
                        isSelected
                            ? AppColors.getPrimary(context)
                            : AppColors.getSurface(context),
                    iconColor: AppColors.getTextSecondary(context),
                    fallbackChild: Icon(
                      Icons.person,
                      size: 14,
                      color: AppColors.getTextSecondary(context),
                    ),
                  )
                else
                  CircleAvatar(
                    radius: 14,
                    backgroundColor:
                        isSelected
                            ? AppColors.getPrimary(context)
                            : AppColors.getSurface(context),
                    child: Icon(
                      Icons.person,
                      size: 14,
                      color: AppColors.getTextSecondary(context),
                    ),
                  ),
                if (isSelected)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.getPrimary(context),
                          width: 2,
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
}
