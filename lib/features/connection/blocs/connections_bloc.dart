import 'dart:convert';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';
import 'package:veryfyd/features/connection/models/connection_stats_model.dart';
import '../../../core/api/api_client.dart';
import '../models/connection_list_model.dart';
import '../services/connections_cache.dart';
import 'connections_event.dart';
import 'connections_state.dart';
import '../../profile/repositories/profile_repository.dart';

class ConnectionsBloc extends Bloc<ConnectionsEvent, ConnectionsState> {
  final ApiClient _apiClient;
  final ProfileRepository _profileRepository;

  ConnectionsBloc({ApiClient? apiClient, ProfileRepository? profileRepository})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>(),
      _profileRepository =
          profileRepository ?? GetIt.instance<ProfileRepository>(),
      super(ConnectionsInitialState()) {
    on<LoadConnectionsEvent>(_onLoadConnections);
    on<LoadMoreConnectionsEvent>(_onLoadMoreConnections);
    on<SearchConnectionsEvent>(_onSearchConnections);
    on<RefreshConnectionsEvent>(_onRefreshConnections);
    on<CreateConnectionRequestEvent>(_onCreateConnectionRequest);
    on<SearchUsersEvent>(_onSearchUsers);
    on<ClearUserSearchEvent>(_onClearUserSearch);
    on<LoadCurrentUserRequestsEvent>(_onLoadCurrentUserRequests);
    on<LoadBlockedUsersEvent>(_onLoadBlockedUsers);
    on<LoadMoreBlockedUsersEvent>(_onLoadMoreBlockedUsers);
    on<BlockUserEvent>(_onBlockUser);
    on<UnblockUserEvent>(_onUnblockUser);
    on<FetchConnectionStatsEvent>(_onFetchConnectionStats);
  }

  Future<void> _onLoadConnections(
    LoadConnectionsEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    try {
      emit(ConnectionsLoadingState());

      final response = await _apiClient.get(
        '/connection/connection-requests/get-all-connections',
        queryParameters: _buildConnectionsQueryParameters(
          page: event.page,
          pageSize: 10,
          searchQuery: event.searchQuery,
        ),
      );

      final connectionsResponse = ConnectionsResponse.fromJson(response.data);
      final uniqueConnections = _dedupeConnections(connectionsResponse.items);

      if (uniqueConnections.isEmpty) {
        emit(
          ConnectionsEmptyState(
            event.searchQuery?.isNotEmpty == true
                ? 'No connections found for "${event.searchQuery}"'
                : 'No connections found',
          ),
        );
      } else {
        emit(
          ConnectionsLoadedState(
            connections: uniqueConnections,
            currentPage: connectionsResponse.currentPage,
            totalPages: connectionsResponse.totalPages,
            hasNextPage: connectionsResponse.hasNextPage,
          ),
        );
      }
    } on DioException catch (dioError) {
      // Handle 503 error but with valid response data
      if (dioError.response?.statusCode == 503 &&
          dioError.response?.data != null) {
        try {
          dynamic responseData = dioError.response!.data;

          // Check if the response is HTML (error page) or JSON
          if (responseData is String) {
            final trimmedData = responseData.trim();

            // If it starts with HTML, it's an error page, not our JSON
            if (trimmedData.startsWith('<html') ||
                trimmedData.startsWith('<!DOCTYPE')) {
              // Since the server should return the JSON structure you showed when working,
              // but is currently returning HTML error pages, treat this as empty connections
              // This prevents showing a scary error message to users
              emit(
                ConnectionsEmptyState(
                  event.searchQuery?.isNotEmpty == true
                      ? 'No connections found for "${event.searchQuery}"'
                      : 'No connections found',
                ),
              );
              return;
            }

            // Try to parse as JSON
            responseData = json.decode(responseData);
          }

          // Verify the response has the expected structure
          if (responseData is Map<String, dynamic> &&
              responseData.containsKey('items')) {
            final connectionsResponse = ConnectionsResponse.fromJson(
              responseData,
            );
            final uniqueConnections = _dedupeConnections(
              connectionsResponse.items,
            );

            if (uniqueConnections.isEmpty) {
              emit(
                ConnectionsEmptyState(
                  event.searchQuery?.isNotEmpty == true
                      ? 'No connections found for "${event.searchQuery}"'
                      : 'No connections found',
                ),
              );
            } else {
              emit(
                ConnectionsLoadedState(
                  connections: uniqueConnections,
                  currentPage: connectionsResponse.currentPage,
                  totalPages: connectionsResponse.totalPages,
                  hasNextPage: connectionsResponse.hasNextPage,
                ),
              );
            }
            return;
          } else {}
        } catch (parseError) {
          // Ignore errors - connection updates are non-blocking
        }
      }

      emit(
        ConnectionsErrorState(
          'Failed to load connections: Server error (${dioError.response?.statusCode ?? 'unknown'})',
        ),
      );
    } catch (e) {
      emit(
        ConnectionsErrorState('Failed to load connections: ${e.toString()}'),
      );
    }
  }

