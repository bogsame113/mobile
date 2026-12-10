import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:veryfyd/core/services/app_route_tracker.dart';
import 'package:veryfyd/core/services/notification_stream_service.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/notification/bloc/notification_bloc.dart';
import 'package:veryfyd/features/notification/bloc/notification_event.dart';
import 'package:veryfyd/features/notification/bloc/notification_state.dart';
import 'package:veryfyd/features/notification/repositories/notification_repository.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/shared/widgets/global_in_app_notification_overlay.dart';

class MockNotificationStreamService extends Mock implements NotificationStreamService {}

class MockNotificationRepository extends Mock implements NotificationRepository {}

class MockProfileRepository extends Mock implements ProfileRepository {}

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class MockNotificationBloc extends MockBloc<NotificationEvent, NotificationState>
    implements NotificationBloc {}

class _FakeNotificationEvent extends Fake implements NotificationEvent {}

void main() {
  final getIt = GetIt.instance;

  late MockNotificationStreamService streamService;
  late MockNotificationRepository notificationRepository;
  late MockProfileRepository profileRepository;
  late MockAuthBloc authBloc;
  late MockNotificationBloc notificationBloc;

  setUpAll(() {
    registerFallbackValue(_FakeNotificationEvent());
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
  });

  setUp(() {
    streamService = MockNotificationStreamService();
    notificationRepository = MockNotificationRepository();
    profileRepository = MockProfileRepository();
    authBloc = MockAuthBloc();
    notificationBloc = MockNotificationBloc();

    when(
      () => streamService.notificationStream,
    ).thenAnswer((_) => const Stream<Map<String, dynamic>>.empty());
    when(() => streamService.reconnectNow()).thenReturn(null);

    if (getIt.isRegistered<NotificationStreamService>()) {
      getIt.unregister<NotificationStreamService>();
    }
    if (getIt.isRegistered<NotificationRepository>()) {
      getIt.unregister<NotificationRepository>();
    }
    if (getIt.isRegistered<ProfileRepository>()) {
      getIt.unregister<ProfileRepository>();
    }
    if (getIt.isRegistered<ApiClient>()) {
      getIt.unregister<ApiClient>();
    }
    getIt.registerSingleton<NotificationStreamService>(streamService);
    getIt.registerSingleton<NotificationRepository>(notificationRepository);
    getIt.registerSingleton<ProfileRepository>(profileRepository);
    // Needed transitively: the overlay builds NotificationNavigationHelper ->
    // CommentRepository -> GetIt.instance<ApiClient>().
    getIt.registerSingleton<ApiClient>(ApiClient());
  });

  tearDown(() {
    getIt.reset();
  });

  Future<void> pumpOverlay(
    WidgetTester tester, {
    required AuthState authState,
    String route = '/register',
  }) async {
    whenListen(authBloc, const Stream<AuthState>.empty(), initialState: authState);
    whenListen(
      notificationBloc,
      const Stream<NotificationState>.empty(),
      initialState: NotificationInitialState(),
    );

    final routeTracker = AppRouteTracker();
    routeTracker.currentRouteName.value = route;

    await tester.pumpWidget(
      MaterialApp(
        home: MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: authBloc),
            BlocProvider<NotificationBloc>.value(value: notificationBloc),
          ],
          child: GlobalInAppNotificationOverlay(
            navigatorKey: GlobalKey<NavigatorState>(),
            routeTracker: routeTracker,
            child: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  // Invoke the lifecycle observer directly — robust against Flutter's
  // internal lifecycle state-machine transition rules.
  void triggerResume(WidgetTester tester) {
    final dynamic state = tester.state(find.byType(GlobalInAppNotificationOverlay));
    state.didChangeAppLifecycleState(AppLifecycleState.resumed);
  }

  testWidgets('does NOT refresh unread count on resume while unauthenticated', (tester) async {
    await pumpOverlay(tester, authState: AuthUnauthenticatedState());

    triggerResume(tester);
    await tester.pump();

    verifyNever(() => notificationBloc.add(any(that: isA<RefreshUnreadCountEvent>())));
  });

  testWidgets('refreshes unread count on resume when authenticated', (tester) async {
    await pumpOverlay(tester, authState: const AuthAuthenticatedState());

    triggerResume(tester);
    await tester.pump();

    verify(() => notificationBloc.add(any(that: isA<RefreshUnreadCountEvent>()))).called(1);
  });
}
