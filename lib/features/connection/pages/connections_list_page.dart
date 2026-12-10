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
import '../models/connection_list_model.dart';
import '../services/connections_cache.dart';
import '../../profile/pages/user_profile_view.dart';
import '../widgets/block_user_flow.dart';
import '../widgets/connection_state_panel.dart';
import '../widgets/user_connection_card.dart';
import '../widgets/user_connection_card_skeleton.dart';

class ConnectionsListPage extends StatefulWidget {
  final String? searchQuery;
  final VoidCallback? onConnectionCountChanged;

  const ConnectionsListPage({
    super.key,
    this.searchQuery,
    this.onConnectionCountChanged,
  });

  @override
  State<ConnectionsListPage> createState() => _ConnectionsListPageState();
}

class _ConnectionsListPageState extends State<ConnectionsListPage> {
  late final ApiClient _apiClient;
  late final ProfileRepository _profileRepository;
  late final ConnectionsBloc _connectionsBloc;
  final ScrollController _scrollController = ScrollController();
  final Map<String, _ConnectionProfileDetails> _profileDetailsByUserId = {};
  final Set<String> _loadingProfileUserIds = <String>{};
  final Set<String> _disconnectingConnectionIds = <String>{};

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
    _apiClient = ApiClient.shared();
    _profileRepository = ProfileRepository(apiClient: _apiClient);
    _connectionsBloc = ConnectionsBloc(
      apiClient: _apiClient,
      profileRepository: _profileRepository,
    );
    _connectionsBloc.add(LoadConnectionsEvent(searchQuery: widget.searchQuery));
    _scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(ConnectionsListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchQuery != widget.searchQuery) {
      _profileDetailsByUserId.clear();
      _loadingProfileUserIds.clear();
      if (widget.searchQuery != null && widget.searchQuery!.isNotEmpty) {
        _connectionsBloc.add(SearchConnectionsEvent(widget.searchQuery!));
      } else {
        _connectionsBloc.add(
          LoadConnectionsEvent(searchQuery: widget.searchQuery),
        );
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _connectionsBloc.close();
    super.dispose();
  }

  void _onScroll() {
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
        LoadMoreConnectionsEvent(searchQuery: widget.searchQuery),
      );
    }
  }

  Future<void> _refresh() async {
    _connectionsBloc.add(
      RefreshConnectionsEvent(searchQuery: widget.searchQuery),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _connectionsBloc,
      child: BlocConsumer<ConnectionsBloc, ConnectionsState>(
        listener: (context, state) {
          if (state is ConnectionsLoadedState) {
            _prefetchConnectionProfiles(
              state.connections.where(
                (connection) => !connection.shouldBeHidden,
              ),
            );
          }
        },
        builder: (context, state) {
          if (state is ConnectionsLoadingState) {
            return _buildLoadingState();
          }
          if (state is ConnectionsErrorState) {
            return _buildStateBody(
              summary: _buildSectionSummary(
                icon: Icons.people_alt_rounded,
                eyebrow: 'Connected',
                title: 'Connected',
                message: 'People in your network appear here.',
                accentColor: AppColors.getPrimary(context),
              ),
              child: ConnectionStatePanel(
                icon: Icons.error_outline_rounded,
                title: 'Unable to load connections',
                message: state.message,
                actionLabel: 'Retry',
                onAction:
                    () => _connectionsBloc.add(
                      RefreshConnectionsEvent(searchQuery: widget.searchQuery),
                    ),
              ),
            );
          }
          if (state is ConnectionsEmptyState) {
            return _buildStateBody(
              summary: _buildSectionSummary(
                icon: Icons.group_rounded,
                eyebrow: 'Connected',
                title: 'Connected',
                message:
                    widget.searchQuery?.isNotEmpty == true
                        ? 'No matching people found.'
                        : 'People you connect with will appear here.',
                accentColor: AppColors.getPrimary(context),
              ),
              child: ConnectionStatePanel(
                icon: Icons.people_outline_rounded,
                title: 'No connections found',
                message: state.message,
              ),
            );
          }
          if (state is ConnectionsLoadedState) {
            final visibleConnections =
                state.connections
                    .where((connection) => !connection.shouldBeHidden)
                    .toList();

            if (visibleConnections.isEmpty) {
              return _buildStateBody(
                summary: _buildSectionSummary(
                  icon: Icons.group_rounded,
                  eyebrow: 'Connected',
                  title: 'Connected',
                  message: 'No visible connections in this view.',
                  accentColor: AppColors.getPrimary(context),
                ),
                child: const ConnectionStatePanel(
                  icon: Icons.visibility_off_rounded,
                  title: 'No visible connections',
                  message:
                      'Connections that are blocked will stay out of this list.',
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
                itemCount:
                    visibleConnections.length + (state.hasNextPage ? 1 : 0),
                itemBuilder: (context, index) {
                  if (state.hasNextPage && index == visibleConnections.length) {
                    return _buildLoadMoreFooter(
                      isLoading: state.isLoadingMore,
                      onPressed:
                          () => _connectionsBloc.add(
                            LoadMoreConnectionsEvent(
                              searchQuery: widget.searchQuery,
                            ),
                          ),
                    );
                  }

                  final connection = visibleConnections[index];
                  return _buildConnectionItem(connection);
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
      itemBuilder: (context, index) => const UserConnectionCardSkeleton(),
    );
  }

  Widget _buildConnectionItem(Connection connection) {
    final alias = _resolveConnectionAlias(connection);
    final isDisconnecting = _disconnectingConnectionIds.contains(
      connection.connectionId,
    );
    final isBusy = isDisconnecting;
    final subtitle = _buildConnectionSubtitle(alias, connection.timeAgo);

    return UserConnectionCard(
      fullName:
          connection.fullName.trim().isNotEmpty
              ? connection.fullName.trim()
              : 'Unknown User',
      subtitle: subtitle,
      profilePic:
          connection.profilePic.trim().isEmpty ? null : connection.profilePic,
      onTap: () async {
        if (connection.userId.isNotEmpty) {
          if (connection.hasBlockedCurrentUser) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text('This user\'s profile is not available'),
                backgroundColor: AppColors.errorColor(context),
              ),
            );
            return;
          }

          final result = await Navigator.push(
            context,
            MaterialPageRoute(
              builder:
                  (_) => MultiRepositoryProvider(
                    providers: [
                      RepositoryProvider<PostRepository>(
                        create: (_) => PostRepository(apiClient: _apiClient),
                      ),
                      BlocProvider(
                        create:
                            (_) => ConnectionsBloc(
                              apiClient: _apiClient,
                              profileRepository: _profileRepository,
                            ),
                      ),
                    ],
                    child: UserProfileViewPage(userId: connection.userId),
                  ),
            ),
          );

          if (result == true && mounted) {
            _connectionsBloc.add(
              RefreshConnectionsEvent(searchQuery: widget.searchQuery),
            );
          }
        }
      },
      actionWidget: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed:
                  isBusy ? null : () => _showDisconnectConfirmation(connection),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.getTextPrimary(context),
                disabledForegroundColor: AppColors.getTextHint(context),
                side: BorderSide(color: AppColors.getDivider(context)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child:
                  isDisconnecting
                      ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.getTextSecondary(context),
                        ),
                      )
                      : const Text(
                        'Disconnect',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.tonal(
              onPressed:
                  isBusy || connection.userId.trim().isEmpty
                      ? null
                      : () => _showBlockConfirmation(connection),
              style: FilledButton.styleFrom(
                foregroundColor: AppColors.errorColor(context),
                backgroundColor: AppColors.errorColor(
                  context,
                ).withValues(alpha: 0.1),
                disabledForegroundColor: AppColors.getTextHint(context),
                disabledBackgroundColor: AppColors.getSurface(context),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                  side: BorderSide(
                    color: AppColors.errorColor(
                      context,
                    ).withValues(alpha: 0.16),
                  ),
                ),
              ),
              child: const Text(
                'Block',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _prefetchConnectionProfiles(Iterable<Connection> connections) {
    for (final connection in connections) {
      final userId = connection.userId.trim();
      // The list already carries the username; a whole profile is only read
      // for a connection that came without one.
      if (userId.isEmpty ||
          connection.userName.trim().isNotEmpty ||
          _profileDetailsByUserId.containsKey(userId) ||
          _loadingProfileUserIds.contains(userId)) {
        continue;
      }
      _loadConnectionProfile(userId);
    }
  }

  Future<void> _loadConnectionProfile(String userId) async {
    _loadingProfileUserIds.add(userId);

    try {
      final profile = await _profileRepository.getUserById(userId);
      final userName = profile?.profile?.userName?.trim() ?? '';

      if (!mounted) return;
      setState(() {
        _profileDetailsByUserId[userId] = _ConnectionProfileDetails(
          alias: userName.isEmpty ? '' : '@$userName',
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _profileDetailsByUserId[userId] = const _ConnectionProfileDetails();
      });
    } finally {
      _loadingProfileUserIds.remove(userId);
    }
  }

  String _resolveConnectionAlias(Connection connection) {
    final cachedAlias =
        _profileDetailsByUserId[connection.userId]?.alias.trim() ?? '';
    if (cachedAlias.isNotEmpty) {
      return cachedAlias;
    }

    final modelUserName = connection.userName.trim();
    if (modelUserName.isNotEmpty) {
      return modelUserName.startsWith('@') ? modelUserName : '@$modelUserName';
    }

    final emailPrefix = connection.email.split('@').first.trim();
    return emailPrefix.isEmpty ? '' : '@$emailPrefix';
  }

  String? _buildConnectionSubtitle(String alias, String timeAgo) {
    final cleanedAlias = alias.trim();
    final cleanedTimeAgo = timeAgo.trim();

    if (cleanedAlias.isEmpty && cleanedTimeAgo.isEmpty) {
      return null;
    }
    if (cleanedAlias.isEmpty) {
      return cleanedTimeAgo;
    }
    if (cleanedTimeAgo.isEmpty) {
      return cleanedAlias;
    }
    return '$cleanedAlias • $cleanedTimeAgo';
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
                    foregroundColor: AppColors.getPrimary(context),
                    backgroundColor: AppColors.getPrimary(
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

  void _showDisconnectConfirmation(Connection connection) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Disconnect user'),
          content: Text(
            'Remove ${connection.fullName.trim().isNotEmpty ? connection.fullName.trim() : 'this user'} from your connections?',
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
                _disconnectConnection(connection);
              },
              style: TextButton.styleFrom(
                foregroundColor: AppColors.errorColor(context),
              ),
              child: const Text('Disconnect'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showBlockConfirmation(Connection connection) async {
    if (!_canBlockAndReport) {
      _showBlockReportRestrictionDialog();
      return;
    }

    final userId = connection.userId.trim();
    if (userId.isEmpty) {
      return;
    }

    final blocked = await showBlockUserFlow(
      context,
      userId: userId,
      displayName: connection.fullName,
    );
    if (!blocked || !mounted) {
      return;
    }

    _connectionsBloc.add(
      RefreshConnectionsEvent(searchQuery: widget.searchQuery),
    );
    widget.onConnectionCountChanged?.call();
  }

  Future<void> _disconnectConnection(Connection connection) async {
    final connectionId = connection.connectionId.trim();
    if (connectionId.isEmpty ||
        _disconnectingConnectionIds.contains(connectionId)) {
      return;
    }

    setState(() {
      _disconnectingConnectionIds.add(connectionId);
    });

    try {
      await _apiClient.put(
        '/connection/connection-requests/remove-connection/$connectionId',
      );
      ConnectionsCache.instance.invalidate();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Disconnected successfully',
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

        _connectionsBloc.add(
          RefreshConnectionsEvent(searchQuery: widget.searchQuery),
        );
        widget.onConnectionCountChanged?.call();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to disconnect user: $e'),
            backgroundColor: AppColors.errorColor(context),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _disconnectingConnectionIds.remove(connectionId);
        });
      }
    }
  }
}

final class _ConnectionProfileDetails {
  const _ConnectionProfileDetails({this.alias = ''});

  final String alias;
}