  Future<void> _onLoadMoreConnections(
    LoadMoreConnectionsEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    final currentState = state;
    if (currentState is! ConnectionsLoadedState || !currentState.hasNextPage) {
      return;
    }

    try {
      emit(currentState.copyWith(isLoadingMore: true));

      final response = await _apiClient.get(
        '/connection/connection-requests/get-all-connections',
        queryParameters: _buildConnectionsQueryParameters(
          page: currentState.currentPage + 1,
          pageSize: 10,
          searchQuery: event.searchQuery,
        ),
      );

      final connectionsResponse = ConnectionsResponse.fromJson(response.data);
      final updatedConnections = _mergeUniqueConnections(
        currentState.connections,
        connectionsResponse.items,
      );

      emit(
        ConnectionsLoadedState(
          connections: updatedConnections,
          currentPage: connectionsResponse.currentPage,
          totalPages: connectionsResponse.totalPages,
          hasNextPage: connectionsResponse.hasNextPage,
        ),
      );
    } on DioException catch (dioError) {
      // Handle 503 error but with valid response data
      if (dioError.response?.statusCode == 503 &&
          dioError.response?.data != null) {
        try {
          dynamic responseData = dioError.response!.data;

          // Check if the response is HTML (error page) or JSON
          if (responseData is String) {
            final trimmedData = responseData.trim();

            // If it starts with HTML, it's an error page, not our JSON
            if (trimmedData.startsWith('<html') ||
                trimmedData.startsWith('<!DOCTYPE')) {
              // Just stop loading more, don't change the current state
              emit(currentState.copyWith(isLoadingMore: false));
              return;
            }

            // Try to parse as JSON
            responseData = json.decode(responseData);
          }

          // Verify the response has the expected structure
          if (responseData is Map<String, dynamic> &&
              responseData.containsKey('items')) {
            final connectionsResponse = ConnectionsResponse.fromJson(
              responseData,
            );
            final updatedConnections = _mergeUniqueConnections(
              currentState.connections,
              connectionsResponse.items,
            );

            emit(
              ConnectionsLoadedState(
                connections: updatedConnections,
                currentPage: connectionsResponse.currentPage,
                totalPages: connectionsResponse.totalPages,
                hasNextPage: connectionsResponse.hasNextPage,
              ),
            );
            return;
          } else {}
        } catch (parseError) {
          // Ignore errors - connection updates are non-blocking
        }
      }

      emit(currentState.copyWith(isLoadingMore: false));
    } catch (e) {
      emit(currentState.copyWith(isLoadingMore: false));
    }
  }

  Future<void> _onSearchConnections(
    SearchConnectionsEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    add(LoadConnectionsEvent(page: 1, searchQuery: event.query));
  }

  Future<void> _onRefreshConnections(
    RefreshConnectionsEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    add(LoadConnectionsEvent(page: 1, searchQuery: event.searchQuery));
  }

