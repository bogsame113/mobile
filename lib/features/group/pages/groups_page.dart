import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/utils/pulse_animation.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/utils/push_notification_banner.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/utils/auth_capability_helper.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/pages/group_create_page.dart';
import 'package:veryfyd/features/group/pages/group_detail_page.dart';
import 'package:veryfyd/features/group/pages/group_search_page.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/features/post/bloc/post_creation_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_creation_state.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/pages/create_post_page.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/features/profile/pages/user_profile_view.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';
import 'package:veryfyd/shared/widgets/top_bar.dart';
import 'package:veryfyd/shared/widgets/skeleton/skeleton_post_card.dart';

class GroupsPage extends StatefulWidget {
  const GroupsPage({super.key, this.initialTabIndex = feedsTabIndex})
    : assert(initialTabIndex >= feedsTabIndex && initialTabIndex <= myTabIndex);

  static const int feedsTabIndex = 0;
  static const int myTabIndex = 2;

  final int initialTabIndex;

  @override
  State<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends State<GroupsPage>
    with TickerProviderStateMixin {
  static const int _pageSize = 10;

  final GroupRepository _groupRepository = GroupRepository();
  final PostRepository _postRepository = PostRepository();

  late final TabController _tabController;
  late int _tabIndex;

  // ── Scroll-to-top button ─────────────────────────────────────────────────────
  late final AnimationController _scrollToTopArrowController;
  bool _showScrollToTopArrow = false;
  static const double _scrollToTopRevealOffset = 280;
  static const Color _scrollToTopAccent = Color(0xFFF6CF4A);

  // ── My Communities tab ──────────────────────────────────────────────────────
  final ScrollController _feedsScrollController = ScrollController();
  final ScrollController _myScrollController = ScrollController();
  final List<Group> _myGroups = <Group>[];
  final List<GroupInvitation> _invitations = <GroupInvitation>[];
  final Set<String> _invitationActionGroupIds = <String>{};
  /// groupId → pending post count; only populated for administrable communities.
  final Map<String, int> _pendingPostsCount = <String, int>{};
  bool _isLoadingMyInitial = true;
  bool _isLoadingMyMore = false;
  bool _hasNextMyPage = false;
  int _currentMyPage = 1;
  String? _myErrorMessage;

  // ── All tab ─────────────────────────────────────────────────────────────────
  final ScrollController _allScrollController = ScrollController();
  final List<Group> _allGroups = <Group>[];
  bool _isLoadingAllInitial = true;
  bool _isLoadingAllMore = false;
  bool _hasNextAllPage = false;
  int _currentAllPage = 1;
  String? _allErrorMessage;

  // ── Header visibility (matches feeds homepage scroll behaviour) ──────────
  bool _isVisible = true;
  double _lastScrollPosition = 0;
  DateTime? _lastScrollUpdate;
  static const Duration _scrollThrottleDuration = Duration(milliseconds: 50);

  bool get _canViewGroups =>
      AuthCapabilityHelper.capabilitiesOf(context).canViewNetworksAndGroups;

  bool get _canCreateGroups => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canCreateGroups,
  );

  void _showGroupsRestrictionDialog() {
    AuthCapabilityHelper.showLevelRestrictionDialog(
      context,
      message:
          'Your account does not currently allow accessing communities or networks.',
    );
  }

