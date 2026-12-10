import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/help_desk/pages/help_desk_page.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/widgets/sidenav_drawer.dart';

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

void main() {
  setUpAll(() => registerFallbackValue(AuthLogoutEvent()));

  Future<_MockAuthBloc> openDrawer(WidgetTester tester, {Size size = const Size(400, 1200)}) async {
    // The menu builds an ApiClient of its own, which needs a base URL.
    dotenv.loadFromString(envString: 'API_BASE_URL=http://127.0.0.1:9/v1');
    SharedPreferences.setMockInitialValues({});
    final getIt = GetIt.instance;
    await getIt.reset();
    addTearDown(getIt.reset);
    getIt.registerLazySingleton<ApiClient>(() => ApiClient(baseUrl: 'http://127.0.0.1:9/v1'));
    getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final authBloc = _MockAuthBloc();
    whenListen(authBloc, const Stream<AuthState>.empty(), initialState: AuthUnauthenticatedState());

    final userProvider =
        UserProvider()..setUser(
          UserFullProfile(
            profile: UserProfile(userName: 'mexample'),
            workplaces: [],
            educationalBackgrounds: [],
            contactInformations: [],
          ),
        );

    final scaffoldKey = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeService>.value(value: ThemeService.instance),
          ChangeNotifierProvider<UserProvider>.value(value: userProvider),
        ],
        child: BlocProvider<AuthBloc>.value(
          value: authBloc,
          child: MaterialApp(
            routes: {'/login': (_) => const Scaffold(body: Text('login page'))},
            home: Scaffold(
              key: scaffoldKey,
              drawer: const SideNavDrawer(),
              body: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );

    scaffoldKey.currentState!.openDrawer();
    await pumpFrames(tester);
    return authBloc;
  }

  testWidgets('Help Desk sits to the left of Log Out with a comfortable tap target', (
    tester,
  ) async {
    await openDrawer(tester);

    final helpDesk = find.text('Help Desk');
    final logOut = find.text('Log Out');
    expect(helpDesk, findsOneWidget);
    expect(logOut, findsOneWidget);
    expect(find.byIcon(Icons.support_agent_rounded), findsOneWidget);

    // Same row, Help Desk first.
    expect(
      tester.getCenter(helpDesk).dy,
      moreOrLessEquals(tester.getCenter(logOut).dy, epsilon: 1),
    );
    expect(tester.getCenter(helpDesk).dx, lessThan(tester.getCenter(logOut).dx));

    for (final label in [helpDesk, logOut]) {
      final target = find.ancestor(of: label, matching: find.byType(InkWell)).first;
      expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('tapping Help Desk opens the page for this user and does not log out', (
    tester,
  ) async {
    final authBloc = await openDrawer(tester);

    await tester.tap(find.text('Help Desk'));
    await pumpFrames(tester);

    expect(find.byType(HelpDeskPage), findsOneWidget);
    expect(find.text('Send a message to our support team.'), findsOneWidget);
    expect(tester.widget<HelpDeskPage>(find.byType(HelpDeskPage)).userName, 'mexample');
    // The drawer is closed and the user is still signed in.
    expect(find.text('Log Out'), findsNothing);
    verifyNever(() => authBloc.add(any()));

    // Back on the home screen the drawer is gone too (the route underneath is only offstage).
    await tester.pageBack();
    await pumpFrames(tester);

    expect(find.byType(HelpDeskPage), findsNothing);
    expect(find.text('Log Out'), findsNothing);
  });

  testWidgets('Log Out still asks first, and Cancel keeps the user signed in', (tester) async {
    final authBloc = await openDrawer(tester);

    await tester.tap(find.text('Log Out'));
    await pumpFrames(tester);

    expect(find.text('Are you sure you want to logout?'), findsOneWidget);
    expect(find.text('Help Desk'), findsNothing);

    await tester.tap(find.text('Cancel'));
    await pumpFrames(tester);

    expect(find.text('Are you sure you want to logout?'), findsNothing);
    verifyNever(() => authBloc.add(any()));
  });

  testWidgets('confirming Log Out signs out exactly once and goes to login', (tester) async {
    final authBloc = await openDrawer(tester);

    await tester.tap(find.text('Log Out'));
    await pumpFrames(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Logout'));
    await pumpFrames(tester);

    verify(() => authBloc.add(any(that: isA<AuthLogoutEvent>()))).called(1);
    expect(find.text('login page'), findsOneWidget);
  });

  testWidgets('the footer labels are not cut off on a narrow phone', (tester) async {
    await openDrawer(tester, size: const Size(320, 900));

    for (final label in ['Help Desk', 'Log Out']) {
      expect(
        tester.renderObject<RenderParagraph>(find.text(label)).didExceedMaxLines,
        isFalse,
        reason: '$label was truncated',
      );
    }
    expect(tester.takeException(), isNull);
  });
}

// The drawer runs repeating animations, so pumpAndSettle would never return.
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