  Future<void> _onCreateConnectionRequest(
    CreateConnectionRequestEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    try {
      emit(ConnectionRequestLoadingState());

      await _apiClient.post(
        '/connection/connection-requests/create-connection',
        data: {'receiverId': event.userId},
      );
      // Recorded so a later reload that no longer lists it (accepted)
      // marks the connections list out of date.
      PendingRequestsCache.instance
        ..markPending(event.userId)
        ..invalidate();

      emit(
        const ConnectionRequestSuccessState(
          'Connection request sent successfully',
        ),
      );
    } on DioException catch (dioError) {
      emit(ConnectionRequestErrorState(_connectionRequestError(dioError)));
    } catch (e) {
      emit(
        ConnectionRequestErrorState(
          'Failed to send connection request: ${e.toString()}',
        ),
      );
    }
  }

  String _connectionRequestError(DioException dioError) {
    const fallback = 'Failed to send connection request';
    final response = dioError.response;
    final data = response?.data;
    final extracted = _extractErrorText(data).trim();
    final statusCode = response?.statusCode;

    final searchable =
        '$extracted ${data?.toString() ?? ''} ${dioError.message ?? ''}'
            .toLowerCase();

    if (_looksLikeConnectionLimitError(searchable) &&
        (statusCode == null ||
            statusCode == 400 ||
            statusCode == 403 ||
            statusCode == 409 ||
            statusCode == 422)) {
      return 'You have reached the maximum number of connections for your account level.';
    }

    if (extracted.isNotEmpty) return extracted;
    if (statusCode == 403) {
      return 'Your account level cannot send connection requests.';
    }
    return fallback;
  }

  String _extractErrorText(dynamic data) {
    if (data == null) return '';
    if (data is String) return data;
    if (data is List) {
      return data
          .map(_extractErrorText)
          .where((value) => value.isNotEmpty)
          .join(' ');
    }
    if (data is Map) {
      const priorityKeys = ['message', 'detail', 'title', 'error', 'errors'];
      for (final key in priorityKeys) {
        if (data.containsKey(key)) {
          final value = _extractErrorText(data[key]);
          if (value.isNotEmpty) return value;
        }
      }
      return data.values
          .map(_extractErrorText)
          .where((value) => value.isNotEmpty)
          .join(' ');
    }
    return data.toString();
  }

  bool _looksLikeConnectionLimitError(String message) {
    final hasConnection = message.contains('connection');
    final hasLimit =
        message.contains('limit') ||
        message.contains('maximum') ||
        message.contains('max ') ||
        message.contains('quota');
    return hasConnection && hasLimit;
  }

  Future<void> _onSearchUsers(
    SearchUsersEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    if (event.searchTerm.isEmpty) {
      emit(const UserSearchEmptyState());
      return;
    }

    try {
      emit(UserSearchLoadingState());

      // Get search results and connections concurrently
      final searchResponseTask = _apiClient.get(
        '/v2/profile/current-user/search-user-by-name',
        queryParameters: {'searchTerm': event.searchTerm},
      );

      final connectionsResponseTask = _apiClient.get(
        '/connection/connection-requests/get-all-connections',
        queryParameters: _buildConnectionsQueryParameters(
          page: 1,
          pageSize: 100,
        ), // Get more connections for filtering
      );

      final searchResponse = await searchResponseTask;
      final users = searchResponse.data['items'] ?? [];

      if (users.isEmpty) {
        emit(const UserSearchEmptyState());
        return;
      }

      try {
        // Try to get connections to filter out blocked users
        final connectionsResponse = await connectionsResponseTask;
        final connectionsData = ConnectionsResponse.fromJson(
          connectionsResponse.data,
        );

        // Get list of user IDs and emails who have blocked the current user
        final blockedByUserIds =
            connectionsData.items
                .where((connection) => connection.hasBlockedCurrentUser)
                .map((connection) => connection.userId)
                .toSet();

        final blockedByEmails =
            connectionsData.items
                .where((connection) => connection.hasBlockedCurrentUser)
                .map((connection) => connection.email)
                .toSet();

        // Filter out users who have blocked the current user
        final filteredUsers =
            users.where((user) {
              final userId = user['id'];
              final userEmail = user['email'];

              final isBlockedByUser =
                  (userId != null && blockedByUserIds.contains(userId)) ||
                  (userEmail != null && blockedByEmails.contains(userEmail));

              return !isBlockedByUser;
            }).toList();

        if (filteredUsers.isEmpty) {
          emit(const UserSearchEmptyState());
        } else {
          emit(
            UserSearchLoadedState(
              users: filteredUsers,
              searchTerm: event.searchTerm,
            ),
          );
        }
      } catch (connectionsError) {
        // If we can't load connections, show all users (fail-safe)
        emit(UserSearchLoadedState(users: users, searchTerm: event.searchTerm));
      }
    } catch (e) {
      emit(UserSearchErrorState('Failed to search users: ${e.toString()}'));
    }
  }

