import 'package:equatable/equatable.dart';
import 'package:veryfyd/features/connection/models/connection_stats_model.dart';
import '../models/connection_list_model.dart';

abstract class ConnectionsState extends Equatable {
  const ConnectionsState();

  @override
  List<Object?> get props => [];
}

class ConnectionsInitialState extends ConnectionsState {}

class ConnectionsLoadingState extends ConnectionsState {}

class ConnectionsLoadedState extends ConnectionsState {
  final List<Connection> connections;
  final int currentPage;
  final int totalPages;
  final bool hasNextPage;
  final bool isLoadingMore;

  const ConnectionsLoadedState({
    required this.connections,
    required this.currentPage,
    required this.totalPages,
    required this.hasNextPage,
    this.isLoadingMore = false,
  });

  @override
  List<Object?> get props => [connections, currentPage, totalPages, hasNextPage, isLoadingMore];

  ConnectionsLoadedState copyWith({
    List<Connection>? connections,
    int? currentPage,
    int? totalPages,
    bool? hasNextPage,
    bool? isLoadingMore,
  }) {
    return ConnectionsLoadedState(
      connections: connections ?? this.connections,
      currentPage: currentPage ?? this.currentPage,
      totalPages: totalPages ?? this.totalPages,
      hasNextPage: hasNextPage ?? this.hasNextPage,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    );
  }
}

class ConnectionsErrorState extends ConnectionsState {
  final String message;

  const ConnectionsErrorState(this.message);

  @override
  List<Object?> get props => [message];
}

class ConnectionsEmptyState extends ConnectionsState {
  final String message;

  const ConnectionsEmptyState(this.message);

  @override
  List<Object?> get props => [message];
}

class ConnectionRequestLoadingState extends ConnectionsState {}

class ConnectionRequestSuccessState extends ConnectionsState {
  final String message;

  const ConnectionRequestSuccessState(this.message);

  @override
  List<Object?> get props => [message];
}

class ConnectionRequestErrorState extends ConnectionsState {
  final String message;

  const ConnectionRequestErrorState(this.message);

  @override
  List<Object?> get props => [message];
}

class UserSearchLoadingState extends ConnectionsState {}

class UserSearchLoadedState extends ConnectionsState {
  final List<dynamic> users;
  final String searchTerm;

  const UserSearchLoadedState({required this.users, required this.searchTerm});

  @override
  List<Object?> get props => [users, searchTerm];
}

class UserSearchErrorState extends ConnectionsState {
  final String message;

  const UserSearchErrorState(this.message);

  @override
  List<Object?> get props => [message];
}

class UserSearchEmptyState extends ConnectionsState {
  const UserSearchEmptyState();
}

class CurrentUserRequestsLoadedState extends ConnectionsState {
  final List<dynamic> requests;

  const CurrentUserRequestsLoadedState({required this.requests});

  @override
  List<Object?> get props => [requests];
}

class ConnectionStatsLoadingState extends ConnectionsState {}

class ConnectionStatsLoadedState extends ConnectionsState {
  final ConnectionStats stats;

  const ConnectionStatsLoadedState(this.stats);

  @override
  List<Object?> get props => [stats];
}

class ConnectionStatsErrorState extends ConnectionsState {
  final String error;

  const ConnectionStatsErrorState(this.error);

  @override
  List<Object?> get props => [error];
}
