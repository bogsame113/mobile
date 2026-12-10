import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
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
import 'package:veryfyd/features/connection/blocs/connections_event.dart';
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
import 'package:veryfyd/shared/widgets/user_level_stars.dart';

const _viewerId = 'viewer-1';
const _targetId = 'target-1';
const _otherId = 'other-1';
const _longNameId = 'long-name-1';

const _users = {
  _viewerId: (
    firstName: 'Vera',
    lastName: 'Viewer',
    email: 'viewer@example.com',
    userName: 'vera',
  ),
  _targetId: (
    firstName: 'Tara',
    lastName: 'Target',
    email: 'target@example.com',
    userName: 'tara',
  ),
  _longNameId: (
    firstName: 'Zephaniah Khalid',
    lastName: 'Montgomery-Featherstonehaugh',
    email: 'long@example.com',
    userName: 'BossK',
  ),
  _otherId: (
    firstName: 'Omar',
    lastName: 'Other',
    email: 'other@example.com',
    userName: 'omar',
  ),
};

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

/// Stands in for the gateway. Only the connection endpoints the profile page
/// reads answer; everything else fails the way an unreachable service would.
class FakeApiClient extends Fake implements ApiClient {
  /// When set, create-connection fails with this instead of creating.
  DioException? createConnectionError;

  /// Makes the requests reload that follows a successful create fail.
  bool failRequestsReload = false;

  /// When set, a refused create still leaves a pending request on the
  /// server, as when the same request was sent earlier from another device.
  bool createErrorLeavesRequest = false;

  /// Who the viewer is connected with, in the order the server lists them.
  final connectedIds = <String>[];

  /// Connections whose row says they have blocked the viewer.
  final blockedByIds = <String>{};

  /// Requests the server lists before the ones sent in the test.
  final earlierRequests = <Map<String, dynamic>>[];

  /// When set, the connections list does not answer until it completes.
  Completer<void>? connectionsHold;

  /// The receiver accepts the request the viewer sent them.
  void accept(String receiverId) {
    _requestedReceiverIds.remove(receiverId);
    earlierRequests.add(requestTo(receiverId, status: 'ACCEPTED'));
    connectedIds.add(receiverId);
  }

  int createConnectionCalls = 0;
  final _getCalls = <String>[];

  /// GET calls whose path ends with [suffix].
  int getCalls(String suffix) =>
      _getCalls.where((path) => path.endsWith(suffix)).length;

  final _holds = <Completer<void>>[];
  int _nextHold = 0;
  final _requestedReceiverIds = <String>[];

  /// Holds one create-connection call, in call order, until the returned
  /// callback runs.
  VoidCallback holdCreateConnection() {
    final hold = Completer<void>();
    _holds.add(hold);
    return () {
      if (!hold.isCompleted) hold.complete();
    };
  }

  /// Releases anything still held, so a failed test cannot hang teardown.
  void releaseHeld() {
    for (final hold in [
      ..._holds,
      if (connectionsHold != null) connectionsHold!,
    ]) {
      if (!hold.isCompleted) hold.complete();
    }
  }

  Response _ok(String path, dynamic data, {int statusCode = 200}) => Response(
    requestOptions: RequestOptions(path: path),
    statusCode: statusCode,
    data: data,
  );

  Map<String, dynamic> _userDto(String id) {
    final user = _users[id];
    return {
      'id': id,
      'firstName': user?.firstName ?? 'User',
      'lastName': user?.lastName ?? id,
      'email': user?.email ?? '$id@example.com',
    };
  }

  Map<String, dynamic> requestTo(
    String receiverId, {
    String status = 'PENDING',
  }) => {
    'id': 'request-$receiverId',
    'senderId': _viewerId,
    'receiverId': receiverId,
    'status': status,
    'createdAt': '2026-10-01T00:00:00Z',
    'updatedAt': null,
    'sender': _userDto(_viewerId),
    'receiver': _userDto(receiverId),
  };