  Future<void> _onClearUserSearch(
    ClearUserSearchEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    emit(const UserSearchEmptyState());
  }

  Future<void> _onLoadCurrentUserRequests(
    LoadCurrentUserRequestsEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    try {
      // Use API with includeSentRequests to ensure outgoing requests are returned
      // Default to first page; adjust pageSize as needed
      final Response response = await _apiClient.get(
        '/connection/connection-requests/get-current-user-requests',
        queryParameters: {
          'pageNumber': 1,
          'pageSize': 20,
          'includeSentRequests': true,
        },
      );

      final requests = response.data['items'] ?? [];

      emit(CurrentUserRequestsLoadedState(requests: requests));
    } catch (e) {
      // Ignore errors - connection updates are non-blocking
    }
  }

  Future<void> _onLoadBlockedUsers(
    LoadBlockedUsersEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    try {
      emit(ConnectionsLoadingState());

      // The dedicated list (ticket 2170): includes blocked non-connections and
      // pages are full. The isBlocked/blockedBy filter below now passes every
      // row; it stays so _profileRepository keeps its only use.
      final response = await _apiClient.get(
        '/connection/block-users',
        queryParameters: _buildConnectionsQueryParameters(
          page: event.page,
          pageSize: 10,
          searchQuery: event.searchQuery,
        ),
      );

      final connectionsResponse = ConnectionsResponse.fromJson(response.data);

      // Get current user ID to check who initiated the block
      final currentUserId = await _profileRepository.getUserId();

      // Show only users that the current user blocked
      List<Connection> blockedConnections =
          connectionsResponse.items
              .where(
                (connection) =>
                    connection.isBlocked &&
                    connection.blockedBy?.id == currentUserId,
              )
              .toList();

      // Apply client-side search filtering (fallback in case API 'search' doesn't filter blocked subset)
      final q = (event.searchQuery ?? '').trim().toLowerCase();
      if (q.isNotEmpty) {
        blockedConnections =
            blockedConnections.where((c) {
              final name = c.fullName.toLowerCase();
              final email = c.email.toLowerCase();
              return name.contains(q) || email.contains(q);
            }).toList();
      }

      if (blockedConnections.isEmpty) {
        emit(
          ConnectionsEmptyState(
            event.searchQuery?.isNotEmpty == true
                ? 'No blocked users found for "${event.searchQuery}"'
                : 'No blocked users found',
          ),
        );
      } else {
        emit(
          ConnectionsLoadedState(
            connections: _dedupeConnections(blockedConnections),
            currentPage: connectionsResponse.currentPage,
            totalPages: connectionsResponse.totalPages,
            hasNextPage: connectionsResponse.hasNextPage,
          ),
        );
      }
    } catch (e) {
      emit(
        ConnectionsErrorState('Failed to load blocked users: ${e.toString()}'),
      );
    }
  }

