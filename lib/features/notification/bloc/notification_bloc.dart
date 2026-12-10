import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import '../../../core/services/notification_stream_service.dart';
import '../models/notification_model.dart';
import '../repositories/notification_repository.dart';
import '../utils/notification_presentation_helper.dart';
import 'notification_event.dart';
import 'notification_state.dart';

class NotificationBloc extends Bloc<NotificationEvent, NotificationState> {
  final NotificationRepository _notificationRepository;
  bool _isFetching = false;
  StreamSubscription<bool>? _connectionStatusSubscription;

  NotificationBloc({
    NotificationRepository? notificationRepository,
    NotificationStreamService? notificationStreamService,
  }) : _notificationRepository = notificationRepository ?? GetIt.instance<NotificationRepository>(),
       super(NotificationInitialState()) {
    on<LoadNotificationsEvent>(_onLoadNotifications);
    on<LoadMoreNotificationsEvent>(_onLoadMoreNotifications);
    on<RefreshUnreadCountEvent>(_onRefreshUnreadCount);
    on<UpdateUnreadCountEvent>(_onUpdateUnreadCount);
    on<MarkNotificationReadEvent>(_onMarkNotificationRead);
    on<MarkAllNotificationsReadEvent>(_onMarkAllNotificationsRead);

    // Whenever the realtime stream (re)connects, re-sync the unread count from
    // the server. The server does not replay notifications missed while the
    // client was offline, so a fresh count is the only way to stay accurate
    // after a network interruption.
    final streamService = notificationStreamService ?? GetIt.instance<NotificationStreamService>();
    _connectionStatusSubscription = streamService.connectionStatusStream.listen((connected) {
      if (connected) {
        add(const RefreshUnreadCountEvent());
      }
    });
  }

  @override
  Future<void> close() async {
    await _connectionStatusSubscription?.cancel();
    return super.close();
  }

  Future<void> _onLoadNotifications(
    LoadNotificationsEvent event,
    Emitter<NotificationState> emit,
  ) async {
    try {
      if (event.showLoading) {
        emit(NotificationLoadingState());
      }

      final response = await _notificationRepository.getNotifications(page: 1);
      final unreadCount = await _notificationRepository.getUnreadCount();
      final notifications = NotificationPresentationHelper.sortByNewestFirst(response.items);

      emit(
        NotificationLoadedState(
          notifications: notifications,
          currentPage: response.currentPage,
          hasNextPage: response.hasNextPage,
          unreadCount: unreadCount,
        ),
      );
    } catch (e) {
      emit(NotificationErrorState('Failed to load notifications: ${e.toString()}'));
    }
  }

  Future<void> _onLoadMoreNotifications(
    LoadMoreNotificationsEvent event,
    Emitter<NotificationState> emit,
  ) async {
    if (_isFetching) return;
    final currentState = state;
    if (currentState is! NotificationLoadedState || !currentState.hasNextPage) {
      return;
    }

    _isFetching = true;

    try {
      final nextPage = currentState.currentPage + 1;
      final response = await _notificationRepository.getNotifications(page: nextPage);
      final mergedById = <String, NotificationItem>{};
      for (final notification in currentState.notifications) {
        mergedById[notification.id] = notification;
      }
      for (final notification in response.items) {
        mergedById[notification.id] = notification;
      }
      final notifications = NotificationPresentationHelper.sortByNewestFirst(
        mergedById.values.toList(growable: false),
      );

      emit(
        currentState.copyWith(
          notifications: notifications,
          currentPage: response.currentPage,
          hasNextPage: response.hasNextPage,
        ),
      );
    } catch (e) {
      // Keep existing state on pagination failure
    } finally {
      _isFetching = false;
    }
  }

  Future<void> _onRefreshUnreadCount(
    RefreshUnreadCountEvent event,
    Emitter<NotificationState> emit,
  ) async {
    try {
      final unreadCount = await _notificationRepository.getUnreadCount();
      final currentState = state;
      if (currentState is NotificationLoadedState) {
        emit(currentState.copyWith(unreadCount: unreadCount));
      } else {
        emit(
          NotificationLoadedState(
            notifications: const [],
            currentPage: 1,
            hasNextPage: false,
            unreadCount: unreadCount,
          ),
        );
      }
    } catch (e) {
      // Silently handle - badge will update on next successful fetch
    }
  }

  void _onUpdateUnreadCount(UpdateUnreadCountEvent event, Emitter<NotificationState> emit) {
    final currentState = state;
    if (currentState is NotificationLoadedState) {
      emit(currentState.copyWith(unreadCount: event.count));
    } else {
      emit(
        NotificationLoadedState(
          notifications: const [],
          currentPage: 1,
          hasNextPage: false,
          unreadCount: event.count,
        ),
      );
    }
  }

  Future<void> _onMarkNotificationRead(
    MarkNotificationReadEvent event,
    Emitter<NotificationState> emit,
  ) async {
    final currentState = state;
    if (currentState is! NotificationLoadedState) return;

    try {
      await _notificationRepository.markAsRead(event.notificationId);

      final updatedNotifications =
          currentState.notifications.map((n) {
            if (n.id == event.notificationId && !n.isRead) {
              return NotificationItem(
                id: n.id,
                type: n.type,
                message: n.message,
                isRead: true,
                createdAt: n.createdAt,
                relativeTime: n.relativeTime,
                actor: n.actor,
                content: n.content,
                reaction: n.reaction,
                actorCount: n.actorCount,
                displayText: n.displayText,
              );
            }
            return n;
          }).toList();

      final newUnreadCount = (currentState.unreadCount - 1).clamp(0, currentState.unreadCount);

      emit(currentState.copyWith(notifications: updatedNotifications, unreadCount: newUnreadCount));
    } catch (e) {
      // Silently handle - notification will remain unread
    }
  }

  Future<void> _onMarkAllNotificationsRead(
    MarkAllNotificationsReadEvent event,
    Emitter<NotificationState> emit,
  ) async {
    final currentState = state;
    if (currentState is! NotificationLoadedState) return;

    try {
      await _notificationRepository.markAllAsRead();

      final updatedNotifications =
          currentState.notifications.map((n) {
            if (!n.isRead) {
              return NotificationItem(
                id: n.id,
                type: n.type,
                message: n.message,
                isRead: true,
                createdAt: n.createdAt,
                relativeTime: n.relativeTime,
                actor: n.actor,
                content: n.content,
                reaction: n.reaction,
                actorCount: n.actorCount,
                displayText: n.displayText,
              );
            }
            return n;
          }).toList();

      emit(currentState.copyWith(notifications: updatedNotifications, unreadCount: 0));
    } catch (e) {
      // Silently handle
    }
  }
}