  /// One page of [items], paged the way the gateway pages its lists.
  Map<String, dynamic> _page(
    List<Map<String, dynamic>> items,
    Map<String, dynamic>? query,
    String pageKey,
  ) {
    final page = (query?[pageKey] as int?) ?? 1;
    final pageSize = (query?['pageSize'] as int?) ?? 10;
    final start = (page - 1) * pageSize;
    return {
      'items': items.skip(start).take(pageSize).toList(),
      'currentPage': page,
      'pageSize': pageSize,
      'totalCount': items.length,
      'hasPreviousPage': page > 1,
      'hasNextPage': start + pageSize < items.length,
    };
  }

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    _getCalls.add(path);
    if (path.endsWith('/get-current-user-requests')) {
      if (_requestedReceiverIds.isNotEmpty && failRequestsReload) {
        throw DioException(requestOptions: RequestOptions(path: path));
      }
      return _ok(
        path,
        _page(
          [
            ...earlierRequests,
            ..._requestedReceiverIds.reversed.map(requestTo),
          ],
          queryParameters,
          'pageNumber',
        ),
      );
    }
    if (path.endsWith('/get-all-connections')) {
      await connectionsHold?.future;
      return _ok(
        path,
        _page(
          [
            for (final id in connectedIds)
              {
                'connectionId': 'connection-$id',
                'connectedUser': _userDto(id),
                if (blockedByIds.contains(id)) 'blockedBy': _userDto(id),
              },
          ],
          queryParameters,
          // connection-service reads only pageNumber.
          'pageNumber',
        ),
      );
    }
    if (path.contains('/connection-count/')) {
      return _ok(path, {
        'userId': path.split('/').last,
        'connections': 3,
        'pendingRequests': 0,
        'userRequests': _requestedReceiverIds.length,
        'blockedUsers': 0,
      });
    }
    throw DioException(requestOptions: RequestOptions(path: path));
  }

  final deletedPaths = <String>[];

  @override
  Future<Response> delete(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    if (path.contains('/cancel-my-request/')) {
      deletedPaths.add(path);
      final receiverId = path.split('/').last.replaceFirst('request-', '');
      _requestedReceiverIds.remove(receiverId);
      earlierRequests.removeWhere((r) => r['receiverId'] == receiverId);
      return _ok(path, null);
    }
    throw DioException(requestOptions: RequestOptions(path: path));
  }

  @override
  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    if (path.endsWith('/create-connection')) {
      createConnectionCalls++;
      final receiverId = (data as Map)['receiverId'] as String;
      if (_nextHold < _holds.length) await _holds[_nextHold++].future;
      if (createConnectionError != null) {
        if (createErrorLeavesRequest) _requestedReceiverIds.add(receiverId);
        throw createConnectionError!;
      }
      _requestedReceiverIds.add(receiverId);
      return _ok(path, requestTo(receiverId), statusCode: 201);
    }
    throw DioException(requestOptions: RequestOptions(path: path));
  }
}

/// Set by a test to give every loaded profile this about text.
String? _aboutMeOverride;

UserFullProfile _user(String id) {
  final user = _users[id]!;
  return UserFullProfile(
    id: id,
    firstName: user.firstName,
    lastName: user.lastName,
    email: user.email,
    profile: UserProfile(userName: user.userName, aboutMe: _aboutMeOverride),
    workplaces: [],
    educationalBackgrounds: [],
    contactInformations: [],
  );
}

