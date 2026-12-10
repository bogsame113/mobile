import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/group/pages/groups_page.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/bloc/comment_state.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/bloc/post_creation_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_creation_event.dart';
import 'package:veryfyd/features/post/bloc/post_creation_state.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState>
    implements AuthBloc {}

class _MockPostBloc extends MockBloc<PostEvent, PostState>
    implements PostBloc {}

class _MockReactionBloc extends MockBloc<ReactionEvent, ReactionState>
    implements ReactionBloc {}

class _MockCommentBloc extends MockBloc<CommentEvent, CommentState>
    implements CommentBloc {}

class _MockPostCreationBloc
    extends MockBloc<PostCreationEvent, PostCreationState>
    implements PostCreationBloc {}

/// Three communities with [pages] pages of two posts each. A later page is newer, so a page that
/// leaks into the wrong feed shows at the top of it.
class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://127.0.0.1:9/v1');

  static const groupPostsPath = '/post/posts/groups/';
  int pages = 1;
  bool failPosts = false;
  bool failGroups = false;

  /// Holds the response of this page number of every community until it completes.
  int? holdPage;
  Completer<void>? hold;
  final requests = <String>[];

  int get postRequests =>
      requests.where((path) => path.startsWith(groupPostsPath)).length;

  Map<String, dynamic> _page(
    List<Map<String, dynamic>> items, {
    bool hasNextPage = false,
  }) => {
    'items': items,
    'currentPage': 1,
    'pageSize': 10,
    'totalCount': items.length,
    'totalPages': 1,
    'hasPreviousPage': false,
    'hasNextPage': hasNextPage,
  };

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    requests.add(path);
    final request = RequestOptions(path: path);
    Response ok(Map<String, dynamic> data) =>
        Response(requestOptions: request, statusCode: 200, data: data);

    if (path == '/connection/organizations/my') {
      if (failGroups) throw DioException(requestOptions: request);
      return ok(
        _page([
          for (var i = 0; i < 3; i++)
            {'id': 'g$i', 'name': 'Community $i', 'accessType': 'private'},
        ]),
      );
    }
    if (!path.startsWith(groupPostsPath)) return ok(_page(const []));

    if (failPosts) throw DioException(requestOptions: request);
    final groupId = path.substring(groupPostsPath.length);
    final page = int.parse(queryParameters!['pageNumber'] as String);
    if (page == holdPage) await hold!.future;
    return ok(
      _page([
        for (var i = 0; i < 2; i++)
          {
            'id': '$groupId-$page-$i',
            'content': 'post $groupId $page $i',
            'publishedAt': '2026-10-${10 + page}T1$i:00:00Z',
            'createdAt': '2026-10-${10 + page}T1$i:00:00Z',
            'author': {'id': 'author'},
          },
      ], hasNextPage: page < pages),
    );
  }
}

Future<void> _pumpGroupsPage(WidgetTester tester, _Api api) async {
  tester.view.physicalSize = const Size(400, 500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final getIt = GetIt.instance;
  await getIt.reset();
  addTearDown(getIt.reset);
  getIt.registerSingleton<ApiClient>(api);
  getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());

  final authBloc = _MockAuthBloc();
  whenListen(
    authBloc,
    const Stream<AuthState>.empty(),
    initialState: AuthUnauthenticatedState(),
  );
  final creationBloc = _MockPostCreationBloc();
  whenListen(
    creationBloc,
    const Stream<PostCreationState>.empty(),
    initialState: const PostCreationIdle(),
  );
  final postBloc = _MockPostBloc();
  whenListen(
    postBloc,
    const Stream<PostState>.empty(),
    initialState: const PostLoadedState(posts: []),
  );
  final reactionBloc = _MockReactionBloc();
  whenListen(
    reactionBloc,
    const Stream<ReactionState>.empty(),
    initialState: ReactionInitialState(),
  );
  final commentBloc = _MockCommentBloc();
  whenListen(
    commentBloc,
    const Stream<CommentState>.empty(),
    initialState: CommentInitialState(),
  );
  final users =
      UserProvider()..setUser(
        UserFullProfile(
          id: 'viewer-1',
          workplaces: [],
          educationalBackgrounds: [],
          contactInformations: [],
        ),
      );

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeService>.value(
          value: ThemeService.instance,
        ),
        ChangeNotifierProvider<UserProvider>.value(value: users),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<PostCreationBloc>.value(value: creationBloc),
          BlocProvider<PostBloc>.value(value: postBloc),
          BlocProvider<ReactionBloc>.value(value: reactionBloc),
          BlocProvider<CommentBloc>.value(value: commentBloc),
        ],
        child: const MaterialApp(home: GroupsPage()),
      ),
    ),
  );
  await _settle(tester);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder get _feedList => find.descendant(
  of: find.byType(RefreshIndicator).first,
  matching: find.byType(ListView),
);