  Future<void> _onLoadMoreBlockedUsers(
    LoadMoreBlockedUsersEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    final currentState = state;
    if (currentState is! ConnectionsLoadedState || !currentState.hasNextPage) {
      return;
    }

    try {
      emit(currentState.copyWith(isLoadingMore: true));

      final response = await _apiClient.get(
        '/connection/block-users',
        queryParameters: _buildConnectionsQueryParameters(
          page: currentState.currentPage + 1,
          pageSize: 10,
          searchQuery: event.searchQuery,
        ),
      );

      final connectionsResponse = ConnectionsResponse.fromJson(response.data);

      // Get current user ID to check who initiated the block
      final currentUserId = await _profileRepository.getUserId();

      // Show only users that the current user blocked
      List<Connection> blockedConnections =
          connectionsResponse.items
              .where(
                (connection) =>
                    connection.isBlocked &&
                    connection.blockedBy?.id == currentUserId,
              )
              .toList();

      // Apply client-side search filtering for the additional page as well
      final q = (event.searchQuery ?? '').trim().toLowerCase();
      if (q.isNotEmpty) {
        blockedConnections =
            blockedConnections.where((c) {
              final name = c.fullName.toLowerCase();
              final email = c.email.toLowerCase();
              return name.contains(q) || email.contains(q);
            }).toList();
      }

      final updatedConnections = _mergeUniqueConnections(
        currentState.connections,
        blockedConnections,
      );

      emit(
        ConnectionsLoadedState(
          connections: updatedConnections,
          currentPage: connectionsResponse.currentPage,
          totalPages: connectionsResponse.totalPages,
          hasNextPage: connectionsResponse.hasNextPage,
        ),
      );
    } catch (e) {
      emit(currentState.copyWith(isLoadingMore: false));
    }
  }

  Future<void> _onBlockUser(
    BlockUserEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    try {
      await _apiClient.post(
        '/connection/block-users/block',
        data: {'blockedUserId': event.userId},
      );
      ConnectionsCache.instance.markRemoved(event.userId);
      ConnectionsCache.instance.invalidate();

      // Refresh connections to reflect the blocked status
      add(const LoadConnectionsEvent());
    } catch (e) {
      emit(ConnectionsErrorState('Failed to block user: ${e.toString()}'));
    }
  }

  Future<void> _onUnblockUser(
    UnblockUserEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    try {
      await _apiClient.post(
        '/connection/block-users/unblock',
        data: {'blockedUserId': event.userId},
      );
      ConnectionsCache.instance.invalidate();

      // Refresh connections to reflect the unblocked status
      add(const LoadConnectionsEvent());
    } catch (e) {
      emit(ConnectionsErrorState('Failed to unblock user: ${e.toString()}'));
    }
  }

  Future<void> _onFetchConnectionStats(
    FetchConnectionStatsEvent event,
    Emitter<ConnectionsState> emit,
  ) async {
    emit(ConnectionStatsLoadingState());
    try {
      final response = await _apiClient.get(
        '/connection/connection-requests/connection-count/${event.userId}',
      );

      final stats = ConnectionStats.fromJson(response.data);

      emit(ConnectionStatsLoadedState(stats));
    } catch (e) {
      emit(const ConnectionStatsErrorState('Failed to load connection stats'));
    }
  }

  List<Connection> _dedupeConnections(List<Connection> connections) {
    final seenKeys = <String>{};
    final uniqueConnections = <Connection>[];

    for (final connection in connections) {
      final key = _connectionIdentityKey(connection);
      if (!seenKeys.add(key)) {
        continue;
      }
      uniqueConnections.add(connection);
    }

    return uniqueConnections;
  }

  List<Connection> _mergeUniqueConnections(
    List<Connection> currentConnections,
    List<Connection> newConnections,
  ) {
    return _dedupeConnections([...currentConnections, ...newConnections]);
  }

  String _connectionIdentityKey(Connection connection) {
    final connectionId = connection.connectionId.trim();
    if (connectionId.isNotEmpty) {
      return 'connection:$connectionId';
    }

    final userId = connection.userId.trim();
    if (userId.isNotEmpty) {
      return 'user:$userId';
    }

    return 'email:${connection.email.trim().toLowerCase()}';
  }

  Map<String, dynamic> _buildConnectionsQueryParameters({
    required int page,
    required int pageSize,
    String? searchQuery,
  }) {
    return {
      'page': page,
      'pageNumber': page,
      'pageSize': pageSize,
      if (searchQuery != null && searchQuery.isNotEmpty) 'search': searchQuery,
    };
  }
}