  Color _primaryActionForeground(BuildContext context) {
    return ThemeData.estimateBrightnessForColor(
              AppColors.getPrimary(context),
            ) ==
            Brightness.dark
        ? Colors.white
        : Colors.black87;
  }

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTabIndex;
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex,
    );
    _scrollToTopArrowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _tabController.addListener(() {
      if (_tabController.indexIsChanging || _tabController.index != _tabIndex) {
        setState(() => _tabIndex = _tabController.index);
      }
    });
    _feedsScrollController.addListener(_onFeedsScroll);
    _myScrollController.addListener(_onMyScroll);
    _allScrollController.addListener(_onAllScroll);
    _loadMyGroups(reset: true);
    _loadAllGroups(reset: true);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _scrollToTopArrowController.dispose();
    _feedsScrollController.dispose();
    _myScrollController.dispose();
    _allScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadMyGroups({required bool reset}) async {
    if (!_canViewGroups) {
      if (mounted) {
        setState(() {
          _isLoadingMyInitial = false;
          _isLoadingMyMore = false;
          _myErrorMessage = null;
          _myGroups.clear();
          _invitations.clear();
        });
      }
      return;
    }

    if (_isLoadingMyMore) return;

    if (reset) {
      setState(() {
        _isLoadingMyInitial = true;
        _myErrorMessage = null;
      });
    } else {
      setState(() {
        _isLoadingMyMore = true;
      });
    }

    final nextPage = reset ? 1 : _currentMyPage + 1;

    try {
      final results = await Future.wait<dynamic>([
        _groupRepository.getMyGroups(pageNumber: nextPage, pageSize: _pageSize),
        if (reset)
          _groupRepository.getPendingInvitations(
            pageNumber: 1,
            pageSize: _pageSize,
          ),
      ]);
      final response = results.first as PaginatedGroupsResponse;
      final invitationsResponse =
          reset && results.length > 1
              ? results[1] as PaginatedGroupInvitationsResponse
              : null;

      if (!mounted) return;

      // On reset, fetch pending post counts for administrable communities.
      Map<String, int> pendingCounts = {};
      if (reset) {
        final adminGroups = response.items.where((g) => g.canAdministrate).toList();
        if (adminGroups.isNotEmpty) {
          final countResults = await Future.wait(
            adminGroups.map(
              (g) => _postRepository
                  .getPendingGroupPosts(g.id, pageNumber: 1, pageSize: 1)
                  .then((r) => MapEntry(g.id, r.totalCount))
                  .catchError((_) => MapEntry(g.id, 0)),
            ),
          );
          pendingCounts = Map.fromEntries(countResults);
        }
      }

      if (!mounted) return;

      setState(() {
        if (reset) {
          _invitations
            ..clear()
            ..addAll(invitationsResponse?.items ?? const <GroupInvitation>[]);
          _myGroups
            ..clear()
            ..addAll(response.items);
          _pendingPostsCount
            ..clear()
            ..addAll(pendingCounts);
        } else {
          _myGroups.addAll(response.items);
        }
        _currentMyPage = response.currentPage;
        _hasNextMyPage = response.hasNextPage;
        _isLoadingMyInitial = false;
        _isLoadingMyMore = false;
        _myErrorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoadingMyInitial = false;
        _isLoadingMyMore = false;
        _myErrorMessage = error.toString();
      });
    }
  }

  Future<void> _loadAllGroups({required bool reset}) async {
    if (!_canViewGroups) {
      if (mounted) {
        setState(() {
          _isLoadingAllInitial = false;
          _isLoadingAllMore = false;
          _allErrorMessage = null;
          _allGroups.clear();
        });
      }
      return;
    }

    if (_isLoadingAllMore) return;

    if (reset) {
      setState(() {
        _isLoadingAllInitial = true;
        _allErrorMessage = null;
      });
    } else {
      setState(() {
        _isLoadingAllMore = true;
      });
    }

    final nextPage = reset ? 1 : _currentAllPage + 1;

    try {
      final response = await _groupRepository.getPublicGroups(
        pageNumber: nextPage,
        pageSize: _pageSize,
      );

      if (!mounted) return;

      setState(() {
        if (reset) {
          _allGroups
            ..clear()
            ..addAll(response.items);
        } else {
          _allGroups.addAll(response.items);
        }
        _currentAllPage = response.currentPage;
        _hasNextAllPage = response.hasNextPage;
        _isLoadingAllInitial = false;
        _isLoadingAllMore = false;
        _allErrorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoadingAllInitial = false;
        _isLoadingAllMore = false;
        _allErrorMessage = error.toString();
      });
    }
  }

  Future<void> _refreshMyGroups() async {
    if (!_canViewGroups) return;
    await _loadMyGroups(reset: true);
  }

  Future<void> _refreshAllGroups() async {
    if (!_canViewGroups) return;
    await _loadAllGroups(reset: true);
  }

  void _onFeedsScroll() {
    if (_feedsScrollController.hasClients) {
      _updateVisibilityFromPixels(_feedsScrollController.position.pixels);
    }
  }

  void _onMyScroll() {
    if (_myScrollController.hasClients) {
      _updateVisibilityFromPixels(_myScrollController.position.pixels);
    }
    if (!_myScrollController.hasClients ||
        _isLoadingMyInitial ||
        _isLoadingMyMore ||
        !_hasNextMyPage) return;

    final position = _myScrollController.position;
    if (position.pixels >= position.maxScrollExtent - 240) {
      _loadMyGroups(reset: false);
    }
  }

  void _onAllScroll() {
    if (_allScrollController.hasClients) {
      _updateVisibilityFromPixels(_allScrollController.position.pixels);
    }
    if (!_allScrollController.hasClients ||
        _isLoadingAllInitial ||
        _isLoadingAllMore ||
        !_hasNextAllPage) return;

    final position = _allScrollController.position;
    if (position.pixels >= position.maxScrollExtent - 240) {
      _loadAllGroups(reset: false);
    }
  }

  void _updateVisibilityFromPixels(double currentScroll) {
    final isAtTop = currentScroll <= 0;
    final now = DateTime.now();
    final shouldUpdate = _lastScrollUpdate == null ||
        now.difference(_lastScrollUpdate!) > _scrollThrottleDuration;

    final shouldShowArrow = currentScroll > _scrollToTopRevealOffset;
    if (shouldShowArrow != _showScrollToTopArrow && mounted) {
      setState(() {
        _showScrollToTopArrow = shouldShowArrow;
        _scrollToTopArrowController.pulseWhile(shouldShowArrow);
      });
    }

    if (isAtTop) {
      if (shouldUpdate && !_isVisible) {
        _lastScrollUpdate = now;
        if (mounted) setState(() => _isVisible = true);
      }
    } else if ((currentScroll - _lastScrollPosition).abs() > 15) {
      final newVisibility = currentScroll < _lastScrollPosition;
      if (shouldUpdate && newVisibility != _isVisible) {
        _lastScrollUpdate = now;
        if (mounted) setState(() => _isVisible = newVisibility);
      }
    }
    _lastScrollPosition = currentScroll;
  }

  Future<void> _openCreateGroupPage() async {
    if (!_canCreateGroups) {
      AuthCapabilityHelper.showLevelRestrictionDialog(
        context,
        message: 'Your account does not currently allow creating communities.',
      );
      return;
    }

    final createdGroup = await Navigator.of(
      context,
    ).push<Group>(MaterialPageRoute(builder: (_) => const GroupCreatePage()));

    if (createdGroup == null || !mounted) {
      return;
    }

    setState(() {
      _myGroups.insert(0, createdGroup);
    });
    _tabController.animateTo(2);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Community created successfully.', style: TextStyle(color: AppColors.getOnPrimary(context))),
        backgroundColor: AppColors.getPrimary(context),
      ),
    );
  }

  void _scrollToTop() {
    final controller = _tabIndex == 0
        ? _feedsScrollController
        : _tabIndex == 2
            ? _myScrollController
            : _allScrollController;
    if (controller.hasClients) {
      controller.animateTo(
        0,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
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
                final wave = math.sin(_scrollToTopArrowController.value * math.pi);
                return Transform.translate(offset: Offset(0, -4 * wave), child: child);
              },
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _scrollToTop,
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
                                  color: _scrollToTopAccent.withValues(alpha: 0.18),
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
                                color: _scrollToTopAccent.withValues(alpha: 0.94),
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

  Future<void> _handleFeedsCreatePost() async {
    if (!AuthCapabilityHelper.hasAccess(
      context,
      (capabilities) => capabilities.canCreatePosts,
    )) {
      AuthCapabilityHelper.showLevelRestrictionDialog(
        context,
        message: 'Your account does not currently allow creating posts.',
      );
      return;
    }

    final canPostByVerification =
        context.read<UserProvider>().user.canCreatePostsByVerification;
    if (!canPostByVerification) {
      PushNotificationBanner.show(
        messenger: ScaffoldMessenger.maybeOf(context),
        message: 'Please verify your account to create posts.',
        position: PushNotificationBannerPosition.bottom,
      );
      return;
    }

    final joinedGroups = _myGroups.where((g) => g.isJoined).toList();
    if (joinedGroups.isEmpty) {
      PushNotificationBanner.show(
        messenger: ScaffoldMessenger.maybeOf(context),
        message: 'Join a community first to create a post.',
        position: PushNotificationBannerPosition.bottom,
      );
      return;
    }

    final selected = await showModalBottomSheet<Group>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _CommunityPickerSheet(communities: joinedGroups),
    );

    if (selected == null || !mounted) return;

    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => CreatePostPage(
          groupId: selected.id,
          groupName: selected.name,
          groupCoverPhotoFileId: selected.coverPhotoUrl.trim().isNotEmpty
              ? selected.coverPhotoUrl
              : null,
          titleText: 'Create Community Post',
          submitLabel: 'Post to Community',
        ),
      ),
    );

    if (!mounted) return;
    if (result == CreatePostPage.startedResult) {
      PushNotificationBanner.show(
        messenger: ScaffoldMessenger.maybeOf(context),
        message: 'Uploading in progress…',
        position: PushNotificationBannerPosition.bottom,
      );
    }
  }

  Widget _buildFeedsPostButton() {
    const buttonSize = 56.0;
    return BlocBuilder<PostCreationBloc, PostCreationState>(
      buildWhen: (previous, current) {
        final prevInProgress = previous is PostCreationInProgress;
        final currInProgress = current is PostCreationInProgress;
        if (prevInProgress != currInProgress) return true;
        if (previous is PostCreationInProgress && current is PostCreationInProgress) {
          return previous.progress != current.progress || previous.stage != current.stage;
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
            onTap: inProgress ? null : _handleFeedsCreatePost,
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

  Widget _buildCreatePostButton() {
    const buttonSize = 56.0;
    return Material(
      type: MaterialType.transparency,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        overlayColor: AppButtonStyles.overlay,
        onTap: _openCreateGroupPage,
        customBorder: const CircleBorder(),
        child: Ink(
          width: buttonSize,
          height: buttonSize,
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
          child: const Center(
            child: Icon(Icons.add, color: AppButtonStyles.foreground, size: 30),
          ),
        ),
      ),
    );
  }

  Future<void> _openGroupDetail(Group group) async {
    if (!_canViewGroups) {
      _showGroupsRestrictionDialog();
      return;
    }

    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => GroupDetailPage(group: group)));

    if (!mounted) {
      return;
    }

    _refreshMyGroups();
  }

  Future<void> _respondToInvitation(
    GroupInvitation invitation, {
    required bool accept,
  }) async {
    if (!_canViewGroups) {
      _showGroupsRestrictionDialog();
      return;
    }

    final groupId = invitation.organizationId.trim();
    if (groupId.isEmpty || _invitationActionGroupIds.contains(groupId)) {
      return;
    }

    setState(() {
      _invitationActionGroupIds.add(groupId);
    });

    try {
      await _groupRepository.respondToInvitation(
        groupId: groupId,
        accept: accept,
      );

      var joinedChat = false;
      if (accept) {
        final shouldJoinChat = await _showJoinChatConfirmation(invitation);
        if (!mounted) {
          return;
        }

        if (shouldJoinChat) {
          await _groupRepository.acceptChatJoinRequest(groupId: groupId);
          joinedChat = true;
        }
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _invitations.removeWhere(
          (pending) => pending.organizationId.trim() == groupId,
        );
      });

      await _refreshMyGroups();

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        buildCommunityInvitationResultSnackBar(
          context,
          message: accept
              ? joinedChat
                  ? 'You joined ${invitation.organizationName} and its chat.'
                  : 'You joined ${invitation.organizationName}.'
              : 'Invitation declined.',
          accepted: accept,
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
          _invitationActionGroupIds.remove(groupId);
        });
      }
    }
  }

  Future<bool> _showJoinChatConfirmation(GroupInvitation invitation) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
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
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppColors.getPrimary(
                          context,
                        ).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        Icons.chat_bubble_outline_rounded,
                        color: AppColors.getPrimary(context),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'Join the group chat?',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.getTextPrimary(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  'You have accepted the invitation to ${invitation.organizationName}. Would you like to join the group chat as well?',
                  style: TextStyle(
                    height: 1.45,
                    color: AppColors.getTextSecondary(context),
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(sheetContext).pop(false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.getTextPrimary(context),
                          side: BorderSide(
                            color: AppColors.getDivider(context),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('Not now'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(sheetContext).pop(true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.getPrimary(context),
                          foregroundColor: _primaryActionForeground(context),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('Join chat'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    return result ?? false;
  }

  Future<void> _showInvitationGroupInfo(GroupInvitation invitation) async {
    if (!_canViewGroups) {
      _showGroupsRestrictionDialog();
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.getBackground(context),
      builder: (sheetContext) {
        return SafeArea(
          child: FractionallySizedBox(
            heightFactor: 0.76,
            child: FutureBuilder<Group>(
              future: _groupRepository.getGroupById(invitation.organizationId),
              builder: (context, snapshot) {
                final group = snapshot.data;
                final createdLabel =
                    group != null
                        ? DateFormat(
                          'MMM d, y',
                        ).format(group.createdAt.toLocal())
                        : null;

                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              invitation.organizationName,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: AppColors.getTextPrimary(context),
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(sheetContext).pop(),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        invitation.invitedBy != null
                            ? 'Invited by ${invitation.invitedBy!.fullName}'
                            : invitation.isPublic
                                ? 'Public community invitation'
                                : 'Private community invitation',
                        style: TextStyle(
                          color: AppColors.getTextSecondary(context),
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (snapshot.connectionState == ConnectionState.waiting)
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
                                  height: 1.45,
                                  color: AppColors.getTextSecondary(context),
                                ),
                              ),
                            ),
                          ),
                        )
                      else if (group == null)
                        Expanded(
                          child: Center(
                            child: Text(
                              'Unable to load this community right now.',
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                          ),
                        )
                      else
                        Expanded(
                          child: SingleChildScrollView(
                            child: Container(
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: AppColors.getCardSurface(context),
                                borderRadius: BorderRadius.circular(22),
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
                                        width: 54,
                                        height: 54,
                                        decoration: BoxDecoration(
                                          color: AppColors.getPrimary(
                                            context,
                                          ).withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(
                                            18,
                                          ),
                                        ),
                                        child: Icon(
                                          group.isInviteOnly
                                              ? Icons.visibility_off_outlined
                                              : group.isPublic
                                                  ? Icons.groups_2_outlined
                                                  : Icons.lock_outline,
                                          color: AppColors.getPrimary(context),
                                          size: 28,
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              group.name,
                                              style: TextStyle(
                                                fontSize: 20,
                                                fontWeight: FontWeight.w800,
                                                color: AppColors.getTextPrimary(
                                                  context,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              group.isInviteOnly
                                                  ? 'Invite-Only community'
                                                  : group.isPublic
                                                      ? 'Public community'
                                                      : 'Private community',
                                              style: TextStyle(
                                                color:
                                                    AppColors.getTextSecondary(
                                                      context,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (group.description.trim().isNotEmpty) ...[
                                    const SizedBox(height: 16),
                                    Text(
                                      group.description,
                                      style: TextStyle(
                                        height: 1.45,
                                        color: AppColors.getTextSecondary(
                                          context,
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 16),
                                  Row(
                                    children: [
                                      CircularProfilePicture(
                                        imageUrl: group.creator.profilePic,
                                        radius: 18,
                                        useAppImage: true,
                                        containerName: 'user',
                                        backgroundColor: AppColors.getSurface(
                                          context,
                                        ),
                                        iconColor: AppColors.getTextSecondary(
                                          context,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          'Created by ${group.creator.fullName}',
                                          style: TextStyle(
                                            color: AppColors.getTextSecondary(
                                              context,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      _buildMetaChip(
                                        context,
                                        Icons.group_outlined,
                                        '${group.memberCount} members',
                                      ),
                                      if (createdLabel != null)
                                        _buildMetaChip(
                                          context,
                                          Icons.schedule_outlined,
                                          createdLabel,
                                        ),
                                    ],
                                  ),
                                  if (group.tags.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: group.tags.map((tag) => GestureDetector(
                                        onTap: () => Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => GroupSearchPage(initialQuery: '#$tag'),
                                          ),
                                        ),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: AppColors.getPrimary(context).withValues(alpha: 0.1),
                                            borderRadius: BorderRadius.circular(999),
                                            border: Border.all(
                                              color: AppColors.getPrimary(context).withValues(alpha: 0.3),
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
                                      )).toList(),
                                    ),
                                  ],
                                ],
                              ),
                            ),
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
  }

  Widget _buildTabBar() {
    final borderColor = AppColors.getTextSecondary(context).withValues(alpha: 0.22);
    return Container(
      color: AppColors.getCardSurface(context),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: AppColors.getCardSurface(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: borderColor),
        ),
        child: TabBar(
          controller: _tabController,
          padding: const EdgeInsets.all(4),
          labelPadding: EdgeInsets.zero,
          dividerColor: Colors.transparent,
          labelColor: AppColors.getPrimary(context),
          unselectedLabelColor: AppColors.getTextSecondary(context),
          labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          unselectedLabelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          indicatorSize: TabBarIndicatorSize.tab,
          indicator: BoxDecoration(
            color: AppColors.getBackground(context),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 6,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          tabs: const [
            Tab(
              child: Tooltip(
                message: 'Feeds',
                child: Icon(Icons.dynamic_feed_outlined, semanticLabel: 'Feeds'),
              ),
            ),
            Tab(
              child: Tooltip(
                message: 'All',
                child: Icon(Icons.public_outlined, semanticLabel: 'All'),
              ),
            ),
            Tab(
              child: Tooltip(
                message: 'My Communities',
                child: Icon(Icons.groups_outlined, semanticLabel: 'My Communities'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      floatingActionButton: _tabIndex == 0
          ? _buildFeedsPostButton()
          : _buildCreatePostButton(),
      body: Stack(
        children: [
          Column(
            children: [
              MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: TopBar(
                  title: 'Communities',
                  showBackButton: true,
                  showMenuIcon: false,
                  trailingAction: TextButton(
                    onPressed: _openCreateGroupPage,
                    child: const Text('Create'),
                  ),
                  onSearchPressed:
                      () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const GroupSearchPage(),
                        ),
                      ),
                ),
              ),
              // Collapsing header: tab bar (mirrors feeds homepage)
              ClipRect(
                child: AnimatedAlign(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  heightFactor: _isVisible ? 1.0 : 0.0,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Pill-style tab bar (matches Feeds homepage style)
                      _buildTabBar(),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _CommunityFeedsTab(scrollController: _feedsScrollController),
                    RefreshIndicator(
                      color: AppColors.getPrimary(context),
                      onRefresh: _refreshAllGroups,
                      child: _buildAllBody(context),
                    ),
                    RefreshIndicator(
                      color: AppColors.getPrimary(context),
                      onRefresh: _refreshMyGroups,
                      child: _buildMyBody(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
          _buildScrollToTopButton(),
        ],
      ),
    );
  }

  Widget _buildAllBody(BuildContext context) {
    if (!_canViewGroups) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 120),
        children: [
          _buildEmptyState(
            context,
            icon: Icons.lock_outline_rounded,
            title: 'Communities unavailable',
            message:
                'Your account does not currently allow accessing communities or networks.',
            actionLabel: 'Go Back',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      );
    }

    if (_isLoadingAllInitial) {
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        itemCount: 4,
        itemBuilder: (_, __) => _buildSkeletonCard(context),
      );
    }

    if (_allErrorMessage != null && _allGroups.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 120),
        children: [
          _buildEmptyState(
            context,
            icon: Icons.groups_2_outlined,
            title: 'Unable to load communities',
            message: _allErrorMessage!,
            actionLabel: 'Try Again',
            onPressed: () => _loadAllGroups(reset: true),
          ),
        ],
      );
    }

    if (_allGroups.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 120),
        children: [
          _buildEmptyState(
            context,
            icon: Icons.groups_2_outlined,
            title: 'No public communities yet',
            message: 'Be the first to create a community for others to join.',
            actionLabel: 'Create Community',
            onPressed: _openCreateGroupPage,
          ),
        ],
      );
    }

    return ListView.builder(
      controller: _allScrollController,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      itemCount:
          _allGroups.length + (_hasNextAllPage || _isLoadingAllMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _allGroups.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: CircularProgressIndicator(
                color: AppColors.getPrimary(context),
              ),
            ),
          );
        }
        return _buildGroupCard(context, _allGroups[index]);
      },
    );
  }

  Widget _buildMyBody(BuildContext context) {
    if (!_canViewGroups) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 120),
        children: [
          _buildEmptyState(
            context,
            icon: Icons.lock_outline_rounded,
            title: 'Communities unavailable',
            message:
                'Your account does not currently allow accessing communities or networks.',
            actionLabel: 'Go Back',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      );
    }

    if (_isLoadingMyInitial) {
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        itemCount: 4,
        itemBuilder: (_, __) => _buildSkeletonCard(context),
      );
    }

    if (_myErrorMessage != null && _myGroups.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 120),
        children: [
          _buildEmptyState(
            context,
            icon: Icons.groups_2_outlined,
            title: 'Unable to load communities',
            message: _myErrorMessage!,
            actionLabel: 'Try Again',
            onPressed: () => _loadMyGroups(reset: true),
          ),
        ],
      );
    }

    if (_myGroups.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 120),
        children: [
          if (_invitations.isNotEmpty) ...[
            _buildInvitationsSection(context),
            const SizedBox(height: 24),
          ],
          _buildEmptyState(
            context,
            icon: Icons.groups_2_outlined,
            title: 'No communities yet',
            message: 'Create a community or join one to see it here.',
            actionLabel: 'Create Community',
            onPressed: _openCreateGroupPage,
          ),
        ],
      );
    }

    // Sort: communities with pending posts first, then the rest (preserving
    // original server order within each bucket).
    final sortedGroups = [
      ..._myGroups.where((g) => (_pendingPostsCount[g.id] ?? 0) > 0),
      ..._myGroups.where((g) => (_pendingPostsCount[g.id] ?? 0) == 0),
    ];

    return ListView.builder(
      controller: _myScrollController,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      itemCount:
          (_invitations.isNotEmpty ? 1 : 0) +
          sortedGroups.length +
          (_hasNextMyPage || _isLoadingMyMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (_invitations.isNotEmpty && index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _buildInvitationsSection(context),
          );
        }

        final groupIndex = index - (_invitations.isNotEmpty ? 1 : 0);

        if (groupIndex >= sortedGroups.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: CircularProgressIndicator(
                color: AppColors.getPrimary(context),
              ),
            ),
          );
        }

        return _buildGroupCard(context, sortedGroups[groupIndex]);
      },
    );
  }

  Widget _buildInvitationsSection(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.getDivider(context).withValues(alpha: 0.8),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pending Invitations',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Connected people can join communities you invite them to from here.',
            style: TextStyle(
              height: 1.4,
              color: AppColors.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 14),
          for (final invitation in _invitations) ...[
            _buildInvitationCard(context, invitation),
            if (invitation != _invitations.last) const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _buildInvitationCard(
    BuildContext context,
    GroupInvitation invitation,
  ) {
    final isBusy = _invitationActionGroupIds.contains(
      invitation.organizationId.trim(),
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.getSurface(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.getPrimary(context).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  invitation.isPublic ? Icons.public : Icons.lock_outline,
                  color: AppColors.getPrimary(context),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: () => _showInvitationGroupInfo(invitation),
                      child: Text(
                        invitation.organizationName,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.getPrimary(context),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      invitation.isPublic
                          ? 'Public community invite'
                          : 'Private community invite',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.getTextSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (invitation.invitedBy != null) ...[
            const SizedBox(height: 12),
            GestureDetector(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => UserProfileViewPage(
                    userId: invitation.invitedBy!.id,
                  ),
                ),
              ),
              child: Row(
                children: [
                  CircularProfilePicture(
                    imageUrl: invitation.invitedBy!.profilePic,
                    radius: 14,
                    useAppImage: true,
                    containerName: 'user',
                    backgroundColor: AppColors.getSurface(context),
                    iconColor: AppColors.getTextSecondary(context),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Invited by ${invitation.invitedBy!.fullName}',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.getTextSecondary(context),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: AppColors.getTextSecondary(context),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      isBusy
                          ? null
                          : () =>
                              _respondToInvitation(invitation, accept: false),
                  icon: const Icon(Icons.close, size: 18),
                  label: const Text('Decline'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.errorColor(context),
                    side: BorderSide(color: AppColors.errorColor(context)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed:
                      isBusy
                          ? null
                          : () =>
                              _respondToInvitation(invitation, accept: true),
                  icon: isBusy
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: _primaryActionForeground(context),
                          ),
                        )
                      : const Icon(Icons.check, size: 18),
                  label: const Text('Join'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.getPrimary(context),
                    foregroundColor: _primaryActionForeground(context),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGroupCard(BuildContext context, Group group) {
    final createdLabel = DateFormat(
      'MMM d, y',
    ).format(group.createdAt.toLocal());
    final surfaceColor = AppColors.getCardSurface(context);
    final borderColor = AppColors.getDivider(context).withValues(alpha: 0.8);
    final pendingCount = _pendingPostsCount[group.id] ?? 0;
    final hasPending = pendingCount > 0;

    final hasCover = group.coverPhotoUrl.trim().isNotEmpty;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      color: surfaceColor,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _openGroupDetail(group),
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
                      fileId: group.coverPhotoUrl,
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
                          colors: [
                            Colors.transparent,
                            Color(0xCC000000),
                          ],
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(14, 28, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            group.name,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            group.isInviteOnly
                                ? 'Invite-Only community'
                                : group.isPublic
                                    ? 'Public community'
                                    : 'Private community',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.white.withValues(alpha: 0.75),
                            ),
                          ),
                          if (group.description.trim().isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              group.description,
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
                  if (hasPending)
                    Positioned(
                      top: 10,
                      right: 10,
                      child: _buildPendingBadge(context, pendingCount),
                    ),
                ],
              ),
            Padding(
              padding: EdgeInsets.only(
                top: hasCover ? 12 : 16,
                left: 16,
                right: 16,
                bottom: 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!hasCover) ...[
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: AppColors.getPrimary(
                              context,
                            ).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(
                            group.isInviteOnly
                                ? Icons.visibility_off_outlined
                                : group.isPublic
                                    ? Icons.public
                                    : Icons.lock_outline,
                            color: AppColors.getPrimary(context),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                group.name,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.getTextPrimary(context),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                group.isInviteOnly
                                    ? 'Invite-Only community'
                                    : group.isPublic
                                        ? 'Public community'
                                        : 'Private community',
                                style: TextStyle(
                                  color: AppColors.getTextSecondary(context),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (hasPending) ...[
                          const SizedBox(width: 8),
                          _buildPendingBadge(context, pendingCount),
                        ] else
                          Icon(
                            Icons.chevron_right_rounded,
                            color: AppColors.getTextSecondary(context),
                          ),
                      ],
                    ),
                    if (group.description.trim().isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(
                        group.description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          height: 1.4,
                          color: AppColors.getTextSecondary(context),
                        ),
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
                        '${group.memberCount} members',
                      ),
                      _buildMetaChip(
                        context,
                        Icons.schedule_outlined,
                        createdLabel,
                      ),
                      if (group.isCreator)
                        _buildMetaChip(
                          context,
                          Icons.verified_outlined,
                          'You created this',
                        ),
                    ],
                  ),
                  if (group.tags.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: group.tags.map((tag) => GestureDetector(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => GroupSearchPage(initialQuery: '#$tag'),
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.getPrimary(context).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: AppColors.getPrimary(context).withValues(alpha: 0.3),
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
                      )).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetaChip(BuildContext context, IconData icon, String label) {
    return Container(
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
  }

  Widget _buildPendingBadge(BuildContext context, int count) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.errorColor(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$count ${count == 1 ? 'pending post' : 'pending posts'}',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String message,
    required String actionLabel,
    required VoidCallback onPressed,
  }) {
    return Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: AppColors.getPrimary(context).withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 34, color: AppColors.getPrimary(context)),
        ),
        const SizedBox(height: 18),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: AppColors.getTextPrimary(context),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            height: 1.45,
            color: AppColors.getTextSecondary(context),
          ),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.add_circle_outline),
          label: Text(actionLabel),
          style: AppButtonStyles.primary(context).merge(
            FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSkeletonCard(BuildContext context) {
    final shade = AppColors.getDivider(context).withValues(alpha: 0.18);
    return Container(
      height: 172,
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: shade,
        borderRadius: BorderRadius.circular(20),
      ),
    );
  }
}

@visibleForTesting
SnackBar buildCommunityInvitationResultSnackBar(
  BuildContext context, {
  required String message,
  required bool accepted,
}) {
  final backgroundColor = accepted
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

// ── Community Feeds Tab ────────────────────────────────────────────────────────

// ── Community picker sheet ────────────────────────────────────────────────────

class _CommunityPickerSheet extends StatelessWidget {
  const _CommunityPickerSheet({required this.communities});
  final List<Group> communities;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.55,
      minChildSize: 0.35,
      maxChildSize: 0.85,
      expand: false,
      builder: (ctx, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: AppColors.getSurface(context),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.getDivider(context),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  'Post to Community',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.getTextPrimary(context),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: communities.length,
                  itemBuilder: (context, index) {
                    final group = communities[index];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: group.coverPhotoUrl.isNotEmpty
                            ? AppImage(
                                containerName: 'user',
                                fileId: group.coverPhotoUrl,
                                width: 48,
                                height: 48,
                                fit: BoxFit.cover,
                                borderRadius: 8,
                                enableFullscreenView: false,
                              )
                            : Container(
                                width: 48,
                                height: 48,
                                color: AppColors.getPrimary(context).withValues(alpha: 0.15),
                                child: Icon(
                                  Icons.groups_rounded,
                                  color: AppColors.getPrimary(context),
                                  size: 26,
                                ),
                              ),
                      ),
                      title: Text(
                        group.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppColors.getTextPrimary(context),
                        ),
                      ),
                      subtitle: Text(
                        '${group.memberCount} members',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.getTextSecondary(context),
                        ),
                      ),
                      onTap: () => Navigator.pop(context, group),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── Community Feeds Tab ────────────────────────────────────────────────────────

class _CommunityFeedsTab extends StatefulWidget {
  const _CommunityFeedsTab({required this.scrollController});
  final ScrollController scrollController;

  @override
  State<_CommunityFeedsTab> createState() => _CommunityFeedsTabState();
}

class _CommunityFeedsTabState extends State<_CommunityFeedsTab>
    with AutomaticKeepAliveClientMixin {
  final GroupRepository _groupRepository = GroupRepository();
  ScrollController get _scrollController => widget.scrollController;

  List<Post> _posts = [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasNextPage = true;
  int _loadGeneration = 0;
  String? _errorMessage;

  static const int _pageSize = 10;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _isLoadingMore || !_hasNextPage) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 300) {
      _load(reset: false);
    }
  }

  Future<void> _load({required bool reset}) async {
    if (_isLoadingMore && !reset) return;

    if (reset) {
      _loadGeneration++;
      setState(() {
        _isLoading = true;
        _isLoadingMore = false;
        _errorMessage = null;
        _hasNextPage = true;
      });
    } else {
      setState(() => _isLoadingMore = true);
    }

    // A refresh bumps the generation: a load that started before it is dropped.
    final generation = _loadGeneration;

    try {
      final result = await _groupRepository.getMyCommunityPosts(
        pageSize: _pageSize,
        reset: reset,
      );
      if (!mounted || generation != _loadGeneration) return;

      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage = null;
        if (result.posts.isEmpty) {
          // Nothing came back: stop paging so scrolling cannot fire load after
          // load. Pull-to-refresh starts over.
          _hasNextPage = false;
          if (reset) _posts = [];
          if (_posts.isEmpty && result.incomplete) {
            _errorMessage = 'Unable to load community posts';
          }
          return;
        }
        _hasNextPage = result.hasNextPage;
        if (reset) {
          _posts = result.posts;
        } else {
          final existingIds = _posts.map((p) => p.id).toSet();
          _posts = PostRepository.sortRecentPosts([
            ..._posts,
            ...result.posts.where((p) => !existingIds.contains(p.id)),
          ]);
        }
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage = e.toString();
        // Scrolling must not retry a failed load; refresh / Try again do.
        _hasNextPage = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    if (_isLoading) {
      return ListView.builder(
        padding: const EdgeInsets.only(top: 8, bottom: 120),
        itemCount: 5,
        itemBuilder: (_, __) => const SkeletonPostCard(),
      );
    }

    if (_errorMessage != null && _posts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 48, color: AppColors.getTextHint(context)),
              const SizedBox(height: 16),
              Text(
                'Unable to load community posts',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.getTextPrimary(context),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => _load(reset: true),
                child: Text('Try again', style: TextStyle(color: AppColors.getPrimary(context))),
              ),
            ],
          ),
        ),
      );
    }

    if (_posts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.groups_outlined, size: 56, color: AppColors.getTextHint(context)),
              const SizedBox(height: 16),
              Text(
                'No community posts yet',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.getTextPrimary(context),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Join communities to see posts from them here.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.getTextSecondary(context)),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.getPrimary(context),
      onRefresh: () => _load(reset: true),
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.only(top: 8, bottom: 120),
        itemCount: _posts.length + (_isLoadingMore || _hasNextPage ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _posts.length) {
            return _isLoadingMore
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: CircularProgressIndicator(
                        color: AppColors.getPrimary(context),
                      ),
                    ),
                  )
                : const SizedBox.shrink();
          }
          final post = _posts[index];
          return PostCard(
            key: ValueKey('feed_post_${post.id}'),
            post: post,
            showInviteOnlyGroupHeader: true,
            onPostDeleted: (deletedId) {
              if (mounted) {
                setState(() {
                  _posts.removeWhere((p) => p.id == deletedId);
                });
              }
            },
          );
        },
      ),
    );
  }
}
