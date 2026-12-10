import 'package:dio/dio.dart';
import 'dart:async';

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
import 'package:veryfyd/features/connection/blocs/connections_event.dart';
import 'package:veryfyd/features/post/models/profile_depth_model.dart';
import 'package:veryfyd/features/post/pages/user_post_page.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/shared/widgets/user_level_stars.dart';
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

/// Answers the connection count; anything else fails the way an unreachable
/// service would.
class CountingApiClient extends Fake implements ApiClient {
  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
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

ProfileDepthSummary _depth(int totalPosts) => ProfileDepthSummary(
  userId: _targetId,
  totalPosts: totalPosts,
  pinnedPostsCount: 0,
  mediaPostsCount: 0,
  likedPostsCount: 0,
  repostedPostsCount: 0,
  totalViews: 0,
  totalShares: 0,
  totalReactions: 0,
  totalComments: 0,
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late CountingApiClient apiClient;
  late MockProfileRepository profileRepository;
  late MockPostRepository postRepository;
  late UserProvider userProvider;
  late MockPostBloc postBloc;
  late Completer<ProfileDepthSummary> depthAnswer;
  final rebuilds = <Type, int>{};

  int rebuildsOf(Type type) => rebuilds[type] ?? 0;

  setUp(() {
    ConnectionsCache.instance.clear();
    PendingRequestsCache.instance.clear();
    apiClient = CountingApiClient();
    depthAnswer = Completer<ProfileDepthSummary>();
    rebuilds.clear();
    debugOnRebuildDirtyWidget = (element, _) {
      rebuilds[element.widget.runtimeType] =
          rebuildsOf(element.widget.runtimeType) + 1;
    };

    profileRepository = MockProfileRepository();
    when(
      () => profileRepository.getUserById(_targetId),
    ).thenAnswer((_) async => _user(_targetId, 'Tara'));

    final streamService = MockConnectionRequestStreamService();
    when(streamService.startStream).thenAnswer((_) async {});
    when(
      () => streamService.countStream,
    ).thenAnswer((_) => const Stream.empty());
    when(() => streamService.currentCount).thenReturn(0);

    postRepository = MockPostRepository();
    when(
      () => postRepository.getProfileDepth(any()),
    ).thenAnswer((_) => depthAnswer.future);

    final getIt = GetIt.instance;
    getIt.registerSingleton<ApiClient>(apiClient);
    getIt.registerSingleton<ImageRepository>(
      ImageRepository(apiClient: apiClient),
    );
    getIt.registerSingleton<ProfileRepository>(profileRepository);
    getIt.registerSingleton<PostRepository>(postRepository);
    getIt.registerSingleton<ConnectionRequestStreamService>(streamService);
  });

  tearDown(() {
    debugOnRebuildDirtyWidget = null;
    GetIt.instance.reset();
  });

  Future<void> openProfile(WidgetTester tester, String userId) async {
    userProvider = UserProvider(profileRepository: profileRepository)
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
    postBloc = MockPostBloc();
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
    await tester.pump(const Duration(seconds: 2));
  }

  Future<void> closeProfile(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 31));
  }

  testWidgets('own profile: a late connection count rebuilds the card only', (
    tester,
  ) async {
    await openProfile(tester, _viewerId);
    expect(find.byType(NestedScrollView), findsOneWidget);
    final pageBuilds = rebuildsOf(NestedScrollView);

    tester
        .element(find.byType(NestedScrollView))
        .read<ConnectionsBloc>()
        .add(const FetchConnectionStatsEvent(_viewerId));
    await _settle(tester);

    expect(rebuildsOf(NestedScrollView), pageBuilds);
    expect(find.text('3'), findsOneWidget, reason: 'the count is still shown');
    await closeProfile(tester);
  });

  testWidgets(
    'another profile: the author level rebuilds the stars, not the page',
    (tester) async {
      await openProfile(tester, _targetId);
      final pageBuilds = rebuildsOf(NestedScrollView);
      expect(find.byType(UserLevelStars), findsNothing);

      tester.widget<UserPostPage>(find.byType(UserPostPage)).onAuthorLevel!(3);
      await _settle(tester);

      expect(find.byType(UserLevelStars), findsOneWidget);
      expect(rebuildsOf(NestedScrollView), pageBuilds);
      await closeProfile(tester);
    },
  );

  testWidgets(
    'a replaced own profile is shown without rebuilding the posts tab',
    (tester) async {
      await openProfile(tester, _viewerId);
      expect(find.text('Vera Tester'), findsOneWidget);
      final pageBuilds = rebuildsOf(NestedScrollView);
      final postsTabBuilds = rebuildsOf(UserPostPage);

      userProvider.setUser(_user(_viewerId, 'Renamed'));
      await _settle(tester);

      expect(find.text('Renamed Tester'), findsOneWidget);
      expect(find.text('Vera Tester'), findsNothing);
      expect(rebuildsOf(NestedScrollView), greaterThan(pageBuilds));
      expect(
        rebuildsOf(UserPostPage),
        postsTabBuilds,
        reason: 'a page rebuild reuses the posts tab',
      );
      await closeProfile(tester);
    },
  );

  testWidgets('another profile: depth is read once and its answer rebuilds '
      'the stats, not the page', (tester) async {
    await openProfile(tester, _targetId);
    verify(() => postRepository.getProfileDepth(_targetId)).called(1);
    final pageBuilds = rebuildsOf(NestedScrollView);

    depthAnswer.complete(_depth(42));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await _settle(tester);

    expect(find.text('42'), findsOneWidget);
    expect(rebuildsOf(NestedScrollView), pageBuilds);
    verifyNever(() => postRepository.getProfileDepth(any()));
    await closeProfile(tester);
  });

  // PostBloc is the home feed's app-wide bloc. Resetting its paging from a
  // profile drops a home feed load still in flight, and nothing reloads the
  // feed on the way back.
  testWidgets('opening another profile does not reset the home feed paging', (
    tester,
  ) async {
    await openProfile(tester, _targetId);
    verifyNever(() => postBloc.resetPagination());
    await closeProfile(tester);
  });
}