ScrollController get _controller =>
    (_feedList.evaluate().single.widget as ListView).controller!;

/// Reaches the bottom of the feed, one scroll event per call.
Future<void> _scrollToBottom(WidgetTester tester) async {
  final max = _controller.position.maxScrollExtent;
  _controller.jumpTo(max - 50);
  await tester.pump();
  _controller.jumpTo(max);
  await _settle(tester);
}

/// The cards of posts that came from this page of their community.
Finder _postsOfPage(int page) => find.byWidgetPredicate((widget) {
  final key = widget.key;
  return key is ValueKey<String> &&
      key.value.startsWith('feed_post_') &&
      key.value.contains('-$page-');
});

void main() {
  testWidgets('end of feed stops loading', (tester) async {
    final api = _Api();
    await _pumpGroupsPage(tester, api);
    expect(
      api.postRequests,
      3,
      reason: 'one request per community when the tab opens',
    );
    expect(find.byType(PostCard), findsWidgets);

    for (var i = 0; i < 3; i++) {
      await _scrollToBottom(tester);
    }

    expect(
      api.postRequests,
      3,
      reason: 'every community has ended, nothing is requested',
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('empty incomplete load shows Try again', (tester) async {
    await _pumpGroupsPage(tester, _Api()..failPosts = true);

    expect(find.text('Unable to load community posts'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('No community posts yet'), findsNothing);
  });

  testWidgets('stale page after refresh is dropped', (tester) async {
    final api =
        _Api()
          ..pages = 3
          ..holdPage = 2
          ..hold = Completer<void>();
    await _pumpGroupsPage(tester, api);
    expect(api.postRequests, 3);

    // Page 2 is requested and held.
    await _scrollToBottom(tester);
    expect(api.postRequests, 6);

    // Pull to refresh while it is in flight.
    _controller.jumpTo(0);
    await tester.drag(_feedList, const Offset(0, 300));
    await _settle(tester);
    expect(
      api.postRequests,
      9,
      reason: 'the refresh asks every community for its first page',
    );

    api.hold!.complete();
    await _settle(tester);

    expect(_postsOfPage(1), findsWidgets);
    expect(
      _postsOfPage(2),
      findsNothing,
      reason: 'the page that started before the refresh',
    );

    // The refreshed feed still pages.
    await _scrollToBottom(tester);
    expect(api.postRequests, 12);
    _controller.jumpTo(0);
    await _settle(tester);
    expect(_postsOfPage(2), findsWidgets);
  });

  testWidgets('failed refresh does not retry on scroll', (tester) async {
    final api = _Api();
    await _pumpGroupsPage(tester, api);
    expect(find.byType(PostCard), findsWidgets);

    // Pull to refresh while the community list cannot be read.
    api.failGroups = true;
    _controller.jumpTo(0);
    await tester.drag(_feedList, const Offset(0, 300));
    await _settle(tester);
    final listReads =
        api.requests
            .where((path) => path == '/connection/organizations/my')
            .length;
    final total = api.requests.length;
    expect(listReads, 2, reason: 'the refresh read the list once and failed');

    for (var i = 0; i < 3; i++) {
      await _scrollToBottom(tester);
    }

    expect(
      api.requests.length,
      total,
      reason: 'scrolling must not fire further requests',
    );
  });
}
