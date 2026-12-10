import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/widgets/sidenav_drawer.dart';

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState>
    implements AuthBloc {}

void main() {
  testWidgets('the side menu does not offer Verification while it is hidden', (
    tester,
  ) async {
    // The menu builds an ApiClient of its own, which needs a base URL.
    dotenv.loadFromString(envString: 'API_BASE_URL=http://127.0.0.1:9/v1');
    SharedPreferences.setMockInitialValues({});
    final getIt = GetIt.instance;
    await getIt.reset();
    addTearDown(getIt.reset);
    getIt.registerLazySingleton<ApiClient>(
      () => ApiClient(baseUrl: 'http://127.0.0.1:9/v1'),
    );
    getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final authBloc = _MockAuthBloc();
    whenListen(
      authBloc,
      const Stream<AuthState>.empty(),
      initialState: AuthUnauthenticatedState(),
    );

    final scaffoldKey = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeService>.value(
            value: ThemeService.instance,
          ),
          ChangeNotifierProvider<UserProvider>(create: (_) => UserProvider()),
        ],
        child: BlocProvider<AuthBloc>.value(
          value: authBloc,
          child: MaterialApp(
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
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // The menu is on screen: its neighbours are there...
    expect(find.text('Settings'), findsOneWidget);
    // ...but Verification is hidden (_showVerificationMenu in sidenav_drawer.dart).
    expect(find.text('Verification'), findsNothing);
    expect(find.byIcon(Icons.verified_user_outlined), findsNothing);
  });
}
