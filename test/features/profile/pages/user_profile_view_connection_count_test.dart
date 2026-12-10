import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/connection_request_stream_service.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/models/auth_models.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/connection/blocs/connections_bloc.dart';
import 'package:veryfyd/features/connection/services/connections_cache.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/profile/pages/user_profile_view.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

const _viewerId = 'viewer-1';
const _targetId = 'target-1';

class MockProfileRepository extends Mock implements ProfileRepository {}

class MockPostRepository extends Mock implements PostRepository {}

class MockAuthRepository extends Mock implements AuthRepository {}

class MockConnectionRequestStreamService extends Mock
    implements ConnectionRequestStreamService {}

class MockPostBloc extends MockBloc<PostEvent, PostState> implements PostBloc {}

class MockReactionBloc extends MockBloc<ReactionEvent, ReactionState>
    implements ReactionBloc {}

class TestAuthBloc extends AuthBloc {
  TestAuthBloc(AuthState state) : super(authRepository: MockAuthRepository()) {
    emit(state);
  }
}

/// Answers the connection count and counts every GET by path. Anything else
/// fails the way an unreachable service would.
class CountingApiClient extends Fake implements ApiClient {
  final getPaths = <String>[];

  int countReads(String userId) =>
      getPaths
          .where((p) => p.endsWith('/connection-count/$userId'))
          .length;

  int get allCountReads =>
      getPaths.where((p) => p.contains('/connection-count/')).length;

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    getPaths.add(path);
    if (path.contains('/connection-count/')) {
      return Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: {
          'userId': path.split('/').last,
          'connections': 3,
          'pendingRequests': 0,
          'userRequests': 0,
          'blockedUsers': 0,
        },
      );
    }
    throw DioException(requestOptions: RequestOptions(path: path));
  }
}

UserFullProfile _user(String id, String firstName) => UserFullProfile(
  id: id,
  firstName: firstName,
  lastName: 'Tester',
  email: '$id@example.com',
  profile: UserProfile(userName: firstName.toLowerCase()),
  workplaces: [],
  educationalBackgrounds: [],
  contactInformations: [],
);

Future<void> _settle(WidgetTester tester) async {
  // The page shows spinners while loading, so pumpAndSettle never returns.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late CountingApiClient apiClient;
  late MockProfileRepository profileRepository;

  setUp(() {
    ConnectionsCache.instance.clear();
    PendingRequestsCache.instance.clear();
    apiClient = CountingApiClient();

    profileRepository = MockProfileRepository();
    when(
      () => profileRepository.getUserById(_viewerId),
    ).thenAnswer((_) async => _user(_viewerId, 'Vera'));
    when(
      () => profileRepository.getUserById(_targetId),
    ).thenAnswer((_) async => _user(_targetId, 'Tara'));

    final streamService = MockConnectionRequestStreamService();
    when(streamService.startStream).thenAnswer((_) async {});
    when(
      () => streamService.countStream,
    ).thenAnswer((_) => const Stream.empty());
    when(() => streamService.currentCount).thenReturn(0);

    final postRepository = MockPostRepository();
    when(
      () => postRepository.getProfileDepth(any()),
    ).thenThrow(Exception('profile depth unavailable'));

    final getIt = GetIt.instance;
    getIt.registerSingleton<ApiClient>(apiClient);
    getIt.registerSingleton<ImageRepository>(
      ImageRepository(apiClient: apiClient),
    );
    getIt.registerSingleton<ProfileRepository>(profileRepository);
    getIt.registerSingleton<PostRepository>(postRepository);
    getIt.registerSingleton<ConnectionRequestStreamService>(streamService);
  });

  tearDown(() => GetIt.instance.reset());

  /// Opens [userId] as a plain route under one app-level ConnectionsBloc, the
  /// way the side menu and search do, then lets the page settle.
  Future<void> openProfile(WidgetTester tester, String userId) async {
    final userProvider = UserProvider(profileRepository: profileRepository)
      ..setUser(_user(_viewerId, 'Vera'));
    final authBloc = TestAuthBloc(
      const AuthAuthenticatedState(
        capabilities: AuthCapabilities(
          canInviteOtherUsers: true,
          canViewOtherProfiles: true,
          canViewOwnProfile: true,
        ),
      ),
    );
    addTearDown(authBloc.close);
    final appConnectionsBloc = ConnectionsBloc(
      apiClient: apiClient,
      profileRepository: profileRepository,
    );
    addTearDown(appConnectionsBloc.close);
    final postBloc = MockPostBloc();
    when(() => postBloc.state).thenReturn(PostInitialState());
    final reactionBloc = MockReactionBloc();
    when(() => reactionBloc.state).thenReturn(ReactionInitialState());

    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: userProvider),
          ChangeNotifierProvider.value(value: ThemeService.instance),
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<ConnectionsBloc>.value(value: appConnectionsBloc),
          BlocProvider<PostBloc>.value(value: postBloc),
          BlocProvider<ReactionBloc>.value(value: reactionBloc),
        ],
        child: const MaterialApp(home: Scaffold(body: Text('Home'))),
      ),
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute<void>(
            builder:
                (_) => UserProfileViewPage(
                  userId: userId,
                  profileRepository: profileRepository,
                ),
          ),
        );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);
    // A second look, to catch a read that follows the first frames.
    await tester.pump(const Duration(seconds: 2));
  }

  /// Unmounts the page so its timers are cancelled before the binding checks.
  Future<void> closeProfile(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 31));
  }

  testWidgets('own profile reads the connection count once per open', (
    tester,
  ) async {
    await openProfile(tester, _viewerId);

    expect(apiClient.countReads(_viewerId), 1);
    expect(apiClient.allCountReads, 1);
    await closeProfile(tester);
  });

  testWidgets('own profile opened without a user id reads it once too', (
    tester,
  ) async {
    await openProfile(tester, '');

    expect(apiClient.countReads(_viewerId), 1);
    expect(apiClient.allCountReads, 1);
    await closeProfile(tester);
  });

  testWidgets(
    "another profile reads the profile's count and the viewer's count once each",
    (tester) async {
      await openProfile(tester, _targetId);

      // The second read is the viewer's own count, for the connection limit:
      // a different resource, not a repeat.
      expect(apiClient.countReads(_targetId), 1);
      expect(apiClient.countReads(_viewerId), 1);
      expect(apiClient.allCountReads, 2);
      await closeProfile(tester);
    },
  );
}
