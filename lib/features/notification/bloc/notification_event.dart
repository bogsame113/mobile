import 'package:equatable/equatable.dart';

abstract class NotificationEvent extends Equatable {
  const NotificationEvent();

  @override
  List<Object?> get props => [];
}

class LoadNotificationsEvent extends NotificationEvent {
  final bool showLoading;
  final bool reset;

  const LoadNotificationsEvent({this.showLoading = true, this.reset = false});

  @override
  List<Object?> get props => [showLoading, reset];
}

class LoadMoreNotificationsEvent extends NotificationEvent {
  const LoadMoreNotificationsEvent();
}

class RefreshUnreadCountEvent extends NotificationEvent {
  const RefreshUnreadCountEvent();
}

class UpdateUnreadCountEvent extends NotificationEvent {
  final int count;

  const UpdateUnreadCountEvent(this.count);

  @override
  List<Object?> get props => [count];
}

class MarkNotificationReadEvent extends NotificationEvent {
  final String notificationId;

  const MarkNotificationReadEvent(this.notificationId);

  @override
  List<Object?> get props => [notificationId];
}

class MarkAllNotificationsReadEvent extends NotificationEvent {
  const MarkAllNotificationsReadEvent();
}
