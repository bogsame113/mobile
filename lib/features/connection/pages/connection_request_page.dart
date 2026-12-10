import 'dart:async';
import 'dart:convert';
import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:veryfyd/features/auth/utils/auth_capability_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/session_cleanup.dart';
import '../../../core/constants/colors.dart';
import '../../../core/services/connection_request_stream_service.dart';
import '../models/connection_request_model.dart';
import '../models/connection_list_model.dart';
import '../services/connections_cache.dart';
import '../models/connection_stats_model.dart';
import '../blocs/connections_bloc.dart';
import '../blocs/connections_event.dart';
import '../blocs/connections_state.dart';
import 'connections_list_page.dart';
import 'blocked_users_page.dart';
import '../widgets/user_connection_card.dart';
import '../widgets/user_connection_card_skeleton.dart';
import '../widgets/connection_state_panel.dart';

import '../../profile/pages/user_profile_view.dart';
import '../../profile/repositories/profile_repository.dart';

class ConnectionRequestPage extends StatefulWidget {
  final int initialTabIndex;

  const ConnectionRequestPage({super.key, this.initialTabIndex = 0});

  @override
  State<ConnectionRequestPage> createState() => _ConnectionRequestPageState();
}

class _ConnectionRequestPageState extends State<ConnectionRequestPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  late final ProfileRepository _profileRepository;
  late final ApiClient _apiClient;
  late final ConnectionRequestStreamService _connectionStreamService;
  bool _isLoading = false;
  String _searchQuery = '';
  List<ConnectionRequest> _connectionRequests = [];
  StreamSubscription<List<ConnectionRequest>>? _requestsStreamSubscription;
  StreamSubscription<String?>? _errorStreamSubscription;
  String? _streamError;

  Timer? _debounceTimer;
  bool _showSearchResults = false;
  List<dynamic> _currentUserRequests = [];
  Set<String> _pendingOutgoingRequests = {};
  List<Connection> _establishedConnections = [];
  String? _currentUserId;
  String? _lastConnectionRequestUserId;
  bool _connectionLimitReached = false;
  String _connectionLimitMessage =
      'You have reached the maximum number of connections for your account level.';
  int? _connectionUsageCount;
  // Outgoing pagination
  int _outgoingPage = 1;
  bool _outgoingHasNextPage = true;
  bool _isLoadingMoreOutgoing = false;
  static const int _outgoingPageSize = 20;
  // Track in-flight cancellations by connectionId to update UI immediately
  final Set<String> _cancellingRequestIds = {};

  @override
  void initState() {
    super.initState();
    _apiClient = GetIt.instance<ApiClient>();
    _profileRepository = GetIt.instance<ProfileRepository>();
    _connectionStreamService = GetIt.instance<ConnectionRequestStreamService>();
    final initialTabIndex =
        widget.initialTabIndex < 0
            ? 0
            : (widget.initialTabIndex > 3 ? 3 : widget.initialTabIndex);
    _tabController = TabController(
      length: 4,
      vsync: this,
      initialIndex: initialTabIndex,
    );
    _tabController.addListener(() {
      // Rebuild when the active tab changes so search applies only to that tab
      if (mounted) setState(() {});
    });
    _connectToStream();
    _loadUserProfile();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadPendingOutgoingRequests();

      context.read<ConnectionsBloc>().add(const LoadCurrentUserRequestsEvent());
      // Load established connections for checking connection status
      context.read<ConnectionsBloc>().add(const LoadConnectionsEvent());
    });
  }

  @override
  void dispose() {
    _requestsStreamSubscription?.cancel();
    _errorStreamSubscription?.cancel();
    _searchController.dispose();
    _tabController.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  Future<void> _connectToStream() async {
    setState(() {
      _isLoading = true;
      _streamError = null;
    });

    // Start the singleton stream service (idempotent - safe to call multiple times)
    await _connectionStreamService.startStream();

    // Listen to requests updates from the service
    _requestsStreamSubscription = _connectionStreamService.requestsStream
        .listen(
          (requests) {
            if (mounted) {
              setState(() {
                _connectionRequests = requests;
              });
            }
          },
          onError: (error) {
            if (mounted) {
              setState(() {
                _streamError = error.toString();
              });
            }
          },
        );

    // Listen to error updates from the service
    _errorStreamSubscription = _connectionStreamService.errorStream.listen((
      error,
    ) {
      if (mounted) {
        setState(() {
          _streamError = error;
        });
      }
    });

    // Set initial data if available
    if (mounted) {
      setState(() {
        _connectionRequests = _connectionStreamService.currentRequests;
        _isLoading = false;
      });
    }
  }

  Future<void> _loadUserProfile() async {
    try {
      final userId = await _profileRepository.getUserId();
      setState(() {
        _currentUserId = userId;
      });
      if (userId != null && userId.trim().isNotEmpty) {
        unawaited(_loadConnectionUsage(userId));
      }
    } catch (e) {
      // Ignore errors - connection updates are non-blocking
    }
  }

  Future<void> _loadConnectionUsage(String userId) async {
    try {
      final response = await _apiClient.get(
        '/connection/connection-requests/connection-count/$userId',
      );
      final stats = ConnectionStats.fromJson(response.data);
      if (!mounted) return;

      setState(() {
        _connectionUsageCount = stats.connections + stats.userRequests;
        _connectionLimitReached = _hasReachedConnectionLimit;
        _connectionLimitMessage = _connectionLimitText;
      });
    } catch (_) {
      // Keep the current button state if the count endpoint is unavailable.
    }
  }

  void _searchUsers() {
    _debounceTimer?.cancel();

    setState(() {
      _showSearchResults = false;
    });
    context.read<ConnectionsBloc>().add(const ClearUserSearchEvent());
  }

  Future<void> _loadPendingOutgoingRequests() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final pendingJson = prefs.getString(SessionCleanup.pendingOutgoingRequestsKey) ?? '[]';
      final List<dynamic> pendingList = json.decode(pendingJson);
      setState(() {
        _pendingOutgoingRequests = Set<String>.from(pendingList);
      });
    } catch (e) {
      // Ignore errors - connection updates are non-blocking
    }
  }

  Future<void> _savePendingOutgoingRequests() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // The session ended while this page was still open: the cleanup already
      // removed these marks, and they are not the next account's.
      if (!prefs.containsKey('access_token')) return;
      final pendingJson = json.encode(_pendingOutgoingRequests.toList());
      await prefs.setString(SessionCleanup.pendingOutgoingRequestsKey, pendingJson);
    } catch (e) {
      // Ignore errors - connection updates are non-blocking
    }
  }

  Future<void> _addPendingOutgoingRequest(String userId) async {
    setState(() {
      _pendingOutgoingRequests.add(userId);
    });
    await _savePendingOutgoingRequests();
  }

  Future<void> _removePendingOutgoingRequest(String userId) async {
    setState(() {
      _pendingOutgoingRequests.remove(userId);
    });
    await _savePendingOutgoingRequests();
  }

  Future<void> _cancelOutgoingRequest(
    String connectionId, {
    String? receiverUserId,
  }) async {
    setState(() {
      _cancellingRequestIds.add(connectionId);
    });

    // Immediately remove from UI for better user experience
    setState(() {
      _currentUserRequests.removeWhere((r) {
        final rid =
            r['id']?.toString() ??
            r['Id']?.toString() ??
            r['connectionId']?.toString();
        if (rid == connectionId) return true;
        // Fallback match by identities when id mismatch
        final status = (r['status'] ?? r['Status'])?.toString();
        final senderId =
            (r['senderId']?.toString()) ??
            (r['SenderId']?.toString()) ??
            (r['sender']?['id']?.toString()) ??
            (r['Sender']?['Id']?.toString());
        final recId =
            (r['receiverId']?.toString()) ??
            (r['ReceiverId']?.toString()) ??
            (r['receiver']?['id']?.toString()) ??
            (r['Receiver']?['Id']?.toString());
        final isPending = status != null && status.toUpperCase() == 'PENDING';
        return isPending &&
            senderId == _currentUserId &&
            (receiverUserId != null && recId == receiverUserId);
      });
    });

    try {
      // Use the working DELETE endpoint directly
      await _apiClient.delete(
        '/connection/connection-requests/cancel-my-request/$connectionId',
      );
      PendingRequestsCache.instance.invalidate();

      // Also clear local pending flag for this receiver, if available
      if (receiverUserId != null) {
        await _removePendingOutgoingRequest(receiverUserId);
      }

      // Add haptic feedback for better UX
      HapticFeedback.lightImpact();

      // Show success message
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Connection request cancelled successfully',
              style: TextStyle(color: AppColors.snackBarTextOnYellow),
            ),
            duration: Duration(seconds: 2),
            backgroundColor: AppColors.primary,
          ),
        );
        _refreshConnectionState();
      }
    } catch (e) {
      // If API call failed, we need to restore the item in the UI
      // Refresh from server to get the accurate state
      if (mounted) {
        context.read<ConnectionsBloc>().add(
          const LoadCurrentUserRequestsEvent(),
        );
      }

      if (mounted) {
        String message = 'Failed to cancel request. Please try again.';
        if (e is DioException) {
          final code = e.response?.statusCode;
          final data = e.response?.data;
          if (data is Map && data['message'] != null) {
            message = data['message'].toString();
          } else if (code != null) {
            message = 'Failed to cancel request (HTTP $code)';
          }
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 3),
            backgroundColor: AppColors.errorColor(context),
          ),
        );
      }
    } finally {
      // Remove from cancelling set
      setState(() {
        _cancellingRequestIds.remove(connectionId);
      });
    }
  }

  Future<void> _handleRefresh() async {
    _requestsStreamSubscription?.cancel();
    _errorStreamSubscription?.cancel();
    _connectToStream();
  }

  bool _isUserAlreadyConnected(String? userId, String? userEmail) {
    if (userId == null && userEmail == null) return false;

    return _establishedConnections.any((connection) {
      // Check by email first as it's more reliable according to existing codebase
      if (userEmail != null && connection.email.isNotEmpty) {
        return connection.email == userEmail;
      }
      // Fallback to user ID comparison if email is not available
      if (userId != null) {
        // Note: The Connection model doesn't have userId field,
        // so we can't match by ID directly. Email is the primary identifier.
        return false;
      }
      return false;
    });
  }

  bool get _canInviteConnections {
    return AuthCapabilityHelper.hasAccess(
      context,
      (capabilities) => capabilities.canInviteOtherUsers,
    );
  }

  int? get _maxConnections {
    return AuthCapabilityHelper.capabilitiesOf(context).maxConnections;
  }

  bool get _hasReachedConnectionLimit {
    final maxConnections = _maxConnections;
    if (AuthCapabilityHelper.capabilitiesOf(
      context,
    ).hasFullUnlimitedSystemAccess) {
      return false;
    }
    if (maxConnections == null || _connectionUsageCount == null) {
      return _connectionLimitReached;
    }
    if (maxConnections < 0) return false;
    return _connectionUsageCount! >= maxConnections;
  }

  String get _connectionLimitText {
    final maxConnections = _maxConnections;
    if (maxConnections != null) {
      return 'You have reached your connection limit of $maxConnections.';
    }
    return _connectionLimitMessage;
  }

  bool _isConnectionLimitMessage(String message) {
    final normalized = message.toLowerCase();
    return normalized.contains('connection') &&
        (normalized.contains('limit') ||
            normalized.contains('maximum') ||
            normalized.contains('quota'));
  }

  void _showConnectionUnavailableMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 3),
        backgroundColor: AppColors.errorColor(context),
      ),
    );
  }

  String _messageFromConnectionError(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      var message = error.message ?? 'Connection action failed.';

      if (data is Map && data['message'] != null) {
        message = data['message'].toString();
      } else if (data is Map && data['detail'] != null) {
        message = data['detail'].toString();
      } else if (data is String && data.trim().isNotEmpty) {
        message = data;
      }

      if (_isConnectionLimitMessage('$message ${data?.toString() ?? ''}')) {
        return _connectionLimitMessage;
      }
      return message;
    }
    return 'Connection action failed. Please try again.';
  }

  void _refreshConnectionState() {
    context.read<ConnectionsBloc>().add(const LoadCurrentUserRequestsEvent());
    context.read<ConnectionsBloc>().add(const LoadConnectionsEvent());
    final currentUserId = _currentUserId?.trim();
    if (currentUserId != null && currentUserId.isNotEmpty) {
      unawaited(_loadConnectionUsage(currentUserId));
    }
  }

  bool _hasExistingConnectionRequest(String userId) {
    // Check local pending outgoing requests first
    final hasLocalPendingRequest = _pendingOutgoingRequests.contains(userId);

    // Check the streaming connection requests (these are PENDING by nature)

    // Process all
    // Also check the API-loaded current user requests

    // Check stream connection requests (these are incoming pending requests)
    final hasStreamRequest = _connectionRequests.any((request) {
      // For incoming requests in the stream, request.userId is the sender
      // We want to check if the searched user has sent us a request
      final isInvolved = (request.userId == userId);

      if (isInvolved) {}

      return isInvolved;
    });

    // Check API-loaded requests
    final hasApiRequest = _currentUserRequests.any((request) {
      final senderId = request['senderId'];
      final receiverId = request['receiverId'];
      final status = request['status'];

      // Check if this user is involved and status is PENDING
      final isInvolved = (senderId == userId || receiverId == userId);
      final isPending = status == 'PENDING';

      if (isInvolved) {}

      return isInvolved && isPending;
    });

    final hasRequest =
        hasLocalPendingRequest || hasStreamRequest || hasApiRequest;

    return hasRequest;
  }

  Future<void> _handleConnectionAction(String id, bool accept) async {
    try {
      final endpoint =
          '/connection/connection-requests/respond-to-connection-request/$id';
      final body = {'response': accept ? 1 : 2};

      await _apiClient.put(endpoint, data: body);
      // Accepting adds a connection; either answer clears a request.
      ConnectionsCache.instance.invalidate();
      PendingRequestsCache.instance.invalidate();

      setState(() {
        _connectionRequests.removeWhere((request) => request.id == id);
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              accept
                  ? 'Connection request accepted'
                  : 'Connection request declined',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
        _refreshConnectionState();
      }
    } catch (error) {
      final message = _messageFromConnectionError(error);
      if (mounted && _isConnectionLimitMessage(message)) {
        setState(() {
          _connectionLimitReached = true;
          _connectionLimitMessage = message;
        });
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 3),
            backgroundColor: AppColors.errorColor(context),
          ),
        );
      }
    }
  }

  Color _activeTabAccentColor() {
    if (_tabController.index == 3) {
      return AppColors.errorColor(context);
    }
    return AppColors.getPrimary(context);
  }

  String _searchHint() {
    switch (_tabController.index) {
      case 0:
        return 'Search requests';
      case 1:
        return 'Search outgoing invites';
      case 2:
        return 'Search connections';
      case 3:
        return 'Search blocked users';
      default:
        return 'Search connections';
    }
  }

  Widget _buildSearchField() {
    final accent = AppColors.getPrimary(context);
    final surface = AppColors.getCardSurface(context);
    final divider = AppColors.getDivider(context);

    return TextField(
      controller: _searchController,
      onChanged: (value) {
        setState(() {
          _searchQuery = value;
          _showSearchResults = false;
        });
        _searchUsers();
      },
      decoration: InputDecoration(
        hintText: _searchHint(),
        hintStyle: TextStyle(
          color: AppColors.getTextHint(context),
          fontSize: 15,
        ),
        prefixIcon: Icon(Icons.search_rounded, color: accent, size: 20),
        suffixIcon:
            _searchController.text.isEmpty
                ? null
                : IconButton(
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _searchQuery = '';
                      _showSearchResults = false;
                    });
                    _searchUsers();
                  },
                  icon: Icon(
                    Icons.close_rounded,
                    color: AppColors.getTextSecondary(context),
                    size: 20,
                  ),
                ),
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: divider, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: divider, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accent, width: 1.2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
      ),
    );
  }

  Widget _buildTabStrip() {
    final tabs = const ['Incoming', 'Outgoing', 'Connected', 'Blocked'];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      color: AppColors.getSurface(context),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var index = 0; index < tabs.length; index++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  selected: _tabController.index == index,
                  label: Text(tabs[index]),
                  onSelected: (_) {
                    if (_tabController.index == index) return;
                    _tabController.animateTo(index);
                    setState(() {});
                  },
                  labelStyle: TextStyle(
                    color:
                        _tabController.index == index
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
                          _tabController.index == index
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

  @override
  Widget build(BuildContext context) {
    return BlocListener<ConnectionsBloc, ConnectionsState>(
      listener: (context, state) {
        if (state is ConnectionRequestSuccessState) {
          _lastConnectionRequestUserId = null;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                state.message,
                style: const TextStyle(
                  color: AppColors.snackBarTextOnYellow,
                ),
              ),
              duration: const Duration(seconds: 2),
              backgroundColor: AppColors.primary,
            ),
          );
          context.read<ConnectionsBloc>().add(
            const LoadCurrentUserRequestsEvent(),
          );
          context.read<ConnectionsBloc>().add(const LoadConnectionsEvent());
        } else if (state is ConnectionRequestErrorState) {
          final failedUserId = _lastConnectionRequestUserId;
          _lastConnectionRequestUserId = null;
          setState(() {
            if (failedUserId != null) {
              _pendingOutgoingRequests.remove(failedUserId);
            }
            if (_isConnectionLimitMessage(state.message)) {
              _connectionLimitReached = true;
              _connectionLimitMessage = state.message;
            }
          });
          if (failedUserId != null) {
            unawaited(_savePendingOutgoingRequests());
          }
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.message),
              duration: const Duration(seconds: 3),
              backgroundColor: AppColors.errorColor(context),
            ),
          );
        } else if (state is CurrentUserRequestsLoadedState) {
          setState(() {
            _currentUserRequests = state.requests;
            _outgoingPage = 1;
            _outgoingHasNextPage = state.requests.length >= _outgoingPageSize;
          });
        } else if (state is ConnectionsLoadedState) {
          setState(() {
            final previousCount = _establishedConnections.length;
            _establishedConnections = state.connections;
            if (state.connections.length < previousCount &&
                !_hasReachedConnectionLimit) {
              _connectionLimitReached = false;
            }
          });
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.getSurface(context),
        appBar: AppBar(
          title: Text(
            'Connections',
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontWeight: FontWeight.bold,
            ),
          ),
          backgroundColor: AppColors.getSurface(context),
          elevation: 0,
          scrolledUnderElevation: 0,
          iconTheme: IconThemeData(color: AppColors.getTextPrimary(context)),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _buildSearchField(),
            ),
            _buildTabStrip(),
            Expanded(
              child:
                  (_showSearchResults && _tabController.index == 0)
                      ? _buildSearchResults()
                      : TabBarView(
                        controller: _tabController,
                        children: [
                          _buildRequestsTab(),
                          _buildOutgoingTab(),
                          ConnectionsListPage(
                            searchQuery:
                                _tabController.index == 2 ? _searchQuery : null,
                            onConnectionCountChanged: _refreshConnectionState,
                          ),
                          BlockedUsersPage(
                            searchQuery:
                                _tabController.index == 3 ? _searchQuery : null,
                          ),
                        ],
                      ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionSummary({
    required IconData icon,
    required String eyebrow,
    required String title,
    required String message,
    Widget? trailing,
    Color? accentColor,
  }) {
    final accent = accentColor ?? _activeTabAccentColor();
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
                    color: accent,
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

  Widget _buildCountPill(String label, {Color? accentColor}) {
    final accent = accentColor ?? _activeTabAccentColor();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(fontWeight: FontWeight.w800, color: accent),
      ),
    );
  }

  Widget _buildTabStateView({
    required Widget summary,
    required Widget child,
    Future<void> Function()? onRefresh,
  }) {
    return RefreshIndicator(
      color: AppColors.getPrimary(context),
      onRefresh: onRefresh ?? () async {},
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.only(bottom: 24),
        children: [summary, child],
      ),
    );
  }

  Widget _buildLoadMoreFooter({
    required bool isLoading,
    required VoidCallback onPressed,
    Color? accentColor,
  }) {
    final accent = accentColor ?? _activeTabAccentColor();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Center(
        child:
            isLoading
                ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: CircularProgressIndicator(color: accent),
                )
                : FilledButton.tonalIcon(
                  onPressed: onPressed,
                  icon: const Icon(Icons.expand_more_rounded),
                  label: const Text('Load More'),
                  style: FilledButton.styleFrom(
                    foregroundColor: accent,
                    backgroundColor: accent.withValues(alpha: 0.12),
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

  ButtonStyle _primaryActionStyle({Color? accentColor}) {
    final accent = accentColor ?? AppColors.getPrimary(context);
    return FilledButton.styleFrom(
      backgroundColor: accent,
      foregroundColor: Colors.black87,
      padding: const EdgeInsets.symmetric(vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
    );
  }

  ButtonStyle _secondaryActionStyle({Color? accentColor}) {
    final accent = accentColor ?? AppColors.getTextSecondary(context);
    return OutlinedButton.styleFrom(
      foregroundColor: accent,
      side: BorderSide(color: accent.withValues(alpha: 0.2)),
      backgroundColor: accent.withValues(alpha: 0.05),
      padding: const EdgeInsets.symmetric(vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
    );
  }

  Widget _buildRequestsTab() {
    return _buildConnectionsList();
  }

  Widget _buildOutgoingTab() {
    if (_currentUserId == null) {
      return _buildTabStateView(
        onRefresh: () async {
          context.read<ConnectionsBloc>().add(
            const LoadCurrentUserRequestsEvent(),
          );
          await Future<void>.delayed(const Duration(milliseconds: 250));
        },
        summary: _buildSectionSummary(
          icon: Icons.schedule_send_rounded,
          eyebrow: 'Outgoing',
          title: 'Pending invites',
          message: 'Loading the people you recently invited.',
        ),
        child: const ConnectionStatePanel(
          icon: Icons.hourglass_empty_rounded,
          title: 'Loading outgoing requests',
          message: 'Your pending invites will appear here in a moment.',
        ),
      );
    }

    final List<dynamic> outgoing =
        _currentUserRequests.where((req) {
          final dynamic rawStatus =
              (req['status'] ??
                  req['Status'] ??
                  req['requestStatus'] ??
                  req['RequestStatus']);
          final String statusStr =
              rawStatus == null ? '' : rawStatus.toString().toUpperCase();
          final int? statusInt =
              rawStatus is int
                  ? rawStatus
                  : (req['status'] is int
                      ? req['status'] as int
                      : (req['Status'] is int ? req['Status'] as int : null));
          final bool isPending =
              statusStr == 'PENDING' || statusStr == 'P' || statusInt == 0;

          final String? senderId =
              (req['senderId']?.toString()) ??
              (req['SenderId']?.toString()) ??
              ((req['sender'] is Map && (req['sender'] as Map)['id'] != null)
                  ? (req['sender']['id'].toString())
                  : null) ??
              ((req['Sender'] is Map && (req['Sender'] as Map)['Id'] != null)
                  ? (req['Sender']['Id'].toString())
                  : null);

          return isPending &&
              senderId != null &&
              _currentUserId != null &&
              senderId == _currentUserId;
        }).toList();

    final bool isOutgoingActive = _tabController.index == 1;
    final List<dynamic> filtered =
        outgoing.where((req) {
          if (!isOutgoingActive || _searchQuery.isEmpty) return true;
          final receiver =
              (req['receiver'] ?? req['Receiver']) as Map<String, dynamic>?;
          final firstName =
              receiver != null ? (receiver['firstName'] ?? '') : '';
          final lastName = receiver != null ? (receiver['lastName'] ?? '') : '';
          final email =
              receiver != null
                  ? (receiver['email'] ?? receiver['Email'] ?? '')
                  : '';
          final name = ('$firstName $lastName').trim().toLowerCase();
          final q = _searchQuery.toLowerCase();
          return name.contains(q) || email.toString().toLowerCase().contains(q);
        }).toList();

    if (filtered.isEmpty) {
      return _buildTabStateView(
        onRefresh: () async {
          await _loadPendingOutgoingRequests();
          if (mounted) {
            context.read<ConnectionsBloc>().add(
              const LoadCurrentUserRequestsEvent(),
            );
          }
          await Future<void>.delayed(const Duration(milliseconds: 250));
        },
        summary: _buildSectionSummary(
          icon: Icons.schedule_send_rounded,
          eyebrow: 'Outgoing',
          title:
              _searchQuery.isNotEmpty
                  ? 'Filtered invites'
                  : 'No pending invites',
          message:
              _searchQuery.isNotEmpty
                  ? 'No outgoing requests matched "$_searchQuery".'
                  : 'The invites you send will stay here until they are accepted or cancelled.',
        ),
        child: ConnectionStatePanel(
          icon: Icons.send_outlined,
          title: 'No outgoing requests',
          message:
              _searchQuery.isEmpty
                  ? 'You have not sent any pending requests.'
                  : 'Try another name or email search.',
        ),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollUpdateNotification) {
          final metrics = notification.metrics;
          if (!_isLoadingMoreOutgoing &&
              _outgoingHasNextPage &&
              metrics.pixels >= metrics.maxScrollExtent - 200) {
            _loadMoreOutgoing();
          }
        }
        return false;
      },
      child: RefreshIndicator(
        color: AppColors.getPrimary(context),
        onRefresh: () async {
          await _loadPendingOutgoingRequests();
          if (mounted) {
            context.read<ConnectionsBloc>().add(
              const LoadCurrentUserRequestsEvent(),
            );
          }
          await Future<void>.delayed(const Duration(milliseconds: 250));
        },
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: const EdgeInsets.only(bottom: 32),
          itemCount: filtered.length + (_isLoadingMoreOutgoing ? 2 : 1),
          itemBuilder: (context, index) {
            if (index == 0) {
              return _buildSectionSummary(
                icon: Icons.schedule_send_rounded,
                eyebrow: 'Outgoing',
                title:
                    _searchQuery.isNotEmpty
                        ? 'Matching invites'
                        : 'Pending invites',
                message:
                    _searchQuery.isNotEmpty
                        ? 'Showing outgoing requests for "$_searchQuery".'
                        : '${filtered.length} invite${filtered.length == 1 ? '' : 's'} waiting for a response.',
                trailing: _buildCountPill('${filtered.length}'),
              );
            }

            final listIndex = index - 1;
            if (_isLoadingMoreOutgoing && listIndex == filtered.length) {
              return _buildLoadMoreFooter(isLoading: true, onPressed: () {});
            }

            final req = filtered[listIndex] as Map<String, dynamic>;
            final receiver =
                (req['receiver'] ?? req['Receiver']) as Map<String, dynamic>?;
            final receiverId =
                req['receiverId']?.toString() ??
                req['ReceiverId']?.toString() ??
                receiver?['id']?.toString() ??
                receiver?['Id']?.toString();
            final firstName =
                receiver != null ? (receiver['firstName'] ?? '') : '';
            final lastName =
                receiver != null ? (receiver['lastName'] ?? '') : '';
            final email =
                receiver != null
                    ? (receiver['email'] ?? receiver['Email'] ?? '')
                    : '';
            final profile =
                receiver != null
                    ? receiver['profile'] as Map<String, dynamic>?
                    : null;
            final profilePic =
                profile != null && profile['profilePic'] != null
                    ? profile['profilePic'].toString()
                    : (receiver != null && receiver['profilePic'] != null
                        ? receiver['profilePic'].toString()
                        : null);
            final createdAt =
                req['createdAt']?.toString() ?? req['CreatedAt']?.toString();

            final fullName = ('$firstName $lastName').trim();
            final alias = _formatAlias(
              profile?['userName']?.toString() ??
                  profile?['username']?.toString(),
              fallbackEmail: email?.toString(),
            );
            final aboutText = _resolveConnectionAboutText(
              profile?['aboutMe']?.toString(),
              fallbackEmail: email?.toString(),
              fallbackMessage:
                  createdAt != null && createdAt.isNotEmpty
                      ? 'Invite sent ${_formatTimeAgo(createdAt)}'
                      : 'Waiting for this person to respond to your invite.',
            );

            return UserConnectionCard(
              key: ValueKey(
                req['id']?.toString() ??
                    req['Id']?.toString() ??
                    req['connectionId']?.toString() ??
                    '$receiverId-$createdAt',
              ),
              fullName:
                  fullName.isNotEmpty
                      ? fullName
                      : (email.toString().isNotEmpty
                          ? email.toString()
                          : 'Unknown User'),
              subtitle: alias.isEmpty ? null : alias,
              metaText:
                  createdAt != null && createdAt.isNotEmpty
                      ? _formatTimeAgo(createdAt)
                      : null,
              profilePic: profilePic,
              description: aboutText,
              badgeLabel: 'Pending',
              badgeIcon: Icons.schedule_rounded,
              accentColor: AppColors.getPrimary(context),
              onTap: () async {
                if (receiverId != null) {
                  final connectionsBloc = context.read<ConnectionsBloc>();
                  final result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder:
                          (_) => MultiRepositoryProvider(
                            providers: [
                              RepositoryProvider<PostRepository>(
                                create: (_) => GetIt.instance<PostRepository>(),
                              ),
                              BlocProvider(create: (_) => ConnectionsBloc()),
                            ],
                            child: UserProfileViewPage(userId: receiverId),
                          ),
                    ),
                  );

                  if (!mounted) return;
                  if (result == true) {
                    connectionsBloc.add(const LoadCurrentUserRequestsEvent());
                  }
                }
              },
              actionWidget: Builder(
                builder: (context) {
                  final connectionId =
                      req['id']?.toString() ??
                      req['Id']?.toString() ??
                      req['connectionId']?.toString() ??
                      req['ConnectionId']?.toString();
                  final isCancelling =
                      connectionId != null &&
                      _cancellingRequestIds.contains(connectionId);

                  return SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed:
                          isCancelling
                              ? null
                              : () {
                                showDialog(
                                  context: context,
                                  builder: (ctx) {
                                    return AlertDialog(
                                      title: const Text(
                                        'Cancel connection request?',
                                      ),
                                      content: const Text(
                                        'Are you sure you want to cancel this outgoing request?',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed:
                                              () => Navigator.of(ctx).pop(),
                                          child: const Text('No'),
                                        ),
                                        TextButton(
                                          onPressed: () {
                                            Navigator.of(ctx).pop();
                                            final receiverIdForLocal =
                                                receiverId;
                                            if (connectionId != null &&
                                                connectionId.isNotEmpty) {
                                              _cancelOutgoingRequest(
                                                connectionId,
                                                receiverUserId:
                                                    receiverIdForLocal,
                                              );
                                            } else {
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  content: const Text(
                                                    'Unable to cancel: missing connection id',
                                                  ),
                                                  backgroundColor:
                                                      AppColors.errorColor(
                                                        context,
                                                      ),
                                                ),
                                              );
                                            }
                                          },
                                          style: TextButton.styleFrom(
                                            foregroundColor:
                                                AppColors.errorColor(context),
                                          ),
                                          child: const Text('Yes, cancel'),
                                        ),
                                      ],
                                    );
                                  },
                                );
                              },
                      icon:
                          isCancelling
                              ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.getTextHint(context),
                                ),
                              )
                              : Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: AppColors.errorColor(context),
                              ),
                      label: Text(
                        isCancelling ? 'Cancelling...' : 'Cancel Request',
                      ),
                      style: _secondaryActionStyle(
                        accentColor: AppColors.errorColor(context),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _loadMoreOutgoing() async {
    if (_isLoadingMoreOutgoing ||
        !_outgoingHasNextPage ||
        _currentUserId == null) {
      return;
    }
    setState(() {
      _isLoadingMoreOutgoing = true;
    });
    try {
      final Response response = await _apiClient.get(
        '/connection/connection-requests/get-current-user-requests',
        queryParameters: {
          'pageNumber': _outgoingPage + 1,
          'pageSize': _outgoingPageSize,
          'includeSentRequests': true,
        },
      );

      final List<dynamic> items = (response.data['items'] as List?) ?? [];
      // Deduplicate by id and append to _currentUserRequests
      final Set<String> existingIds =
          _currentUserRequests
              .map((r) => (r['id']?.toString() ?? r['Id']?.toString() ?? ''))
              .where((id) => id.isNotEmpty)
              .toSet();
      final List<dynamic> newOnes =
          items.where((r) {
            final id = r['id']?.toString() ?? r['Id']?.toString() ?? '';
            return id.isNotEmpty && !existingIds.contains(id);
          }).toList();

      setState(() {
        _currentUserRequests = List<dynamic>.from(_currentUserRequests)
          ..addAll(newOnes);
        _outgoingPage += 1;
        // Prefer explicit hasNextPage if present; otherwise fallback to length heuristic
        _outgoingHasNextPage =
            (response.data['hasNextPage'] as bool?) ??
            (items.length >= _outgoingPageSize);
      });
    } catch (e) {
      // Ignore errors - connection updates are non-blocking
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingMoreOutgoing = false;
        });
      }
    }
  }

  String _formatTimeAgo(String dateTimeString) {
    try {
      final dt = DateTime.tryParse(dateTimeString);
      if (dt == null) return '';
      final diff = DateTime.now().difference(dt);
      if (diff.inMinutes < 1) return 'Just now';
      if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
      if (diff.inHours < 24) return '${diff.inHours}h ago';
      if (diff.inDays < 7) return '${diff.inDays}d ago';
      if (diff.inDays < 30) return '${(diff.inDays / 7).floor()}w ago';
      return '${(diff.inDays / 30).floor()}mo ago';
    } catch (_) {
      return '';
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

  String _resolveConnectionAboutText(
    String? aboutMe, {
    String? fallbackEmail,
    required String fallbackMessage,
  }) {
    final normalizedAboutMe = aboutMe?.trim() ?? '';
    if (normalizedAboutMe.isNotEmpty) {
      return normalizedAboutMe;
    }

    final normalizedEmail = fallbackEmail?.trim() ?? '';
    if (normalizedEmail.isNotEmpty) {
      return normalizedEmail;
    }

    return fallbackMessage;
  }

  Widget _buildConnectionsList() {
    if (_isLoading && _connectionRequests.isEmpty) {
      return ListView.builder(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: 5,
        itemBuilder:
            (context, index) =>
                index == 0
                    ? Column(
                      children: [
                        _buildSectionSummary(
                          icon: Icons.south_west_rounded,
                          eyebrow: 'Incoming',
                          title: 'Incoming requests',
                          message:
                              'Loading the people who want to connect with you.',
                        ),
                        const UserConnectionCardSkeleton(),
                      ],
                    )
                    : const UserConnectionCardSkeleton(),
      );
    }

    if (_streamError != null && _connectionRequests.isEmpty) {
      return _buildTabStateView(
        onRefresh: _handleRefresh,
        summary: _buildSectionSummary(
          icon: Icons.south_west_rounded,
          eyebrow: 'Incoming',
          title: 'Incoming requests',
          message: 'Something interrupted the live request feed.',
        ),
        child: ConnectionStatePanel(
          icon: Icons.error_outline_rounded,
          title: 'Error loading connection requests',
          message: 'Failed to load connection requests.',
          actionLabel: 'Retry',
          onAction: _handleRefresh,
        ),
      );
    }

    final bool isRequestsActive = _tabController.index == 0;
    final filteredRequests =
        _connectionRequests.where((request) {
          if (!isRequestsActive || _searchQuery.isEmpty) return true;
          return request.name.toLowerCase().contains(
            _searchQuery.toLowerCase(),
          );
        }).toList();

    if (filteredRequests.isEmpty) {
      return _buildTabStateView(
        onRefresh: _handleRefresh,
        summary: _buildSectionSummary(
          icon: Icons.south_west_rounded,
          eyebrow: 'Incoming',
          title:
              _searchQuery.isNotEmpty
                  ? 'Filtered requests'
                  : 'No pending requests',
          message:
              _searchQuery.isNotEmpty
                  ? 'No incoming requests matched "$_searchQuery".'
                  : 'New invites will appear here so you can review them quickly.',
        ),
        child: ConnectionStatePanel(
          icon: Icons.people_outline_rounded,
          title: 'No connection requests',
          message:
              _searchQuery.isEmpty
                  ? 'You have no pending connection requests.'
                  : 'Try another name search.',
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.getPrimary(context),
      onRefresh: _handleRefresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.only(bottom: 32),
        itemCount: filteredRequests.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return _buildSectionSummary(
              icon: Icons.south_west_rounded,
              eyebrow: 'Incoming',
              title:
                  _searchQuery.isNotEmpty
                      ? 'Matching requests'
                      : 'Incoming requests',
              message:
                  _searchQuery.isNotEmpty
                      ? 'Showing requests for "$_searchQuery".'
                      : '${filteredRequests.length} request${filteredRequests.length == 1 ? '' : 's'} waiting for your decision.',
              trailing: _buildCountPill('${filteredRequests.length}'),
            );
          }
          final request = filteredRequests[index - 1];
          return _buildConnectionRequestItem(request);
        },
      ),
    );
  }

  Widget _buildConnectionRequestItem(ConnectionRequest request) {
    final alias = _formatAlias(request.userName, fallbackEmail: request.email);
    final aboutText = _resolveConnectionAboutText(
      request.aboutMe,
      fallbackEmail: request.email,
      fallbackMessage:
          request.mutualConnections > 0
              ? 'You already share ${request.mutualConnections} mutual connection${request.mutualConnections == 1 ? '' : 's'}.'
              : 'Review this person and decide if they belong in your network.',
    );

    return UserConnectionCard(
      fullName: request.name,
      subtitle: alias.isEmpty ? null : alias,
      metaText: request.timeAgo.isEmpty ? null : request.timeAgo,
      profilePic: request.profilePic,
      description: aboutText,
      badgeLabel: 'Incoming',
      badgeIcon: Icons.south_west_rounded,
      accentColor: AppColors.getPrimary(context),
      onTap: () async {
        // Assuming request.userId is available and is the user's ID.
        // This is based on its usage in _hasExistingConnectionRequest.
        if (request.userId != null) {
          final result = await Navigator.push(
            context,
            MaterialPageRoute(
              builder:
                  (_) => MultiRepositoryProvider(
                    providers: [
                      RepositoryProvider<PostRepository>(
                        create: (_) => GetIt.instance<PostRepository>(),
                      ),
                      BlocProvider(create: (_) => ConnectionsBloc()),
                    ],
                    child: UserProfileViewPage(userId: request.userId!),
                  ),
            ),
          );

          // If user cancelled a connection request, refresh the list
          if (!mounted) return;
          if (result == true) {
            context.read<ConnectionsBloc>().add(
              const LoadCurrentUserRequestsEvent(),
            );
          }
        }
      },
      actionWidget: SizedBox(
        width: double.infinity,
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _handleConnectionAction(request.id, false),
                style: _secondaryActionStyle(
                  accentColor: AppColors.errorColor(context),
                ),
                child: const Text('Decline'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: () => _handleConnectionAction(request.id, true),
                style: _primaryActionStyle(),
                child: const Text('Accept'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchResults() {
    if (!_showSearchResults) {
      return _buildTabStateView(
        summary: _buildSectionSummary(
          icon: Icons.manage_search_rounded,
          eyebrow: 'Search',
          title: 'Discover people',
          message: 'Type a name or email to search for people across the app.',
        ),
        child: const ConnectionStatePanel(
          icon: Icons.search_rounded,
          title: 'Start searching',
          message: 'Results will appear here as soon as you type.',
        ),
      );
    }

    return BlocBuilder<ConnectionsBloc, ConnectionsState>(
      builder: (context, state) {
        if (state is UserSearchLoadingState) {
          return ListView.builder(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: 5,
            itemBuilder:
                (context, index) =>
                    index == 0
                        ? Column(
                          children: [
                            _buildSectionSummary(
                              icon: Icons.manage_search_rounded,
                              eyebrow: 'Search',
                              title: 'Finding people',
                              message:
                                  'Looking for the best matches for "$_searchQuery".',
                            ),
                            const UserConnectionCardSkeleton(),
                          ],
                        )
                        : const UserConnectionCardSkeleton(),
          );
        }

        if (state is UserSearchLoadedState) {
          if (state.users.isEmpty) {
            return _buildTabStateView(
              summary: _buildSectionSummary(
                icon: Icons.manage_search_rounded,
                eyebrow: 'Search',
                title: 'No matches found',
                message: 'Nobody matched "${state.searchTerm}" yet.',
              ),
              child: const ConnectionStatePanel(
                icon: Icons.search_off_rounded,
                title: 'No users found',
                message: 'Try another name, username, or email.',
              ),
            );
          }

          return ListView.builder(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 32),
            itemCount: state.users.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return _buildSectionSummary(
                  icon: Icons.manage_search_rounded,
                  eyebrow: 'Search',
                  title: 'People results',
                  message:
                      '${state.users.length} match${state.users.length == 1 ? '' : 'es'} for "${state.searchTerm}".',
                  trailing: _buildCountPill('${state.users.length}'),
                );
              }
              final user = state.users[index - 1];
              return _buildUserSearchItem(user);
            },
          );
        }

        if (state is UserSearchErrorState) {
          return _buildTabStateView(
            summary: _buildSectionSummary(
              icon: Icons.manage_search_rounded,
              eyebrow: 'Search',
              title: 'Search failed',
              message: 'The latest search could not be completed.',
            ),
            child: ConnectionStatePanel(
              icon: Icons.error_outline_rounded,
              title: 'Search error',
              message: state.message,
              actionLabel: 'Retry',
              onAction: () {
                if (_searchQuery.isNotEmpty) {
                  context.read<ConnectionsBloc>().add(
                    SearchUsersEvent(_searchQuery),
                  );
                }
              },
            ),
          );
        }

        return _buildTabStateView(
          summary: _buildSectionSummary(
            icon: Icons.manage_search_rounded,
            eyebrow: 'Search',
            title: 'Discover people',
            message:
                'Type a name or email to search for people across the app.',
          ),
          child: const ConnectionStatePanel(
            icon: Icons.search_rounded,
            title: 'Start searching',
            message: 'Results will appear here as soon as you type.',
          ),
        );
      },
    );
  }

  Widget _buildUserSearchItem(dynamic user) {
    final fullName =
        "${user["firstName"] ?? ""} ${user["lastName"] ?? ""}".trim();
    final userId = user['id']?.toString();
    final userEmail = user['email']?.toString();
    final isConnected = _isUserAlreadyConnected(userId, userEmail);
    final isPending = userId != null && _hasExistingConnectionRequest(userId);
    final profile = user['profile'] as Map<String, dynamic>?;
    final alias = _formatAlias(
      profile?['userName']?.toString() ?? profile?['username']?.toString(),
      fallbackEmail: userEmail?.toString(),
    );
    final aboutText = _resolveConnectionAboutText(
      profile?['aboutMe']?.toString(),
      fallbackEmail: userEmail?.toString(),
      fallbackMessage:
          isConnected
              ? 'Already part of your Veryfyd network.'
              : isPending
              ? 'There is already a pending connection request.'
              : 'Open the profile to learn more or send a connection request.',
    );

    return UserConnectionCard(
      fullName: fullName.isNotEmpty ? fullName : 'Unknown User',
      subtitle: alias.isEmpty ? null : alias,
      profilePic:
          user['profile'] != null && user['profile']['profilePic'] != null
              ? user['profile']['profilePic'].toString()
              : null,
      description: aboutText,
      badgeLabel:
          isConnected
              ? 'Connected'
              : isPending
              ? 'Pending'
              : 'Discover',
      badgeIcon:
          isConnected
              ? Icons.check_circle_rounded
              : isPending
              ? Icons.schedule_rounded
              : Icons.person_add_alt_1_rounded,
      accentColor:
          isConnected
              ? AppColors.getPrimary(context)
              : isPending
              ? AppColors.getTextSecondary(context)
              : AppColors.getPrimary(context),
      onTap: () async {
        if (userId != null) {
          final result = await Navigator.push(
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
                    child: UserProfileViewPage(userId: userId),
                  ),
            ),
          );

          // If user cancelled a connection request, refresh the list
          if (!mounted) return;
          if (result == true) {
            context.read<ConnectionsBloc>().add(
              const LoadCurrentUserRequestsEvent(),
            );
          }
        }
      },
      actionWidget: _buildConnectionStatusButton(user),
    );
  }

  Widget _buildConnectionStatusButton(dynamic user) {
    final userId = user['id']?.toString();
    final userEmail = user['email']?.toString();

    if (_isUserAlreadyConnected(userId, userEmail)) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.getPrimary(context).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.check_circle_rounded,
              size: 18,
              color: AppColors.getPrimary(context),
            ),
            const SizedBox(width: 8),
            Text(
              'Connected',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: AppColors.getPrimary(context),
              ),
            ),
          ],
        ),
      );
    }

    if (userId != null && _hasExistingConnectionRequest(userId)) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.getTextSecondary(context).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.schedule_rounded,
              size: 18,
              color: AppColors.getTextSecondary(context),
            ),
            const SizedBox(width: 8),
            Text(
              'Pending',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: AppColors.getTextSecondary(context),
              ),
            ),
          ],
        ),
      );
    }

    if (!_canInviteConnections) {
      return _buildConnectionDisabledAction(
        icon: Icons.lock_outline_rounded,
        label: 'Unavailable',
        message: 'Your account level cannot send connection requests.',
      );
    }

    if (_hasReachedConnectionLimit) {
      return _buildConnectionDisabledAction(
        icon: Icons.info_outline_rounded,
        label: 'Limit reached',
        message: _connectionLimitText,
      );
    }

    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: () async {
          if (userId == null) return;
          if (!_canInviteConnections) {
            _showConnectionUnavailableMessage(
              'Your account level cannot send connection requests.',
            );
            return;
          }
          if (_hasReachedConnectionLimit) {
            _showConnectionUnavailableMessage(_connectionLimitText);
            return;
          }
          _lastConnectionRequestUserId = userId;
          await _addPendingOutgoingRequest(userId);
          if (!context.mounted) return;
          context.read<ConnectionsBloc>().add(
            CreateConnectionRequestEvent(userId),
          );
        },
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('Connect'),
        style: _primaryActionStyle(),
      ),
    );
  }

  Widget _buildConnectionDisabledAction({
    required IconData icon,
    required String label,
    required String message,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.getTextSecondary(context).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.getDivider(context)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.getTextSecondary(context)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: AppColors.getTextPrimary(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.25,
                    color: AppColors.getTextSecondary(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Removed old connection status button builder for search overlay; not used.
}