Future<void> _settle(WidgetTester tester) async {
  // The page shows spinners while loading, so pumpAndSettle never returns.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Lets a route push or pop finish its transition before settling the page.
Future<void> _settleRoute(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await _settle(tester);
}

DioException _refused(String message) => DioException(
  requestOptions: RequestOptions(path: '/create-connection'),
  response: Response(
    requestOptions: RequestOptions(path: '/create-connection'),
    statusCode: 400,
    data: {'message': message},
  ),
);

Finder _primaryActionSpinner() => find.descendant(
  of: find.byType(ElevatedButton),
  matching: find.byType(CircularProgressIndicator),
);

void main() {
  late FakeApiClient apiClient;
  late MockProfileRepository profileRepository;

  setUp(() {
    // Shared for the whole session in the app; one test's lists must not
    // answer for the next.
    ConnectionsCache.instance.clear();
    PendingRequestsCache.instance.clear();
    apiClient = FakeApiClient();

    profileRepository = MockProfileRepository();
    for (final id in [_targetId, _otherId, _longNameId]) {
      when(
        () => profileRepository.getUserById(id),
      ).thenAnswer((_) async => _user(id));
    }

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

  Route<void> profileRoute(String userId, {int? userLevel}) =>
      MaterialPageRoute<void>(
        builder:
            (_) => UserProfileViewPage(
              userId: userId,
              profileRepository: profileRepository,
              userLevel: userLevel,
            ),
      );

  /// Pumps the app shell the way main.dart builds it: one app-level
  /// ConnectionsBloc above the navigator, shared by every plain route.
  Future<NavigatorState> pumpApp(WidgetTester tester) async {
    final userProvider = UserProvider(profileRepository: profileRepository)
      ..setUser(_user(_viewerId));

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

    final connectionsBloc = ConnectionsBloc(
      apiClient: apiClient,
      profileRepository: profileRepository,
    );
    addTearDown(connectionsBloc.close);

    final postBloc = MockPostBloc();
    when(() => postBloc.state).thenReturn(PostInitialState());
    final reactionBloc = MockReactionBloc();
    when(() => reactionBloc.state).thenReturn(ReactionInitialState());

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: userProvider),
          ChangeNotifierProvider.value(value: ThemeService.instance),
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<ConnectionsBloc>.value(value: connectionsBloc),
          BlocProvider<PostBloc>.value(value: postBloc),
          BlocProvider<ReactionBloc>.value(value: reactionBloc),
        ],
        child: const MaterialApp(home: Scaffold(body: Text('Search results'))),
      ),
    );
    return tester.state<NavigatorState>(find.byType(Navigator));
  }

  /// Opens a profile the way search does: pushed as a plain route.
  Future<NavigatorState> openProfile(
    WidgetTester tester, {
    String userId = _targetId,
    int? userLevel,
  }) async {
    final navigator = await pumpApp(tester);
    navigator.push(profileRoute(userId, userLevel: userLevel));
    await _settleRoute(tester);
    return navigator;
  }

  /// Runs [body], then unmounts the pages so their timers are cancelled and
  /// runs out any one-shot timers they leave behind. The
  /// binding checks for pending timers before tearDowns run, so this has to
  /// happen inside the test.
  void testFollow(
    String description,
    Future<void> Function(WidgetTester tester) body,
  ) {
    testWidgets(description, (tester) async {
      try {
        await body(tester);
      } finally {
        apiClient.releaseHeld();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 31));
      }
    });
  }

  Finder levelStars() => find.byWidgetPredicate(
    (widget) =>
        widget is Icon &&
        widget.icon == Icons.star_rounded &&
        widget.color == UserLevelStars.starColor,
  );

  testFollow(
    'Use Nick aligns with the nickname and the profile action buttons have equal widths',
    (tester) async {
      when(
        () => profileRepository.updateNicknamePreference(any()),
      ).thenAnswer((_) async => true);
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await openProfile(tester, userId: _viewerId);
      expect(find.text('Use Nick'), findsOneWidget);
      expect(find.text('@vera'), findsOneWidget);
      expect(find.text('Nickname'), findsOneWidget);
      final preview = tester.getRect(find.text('View profile as'));
      final toggle = tester.getRect(find.text('Use Nick'));
      final edit = tester.getRect(find.text('Edit profile'));
      final nickname = tester
          .getRect(find.text('Nickname'))
          .expandToInclude(tester.getRect(find.text('vera')));
      expect((nickname.center.dy - toggle.center.dy).abs(), lessThan(1));
      expect((preview.center.dy - edit.center.dy).abs(), lessThan(1));
      final previewButton = tester.getSize(
        find
            .ancestor(
              of: find.text('View profile as'),
              matching: find.byType(OutlinedButton),
            )
            .first,
      );
      final editButton = tester.getSize(
        find
            .ancestor(
              of: find.text('Edit profile'),
              matching: find.byType(ElevatedButton),
            )
            .first,
      );
      expect(previewButton.width, editButton.width);
      expect(previewButton.height, editButton.height);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await tester.tap(find.byType(Switch));
      await _settle(tester);
      expect(find.text('@vera'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.text('Vera Viewer'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await _settle(tester);
      expect(find.text('@vera'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      verify(() => profileRepository.updateNicknamePreference(true)).called(1);
      verify(() => profileRepository.updateNicknamePreference(false)).called(1);
    },
  );

  testFollow(
    'a long about text is cut to two lines and opens in full on See more',
    (tester) async {
      final about = List.filled(
        30,
        'Finding joy in everyday moments.',
      ).join(' ');
      _aboutMeOverride = about;
      addTearDown(() => _aboutMeOverride = null);
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await openProfile(tester, userId: _viewerId);

      expect(tester.widget<Text>(find.text(about)).maxLines, 2);
      expect(find.text('See more'), findsOneWidget);

      await tester.tap(find.text('See more'));
      await _settle(tester);

      // The sheet shows the same text without a line limit.
      final texts = tester.widgetList<Text>(find.text(about)).toList();
      expect(texts.any((text) => text.maxLines == null), isTrue);
    },
  );

  testFollow('a short about text has no See more', (tester) async {
    _aboutMeOverride = 'Short about';
    addTearDown(() => _aboutMeOverride = null);
    await openProfile(tester, userId: _viewerId);

    expect(find.text('Short about'), findsOneWidget);
    expect(find.text('See more'), findsNothing);
  });

  testFollow('failed Use Nick save leaves the previous preference visible', (
    tester,
  ) async {
    when(
      () => profileRepository.updateNicknamePreference(any()),
    ).thenAnswer((_) async => false);
    await openProfile(tester, userId: _viewerId);
    await tester.tap(find.byType(Switch));
    await _settle(tester);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(
      find.text('Unable to save Use Nick. Please try again.'),
      findsOneWidget,
    );
  });

  testFollow('does not expose Use Nick on another user profile', (
    tester,
  ) async {
    await openProfile(tester);
    expect(find.text('Use Nick'), findsNothing);
    expect(find.text('@tara'), findsOneWidget);
  });

  testFollow(
    'shows one star per level beside the name when the level is known',
    (tester) async {
      await openProfile(tester, userLevel: 3);

      expect(levelStars(), findsNWidgets(3));
    },
  );

  testFollow(
    'a long name is shrunk to show in full, with the stars on the username line',
    (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await openProfile(tester, userId: _longNameId, userLevel: 5);

      const fullName = 'Zephaniah Khalid Montgomery-Featherstonehaugh';
      final name = find.text(fullName);
      expect(name, findsOneWidget);
      expect(
        find.ancestor(of: name, matching: find.byType(FittedBox)),
        findsOneWidget,
      );
      // Inside the card: 360 less the header's 12 and the card's 16 each side.
      expect(tester.getBottomRight(name).dx, lessThanOrEqualTo(332.5));

      final username = tester.getRect(find.text('@BossK'));
      final stars = levelStars();
      expect(stars, findsNWidgets(5));
      for (final star in stars.evaluate()) {
        final box = star.renderObject! as RenderBox;
        final center = box.localToGlobal(box.size.center(Offset.zero));
        expect((center.dy - username.center.dy).abs(), lessThan(8));
        expect(center.dx, greaterThan(username.right - 1));
      }
      expect(
        tester.getTopLeft(find.text('@BossK')).dy,
        greaterThan(tester.getBottomRight(name).dy - 1),
      );
    },
  );

  testFollow('shows no stars when the level is not known', (tester) async {
    await openProfile(tester);

    expect(levelStars(), findsNothing);
  });

  testFollow('shows five stars for level 6', (tester) async {
    await openProfile(tester, userLevel: 6);

    expect(levelStars(), findsNWidgets(5));
  });

  testFollow('disables the button with a spinner while the follow request '
      'is being submitted', (tester) async {
    apiClient.holdCreateConnection();
    await openProfile(tester);

    await tester.tap(find.text('Connect'));
    await _settle(tester);

    expect(find.text('Connect'), findsNothing);
    expect(_primaryActionSpinner(), findsOneWidget);
    expect(
      tester
          .widget<ElevatedButton>(
            find.ancestor(
              of: _primaryActionSpinner(),
              matching: find.byType(ElevatedButton),
            ),
          )
          .onPressed,
      isNull,
    );
  });

  testFollow('shows Pending as soon as the follow request succeeds', (
    tester,
  ) async {
    await openProfile(tester);

    await tester.tap(find.text('Connect'));
    await _settle(tester);

    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
    expect(_primaryActionSpinner(), findsNothing);
  });

  testFollow('returns to Connect and shows the error when the follow request '
      'fails', (tester) async {
    apiClient.createConnectionError = DioException(
      requestOptions: RequestOptions(path: '/create-connection'),
      response: Response(
        requestOptions: RequestOptions(path: '/create-connection'),
        statusCode: 400,
        data: {'message': 'Receiver is not accepting requests'},
      ),
    );
    await openProfile(tester);

    await tester.tap(find.text('Connect'));
    await _settle(tester);

    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('Pending'), findsNothing);
    expect(find.text('Receiver is not accepting requests'), findsOneWidget);
  });

  testFollow('sends one follow request when Connect is tapped twice before the '
      'button rebuilds', (tester) async {
    apiClient.holdCreateConnection();
    await openProfile(tester);

    await tester.tap(find.text('Connect'));
    await tester.tap(find.text('Connect'));
    await _settle(tester);

    expect(apiClient.createConnectionCalls, 1);
  });

  testFollow('leaves the profile underneath on Connect when the profile opened '
      'on top of it is followed', (tester) async {
    apiClient.failRequestsReload = true;
    final navigator = await openProfile(tester, userId: _otherId);
    navigator.push(profileRoute(_targetId));
    await _settleRoute(tester);

    await tester.tap(find.text('Connect'));
    await _settle(tester);
    expect(find.text('Tara Target'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);

    navigator.pop();
    await _settleRoute(tester);

    expect(find.text('Omar Other'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('Pending'), findsNothing);
  });

  testFollow('keeps its own follow request in flight when an earlier one, from '
      'a profile that was closed, finishes', (tester) async {
    final releaseEarlier = apiClient.holdCreateConnection();
    final releaseOwn = apiClient.holdCreateConnection();
    final navigator = await openProfile(tester);
    await tester.tap(find.text('Connect'));
    await _settle(tester);
    navigator.pop();
    await _settleRoute(tester);

    navigator.push(profileRoute(_otherId));
    await _settleRoute(tester);
    await tester.tap(find.text('Connect'));
    await _settle(tester);

    releaseEarlier();
    await _settle(tester);

    expect(find.text('Omar Other'), findsOneWidget);
    expect(_primaryActionSpinner(), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
    expect(find.text('Connection request sent successfully'), findsNothing);

    releaseOwn();
    await _settle(tester);

    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Connection request sent successfully'), findsOneWidget);
  });

  testFollow('shows Message for a connection the server lists after the first '
      'page', (tester) async {
    apiClient.connectedIds.addAll([
      for (var i = 0; i < 104; i++) 'friend-$i',
      _targetId,
    ]);
    await openProfile(tester);

    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
    expect(apiClient.getCalls('/get-all-connections'), 2);
  });

  testFollow('shows Pending for a request the server lists after the first '
      'page', (tester) async {
    apiClient.earlierRequests.addAll([
      for (var i = 0; i < 25; i++)
        apiClient.requestTo('friend-$i', status: 'ACCEPTED'),
      apiClient.requestTo(_targetId),
    ]);
    await openProfile(tester);

    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
  });

  testFollow('stays Pending after leaving the profile and opening it again', (
    tester,
  ) async {
    final navigator = await openProfile(tester);
    await tester.tap(find.text('Connect'));
    await _settle(tester);
    navigator.pop();
    await _settleRoute(tester);

    navigator.push(profileRoute(_targetId));
    await _settleRoute(tester);

    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
  });

  testFollow('shows Message when Connect is refused because they are already '
      'connected', (tester) async {
    apiClient.createConnectionError = _refused('Users are already connected');
    await openProfile(tester);

    await tester.tap(find.text('Connect'));
    await _settle(tester);

    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
  });

  testFollow('shows Pending when Connect is refused because a request already '
      'exists', (tester) async {
    apiClient
      ..createConnectionError = _refused(
        'A pending connection request already exists',
      )
      ..createErrorLeavesRequest = true;
    await openProfile(tester);

    await tester.tap(find.text('Connect'));
    await _settle(tester);

    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
  });

  testFollow('opening a second profile reuses the connection and request lists '
      'the first one loaded', (tester) async {
    final navigator = await openProfile(tester);
    navigator.pop();
    await _settleRoute(tester);

    navigator.push(profileRoute(_otherId));
    await _settleRoute(tester);

    expect(apiClient.getCalls('/get-all-connections'), 1);
    expect(apiClient.getCalls('/get-current-user-requests'), 1);
  });

  testFollow('shows the profile while the connection list is still loading', (
    tester,
  ) async {
    apiClient.connectionsHold = Completer<void>();
    await openProfile(tester);

    expect(find.text('Tara Target'), findsOneWidget);
    expect(_primaryActionSpinner(), findsOneWidget);

    apiClient.connectionsHold!.complete();
    await _settle(tester);

    expect(find.text('Connect'), findsOneWidget);
  });

  testFollow('shows Message on reopening the profile once the request was '
      'accepted', (tester) async {
    final navigator = await openProfile(tester);
    await tester.tap(find.text('Connect'));
    await _settle(tester);
    navigator.pop();
    await _settleRoute(tester);

    apiClient.accept(_targetId);
    navigator.push(profileRoute(_targetId));
    await _settleRoute(tester);

    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Pending'), findsNothing);
  });

  testFollow('stays Pending when the server reports a request its list is too '
      'short to include', (tester) async {
    apiClient.createConnectionError = _refused(
      'A pending connection request already exists',
    );
    await openProfile(tester);

    await tester.tap(find.text('Connect'));
    await _settle(tester);

    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
  });

  testFollow('shows Message on reopening the profile once the request was '
      'accepted, after another profile reloaded the requests', (tester) async {
    apiClient.earlierRequests.add(apiClient.requestTo(_otherId));
    final navigator = await openProfile(tester);
    await tester.tap(find.text('Connect'));
    await _settle(tester);
    navigator.pop();
    await _settleRoute(tester);

    apiClient.accept(_targetId);
    navigator.push(profileRoute(_otherId));
    await _settleRoute(tester);
    navigator.pop();
    await _settleRoute(tester);
    navigator.push(profileRoute(_targetId));
    await _settleRoute(tester);

    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
  });

  /// Cancels the viewer's pending request from the open profile.
  Future<void> cancelPending(WidgetTester tester) async {
    await tester.tap(find.text('Pending'));
    await _settle(tester);
    await tester.tap(find.text('Yes, cancel'));
    await _settleRoute(tester);
  }

  testFollow('Cancel withdraws the request the profile shows as Pending', (
    tester,
  ) async {
    apiClient.earlierRequests.add(apiClient.requestTo(_targetId));
    await openProfile(tester);

    await cancelPending(tester);

    expect(apiClient.deletedPaths, [
      '/connection/connection-requests/cancel-my-request/request-$_targetId',
    ]);
  });

  testFollow('cancelling a request does not reload the connection list', (
    tester,
  ) async {
    apiClient.earlierRequests.add(apiClient.requestTo(_targetId));
    final navigator = await openProfile(tester);
    await cancelPending(tester);

    navigator.push(profileRoute(_otherId));
    await _settleRoute(tester);

    expect(apiClient.getCalls('/get-all-connections'), 1);
  });

  testFollow('shows Message on opening the profile once a request sent from '
      'another screen was accepted', (tester) async {
    apiClient.earlierRequests.add(apiClient.requestTo(_otherId));
    final navigator = await openProfile(tester, userId: _otherId);
    navigator.pop();
    await _settleRoute(tester);

    // Sent from the Connections page, which uses the app-level bloc.
    BlocProvider.of<ConnectionsBloc>(
      tester.element(find.text('Search results')),
    ).add(const CreateConnectionRequestEvent(_targetId));
    await _settle(tester);
    apiClient.accept(_targetId);
    navigator.push(profileRoute(_targetId));
    await _settleRoute(tester);

    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
  });

  group('block check (#2523)', () {
    testFollow('an open profile does not poll the connections list', (
      tester,
    ) async {
      await openProfile(tester);
      final before = apiClient.getCalls('/get-all-connections');

      await tester.pump(const Duration(minutes: 5, seconds: 1));
      await _settle(tester);
      await tester.pump(const Duration(minutes: 5));
      await _settle(tester);

      expect(apiClient.getCalls('/get-all-connections'), before);
    });

    // Not testFollow: the HomePage the redirect pushes cannot build here
    // (no NotificationStreamService), so its error is taken, not reported.
    testWidgets('a connection who blocked the viewer cannot be opened', (
      tester,
    ) async {
      apiClient
        ..connectedIds.add(_targetId)
        ..blockedByIds.add(_targetId);
      try {
        final navigator = await openProfile(tester);

        expect(
          tester.takeException(),
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('NotificationStreamService'),
          ),
        );
        // Sent home with the whole stack cleared, not just off the profile.
        expect(navigator.canPop(), isFalse);
        expect(find.byType(UserProfileViewPage), findsNothing);
        expect(find.text('Search results', skipOffstage: false), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 31));
      }
    });
  });
}
