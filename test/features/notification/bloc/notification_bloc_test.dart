import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/services/notification_stream_service.dart';
import 'package:veryfyd/features/notification/bloc/notification_bloc.dart';
import 'package:veryfyd/features/notification/bloc/notification_state.dart';
import 'package:veryfyd/features/notification/repositories/notification_repository.dart';

class MockNotificationRepository extends Mock implements NotificationRepository {}

class MockNotificationStreamService extends Mock implements NotificationStreamService {}

void main() {
  late MockNotificationRepository repository;
  late MockNotificationStreamService streamService;
  late StreamController<bool> statusController;

  setUp(() {
    repository = MockNotificationRepository();
    streamService = MockNotificationStreamService();
    statusController = StreamController<bool>.broadcast();
    when(() => streamService.connectionStatusStream).thenAnswer((_) => statusController.stream);
    when(() => repository.getUnreadCount()).thenAnswer((_) async => 7);
  });

  tearDown(() async {
    await statusController.close();
  });

  NotificationBloc build() => NotificationBloc(
    notificationRepository: repository,
    notificationStreamService: streamService,
  );

  blocTest<NotificationBloc, NotificationState>(
    're-syncs the unread count from the server when the stream reconnects',
    build: build,
    act: (_) => statusController.add(true),
    wait: const Duration(milliseconds: 50),
    verify: (_) {
      verify(() => repository.getUnreadCount()).called(1);
    },
    expect: () => [isA<NotificationLoadedState>().having((s) => s.unreadCount, 'unreadCount', 7)],
  );

  blocTest<NotificationBloc, NotificationState>(
    'does not re-sync on a disconnect (status false)',
    build: build,
    act: (_) => statusController.add(false),
    wait: const Duration(milliseconds: 50),
    verify: (_) {
      verifyNever(() => repository.getUnreadCount());
    },
    expect: () => const <NotificationState>[],
  );
}
