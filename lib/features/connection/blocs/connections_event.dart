import 'package:equatable/equatable.dart';

abstract class ConnectionsEvent extends Equatable {
  const ConnectionsEvent();

  @override
  List<Object?> get props => [];
}

class LoadConnectionsEvent extends ConnectionsEvent {
  final int page;
  final String? searchQuery;

  const LoadConnectionsEvent({this.page = 1, this.searchQuery});

  @override
  List<Object?> get props => [page, searchQuery];
}

class LoadMoreConnectionsEvent extends ConnectionsEvent {
  final String? searchQuery;

  const LoadMoreConnectionsEvent({this.searchQuery});

  @override
  List<Object?> get props => [searchQuery];
}

class SearchConnectionsEvent extends ConnectionsEvent {
  final String query;

  const SearchConnectionsEvent(this.query);

  @override
  List<Object?> get props => [query];
}

class RefreshConnectionsEvent extends ConnectionsEvent {
  final String? searchQuery;

  const RefreshConnectionsEvent({this.searchQuery});

  @override
  List<Object?> get props => [searchQuery];
}

class CreateConnectionRequestEvent extends ConnectionsEvent {
  final String userId;

  const CreateConnectionRequestEvent(this.userId);

  @override
  List<Object?> get props => [userId];
}

class SearchUsersEvent extends ConnectionsEvent {
  final String searchTerm;

  const SearchUsersEvent(this.searchTerm);

  @override
  List<Object?> get props => [searchTerm];
}

class ClearUserSearchEvent extends ConnectionsEvent {
  const ClearUserSearchEvent();
}

class LoadCurrentUserRequestsEvent extends ConnectionsEvent {
  const LoadCurrentUserRequestsEvent();
}

class LoadBlockedUsersEvent extends ConnectionsEvent {
  final int page;
  final String? searchQuery;

  const LoadBlockedUsersEvent({this.page = 1, this.searchQuery});

  @override
  List<Object?> get props => [page, searchQuery];
}

class LoadMoreBlockedUsersEvent extends ConnectionsEvent {
  final String? searchQuery;

  const LoadMoreBlockedUsersEvent({this.searchQuery});

  @override
  List<Object?> get props => [searchQuery];
}

class BlockUserEvent extends ConnectionsEvent {
  final String userId;

  const BlockUserEvent(this.userId);

  @override
  List<Object?> get props => [userId];
}

class UnblockUserEvent extends ConnectionsEvent {
  final String userId;

  const UnblockUserEvent(this.userId);

  @override
  List<Object?> get props => [userId];
}

class FetchConnectionStatsEvent extends ConnectionsEvent {
  final String userId;

  const FetchConnectionStatsEvent(this.userId);

  @override
  List<Object?> get props => [userId];
}
