import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:veryfyd/features/auth/utils/auth_capability_helper.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import '../../../core/api/api_client.dart';
import '../../../core/constants/colors.dart';
import '../blocs/connections_bloc.dart';
import '../../profile/repositories/profile_repository.dart';
import '../blocs/connections_event.dart';
import '../blocs/connections_state.dart';
import '../blocked_users_store.dart';
import '../models/connection_list_model.dart';
import '../../profile/pages/user_profile_view.dart';
import '../widgets/connection_state_panel.dart';
import '../widgets/user_connection_card.dart';
import '../widgets/user_connection_card_skeleton.dart';

class BlockedUsersPage extends StatefulWidget {
  final String? searchQuery;

  const BlockedUsersPage({super.key, this.searchQuery});

  @override
  State<BlockedUsersPage> createState() => _BlockedUsersPageState();
}

class _BlockedUsersPageState extends State<BlockedUsersPage> {
  late final ConnectionsBloc _connectionsBloc;
  final ScrollController _scrollController = ScrollController();
  final ApiClient _apiClient = ApiClient.shared();

  bool get _canBlockAndReport => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canBlockAndReport,
  );

  void _showBlockReportRestrictionDialog() {
    AuthCapabilityHelper.showLevelRestrictionDialog(
      context,
      message: 'Your account does not currently allow blocking or reporting.',
    );
  }

  @override
  void initState() {
    super.initState();
    _connectionsBloc = ConnectionsBloc(
      apiClient: ApiClient.shared(),
      profileRepository: ProfileRepository(),
    );
    _loadBlockedUsers();
    _scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(BlockedUsersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchQuery != widget.searchQuery) {
      _loadBlockedUsers();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _connectionsBloc.close();
    super.dispose();
  }

  void _loadBlockedUsers() {
    if (!_canBlockAndReport) {
      return;
    }

    _connectionsBloc.add(
      LoadBlockedUsersEvent(searchQuery: widget.searchQuery),
    );
  }

  void _onScroll() {
    if (!_canBlockAndReport) {
      return;
    }

    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels <
        _scrollController.position.maxScrollExtent * 0.8) {
      return;
    }

    final state = _connectionsBloc.state;
    if (state is ConnectionsLoadedState &&
        state.hasNextPage &&
        !state.isLoadingMore) {
      _connectionsBloc.add(
        LoadMoreBlockedUsersEvent(searchQuery: widget.searchQuery),
      );
    }
  }

  Future<void> _refresh() async {
    if (!_canBlockAndReport) {
      _showBlockReportRestrictionDialog();
      return;
    }

    _loadBlockedUsers();
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  Future<void> _unblockUserAndNavigateToProfile(Connection connection) async {
    if (!_canBlockAndReport) {
      _showBlockReportRestrictionDialog();
      return;
    }

    try {
      await _apiClient.post(
        '/connection/block-users/unblock',
        data: {'blockedUserId': connection.userId},
      );

      BlockedUsersStore.instance.remove(connection.userId);

      _loadBlockedUsers();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'User unblocked successfully',
              style: TextStyle(color: AppColors.snackBarTextOnYellow),
              textAlign: TextAlign.center,
            ),
            backgroundColor: AppColors.getPrimary(context),
            duration: const Duration(seconds: 1),
            behavior: SnackBarBehavior.fixed,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.zero,
            ),
          ),
        );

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
                  child: UserProfileViewPage(userId: connection.userId),
                ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to unblock user: $e'),
            backgroundColor: AppColors.errorColor(context),
          ),
        );
      }
    }
  }

  void _showUnblockAndViewProfileDialog(Connection connection) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('View Profile'),
          content: const Text(
            'You blocked this person. Do you want to unblock to view the profile?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('No'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                _unblockUserAndNavigateToProfile(connection);
              },
              child: const Text('Yes'),
            ),
          ],
        );
      },
    );
  }

  void _showUnblockConfirmation(Connection connection) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Unblock User'),
          content: Text(
            'Are you sure you want to unblock ${connection.fullName}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Cancel',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                  color: AppColors.getPrimary(context),
                ),
              ),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                _unblockUser(connection.userId);
              },
              child: Text(
                'Unblock',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                  color: AppColors.errorColor(context),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _unblockUser(String userId) async {
    if (!_canBlockAndReport) {
      _showBlockReportRestrictionDialog();
      return;
    }

    try {
      await _apiClient.post(
        '/connection/block-users/unblock',
        data: {'blockedUserId': userId},
      );

      BlockedUsersStore.instance.remove(userId);

      _loadBlockedUsers();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'User unblocked successfully',
              style: TextStyle(color: AppColors.snackBarTextOnYellow),
              textAlign: TextAlign.center,
            ),
            backgroundColor: AppColors.getPrimary(context),
            duration: const Duration(seconds: 1),
            behavior: SnackBarBehavior.fixed,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.zero,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to unblock user: $e'),
            backgroundColor: AppColors.errorColor(context),
          ),
        );
      }
    }
  }

  String _formatAlias(String? rawUserName, {String? fallbackEmail}) {
    final normalizedUserName = rawUserName?.trim() ?? '';
    if (normalizedUserName.isNotEmpty) {
      return normalizedUserName.startsWith('@')
          ? normalizedUserName
          : '@$normalizedUserName';
    }

    final emailPrefix = fallbackEmail?.split('@').first.trim() ?? '';
    return emailPrefix.isEmpty ? '' : '@$emailPrefix';
  }

  String _resolveBlockedAboutText(Connection connection) {
    final aboutMe = connection.aboutMe.trim();
    if (aboutMe.isNotEmpty) {
      return aboutMe;
    }

    if (connection.email.trim().isNotEmpty) {
      return connection.email.trim();
    }

    return 'Blocked accounts cannot view your profile or contact you until you remove the restriction.';
  }

  @override
  Widget build(BuildContext context) {
    if (!_canBlockAndReport) {
      return _buildStateBody(
        summary: _buildSectionSummary(
          icon: Icons.gpp_maybe_rounded,
          eyebrow: 'Blocked',
          title: 'Blocked',
          message: 'Blocked account tools are unavailable.',
          accentColor: AppColors.errorColor(context),
        ),
        child: ConnectionStatePanel(
          icon: Icons.lock_outline_rounded,
          title: 'Blocked users unavailable',
          message:
              'Your account does not currently allow blocking or reporting.',
          accentColor: AppColors.errorColor(context),
        ),
      );
    }

    return BlocProvider.value(
      value: _connectionsBloc,
      child: BlocBuilder<ConnectionsBloc, ConnectionsState>(
        builder: (context, state) {
          if (state is ConnectionsLoadingState) {
            return _buildLoadingState();
          }
          if (state is ConnectionsErrorState) {
            return _buildStateBody(
              summary: _buildSectionSummary(
                icon: Icons.gpp_maybe_rounded,
                eyebrow: 'Blocked',
                title: 'Blocked',
                message: 'People you block appear here.',
                accentColor: AppColors.errorColor(context),
              ),
              child: ConnectionStatePanel(
                icon: Icons.error_outline_rounded,
                title: 'Unable to load blocked users',
                message: state.message,
                accentColor: AppColors.errorColor(context),
                actionLabel: 'Retry',
                onAction: _loadBlockedUsers,
              ),
            );
          }
          if (state is ConnectionsEmptyState) {
            return _buildStateBody(
              summary: _buildSectionSummary(
                icon: Icons.shield_outlined,
                eyebrow: 'Blocked',
                title: 'Blocked',
                message:
                    widget.searchQuery?.isNotEmpty == true
                        ? 'No matching blocked profiles.'
                        : 'Blocked accounts will appear here.',
                accentColor: AppColors.errorColor(context),
              ),
              child: ConnectionStatePanel(
                icon: Icons.block_rounded,
                title: 'No blocked users',
                message: state.message,
                accentColor: AppColors.errorColor(context),
              ),
            );
          }
          if (state is ConnectionsLoadedState) {
            final blockedUsers = state.connections;
            final query = (widget.searchQuery ?? '').trim().toLowerCase();
            final displayedUsers =
                query.isEmpty
                    ? blockedUsers
                    : blockedUsers.where((connection) {
                      final name = connection.fullName.toLowerCase();
                      final email = connection.email.toLowerCase();
                      return name.contains(query) || email.contains(query);
                    }).toList();

            if (blockedUsers.isEmpty || displayedUsers.isEmpty) {
              return _buildStateBody(
                summary: _buildSectionSummary(
                  icon: Icons.shield_outlined,
                  eyebrow: 'Blocked',
                  title: 'Blocked',
                  message:
                      query.isEmpty
                          ? 'Blocked accounts will appear here.'
                          : 'No blocked profiles matched "${widget.searchQuery}".',
                  accentColor: AppColors.errorColor(context),
                ),
                child: ConnectionStatePanel(
                  icon: Icons.person_off_rounded,
                  title: 'No blocked users',
                  message:
                      query.isEmpty
                          ? 'Users you block will appear here.'
                          : 'Try a different name or email search.',
                  accentColor: AppColors.errorColor(context),
                ),
              );
            }

            return RefreshIndicator(
              color: AppColors.getPrimary(context),
              onRefresh: _refresh,
              child: ListView.builder(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(0, 0, 0, 32),
                itemCount: displayedUsers.length + (state.hasNextPage ? 2 : 1),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return _buildSectionSummary(
                      icon: Icons.gpp_maybe_rounded,
                      eyebrow: 'Blocked',
                      title: 'Blocked',
                      message:
                          query.isNotEmpty
                              ? 'Showing blocked accounts for "${widget.searchQuery}".'
                              : '${displayedUsers.length} account${displayedUsers.length == 1 ? '' : 's'} in your blocked list.',
                      accentColor: AppColors.errorColor(context),
                      trailing: _buildCountPill(
                        label: '${displayedUsers.length}',
                        accentColor: AppColors.errorColor(context),
                      ),
                    );
                  }

                  final blockedIndex = index - 1;
                  if (state.hasNextPage &&
                      blockedIndex == displayedUsers.length) {
                    return _buildLoadMoreFooter(
                      isLoading: state.isLoadingMore,
                      onPressed:
                          () => _connectionsBloc.add(
                            LoadMoreBlockedUsersEvent(
                              searchQuery: widget.searchQuery,
                            ),
                          ),
                    );
                  }

                  return _buildBlockedUserItem(displayedUsers[blockedIndex]);
                },
              ),
            );
          }

          return const SizedBox.shrink();
        },
      ),
    );
  }

  Widget _buildLoadingState() {
    return ListView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 24),
      itemCount: 5,
      itemBuilder:
          (context, index) =>
              index == 0
                  ? Column(
                    children: [
                      _buildSectionSummary(
                        icon: Icons.gpp_maybe_rounded,
                        eyebrow: 'Blocked',
                        title: 'Privacy controls',
                        message: 'Loading the people you have restricted.',
                        accentColor: AppColors.errorColor(context),
                      ),
                      const UserConnectionCardSkeleton(),
                    ],
                  )
                  : const UserConnectionCardSkeleton(),
    );
  }

  Widget _buildBlockedUserItem(Connection connection) {
    final alias = _formatAlias(
      connection.userName,
      fallbackEmail: connection.email,
    );
    final actionButton = SizedBox(
      child: Align(
        alignment: Alignment.centerRight,
        child: OutlinedButton.icon(
          onPressed: () => _showUnblockConfirmation(connection),
          icon: Icon(
            Icons.lock_open_rounded,
            size: 18,
            color: AppColors.errorColor(context),
          ),
          label: Text(
            'Unblock',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: AppColors.errorColor(context),
            ),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.errorColor(context),
            side: BorderSide(
              color: AppColors.errorColor(context).withValues(alpha: 0.22),
            ),
            backgroundColor: AppColors.errorColor(
              context,
            ).withValues(alpha: 0.05),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ),
    );

    return UserConnectionCard(
      fullName:
          connection.fullName.trim().isNotEmpty
              ? connection.fullName.trim()
              : 'Unknown User',
      subtitle: alias.isEmpty ? null : alias,
      metaText: connection.timeAgo.isEmpty ? null : connection.timeAgo,
      profilePic: connection.profilePic,
      description: _resolveBlockedAboutText(connection),
      badgeLabel: 'Blocked',
      badgeIcon: Icons.block_rounded,
      accentColor: AppColors.errorColor(context),
      onTap: () {
        if (connection.userId.isNotEmpty) {
          _showUnblockAndViewProfileDialog(connection);
        }
      },
      actionWidget: actionButton,
    );
  }

  Widget _buildStateBody({required Widget summary, required Widget child}) {
    return RefreshIndicator(
      color: AppColors.getPrimary(context),
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
        children: [summary, child],
      ),
    );
  }

  Widget _buildSectionSummary({
    required IconData icon,
    required String eyebrow,
    required String title,
    required String message,
    required Color accentColor,
    Widget? trailing,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      color: AppColors.getSurface(context),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: accentColor,
                  ),
                ),
                if (message.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    message,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: AppColors.getTextSecondary(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing],
        ],
      ),
    );
  }

  Widget _buildCountPill({required String label, required Color accentColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(fontWeight: FontWeight.w800, color: accentColor),
      ),
    );
  }

  Widget _buildLoadMoreFooter({
    required bool isLoading,
    required VoidCallback onPressed,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Center(
        child:
            isLoading
                ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: CircularProgressIndicator(
                    color: AppColors.getPrimary(context),
                  ),
                )
                : FilledButton.tonalIcon(
                  onPressed: onPressed,
                  icon: const Icon(Icons.expand_more_rounded),
                  label: const Text('Load More'),
                  style: FilledButton.styleFrom(
                    foregroundColor: AppColors.errorColor(context),
                    backgroundColor: AppColors.errorColor(
                      context,
                    ).withValues(alpha: 0.12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
      ),
    );
  }
}
