import 'package:equatable/equatable.dart';
import '../models/notification_model.dart';

abstract class NotificationState extends Equatable {
  const NotificationState();

  @override
  List<Object?> get props => [];
}

class NotificationInitialState extends NotificationState {}

class NotificationLoadingState extends NotificationState {}

class NotificationLoadedState extends NotificationState {
  final List<NotificationItem> notifications;
  final int currentPage;
  final bool hasNextPage;
  final int unreadCount;

  const NotificationLoadedState({
    required this.notifications,
    required this.currentPage,
    required this.hasNextPage,
    required this.unreadCount,
  });

  @override
  List<Object?> get props => [notifications, currentPage, hasNextPage, unreadCount];

  NotificationLoadedState copyWith({
    List<NotificationItem>? notifications,
    int? currentPage,
    bool? hasNextPage,
    int? unreadCount,
  }) {
    return NotificationLoadedState(
      notifications: notifications ?? this.notifications,
      currentPage: currentPage ?? this.currentPage,
      hasNextPage: hasNextPage ?? this.hasNextPage,
      unreadCount: unreadCount ?? this.unreadCount,
    );
  }
}

class NotificationErrorState extends NotificationState {
  final String message;

  const NotificationErrorState(this.message);

  @override
  List<Object?> get props => [message];
}
