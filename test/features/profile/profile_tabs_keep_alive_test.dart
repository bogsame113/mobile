import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/connection_request_stream_service.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/pages/user_post_page.dart';
import 'package:veryfyd/features/profile/widgets/profile_post_collection_view.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _MockPostBloc extends MockBloc<PostEvent, PostState> implements PostBloc {}

class _MockReactionBloc extends MockBloc<ReactionEvent, ReactionState> implements ReactionBloc {}

class _MockConnectionRequestStreamService extends Mock implements ConnectionRequestStreamService {}

/// Counts the author-posts reads and answers them with an empty page.
class _RecordingApiClient extends ApiClient {
  _RecordingApiClient() : super(baseUrl: 'http://127.0.0.1:9/v1');

  int authorPostReads = 0;

  /// Every page is full and claims another page after it.
  bool endlessAuthorPosts = false;

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    if (path.startsWith('/post/posts/author/')) {
      authorPostReads++;
      if (endlessAuthorPosts) {
        final page = queryParameters?['pageNumber'];
        return Response<dynamic>(
          requestOptions: RequestOptions(path: path),
          statusCode: 200,
          data: {
            'items': [
              for (var i = 0; i < 20; i++)
                {
                  'id': 'post-$page-$i',
                  'content': 'post',
                  'publishedAt': '2026-10-11T10:00:00Z',
                  'createdAt': '2026-10-11T10:00:00Z',
                  'author': const {'id': 'user-123'},
                },
            ],
            'currentPage': int.parse('$page'),
            'pageSize': 20,
            'totalCount': 100000,
            'totalPages': 5000,
            'hasPreviousPage': false,
            'hasNextPage': true,
          },
        );
      }
      return Response<dynamic>(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: const {
          'items': <dynamic>[],
          'currentPage': 1,
          'pageSize': 20,
          'totalCount': 0,
          'totalPages': 1,
          'hasPreviousPage': false,
          'hasNextPage': false,
        },
      );
    }
    throw DioException(requestOptions: RequestOptions(path: path));
  }
}

/// A two-tab view like the profile's, with [tab] first and a plain page second.
Future<void> _pumpTabs(WidgetTester tester, Widget tab, {required _RecordingApiClient api}) async {
  SharedPreferences.setMockInitialValues({});
  final getIt = GetIt.instance;
  await getIt.reset();
  addTearDown(getIt.reset);
  getIt.registerSingleton<ApiClient>(api);
  getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());
  final connections = _MockConnectionRequestStreamService();
  when(() => connections.startStream()).thenAnswer((_) async {});
  when(() => connections.countStream).thenAnswer((_) => const Stream<int>.empty());
  when(() => connections.currentCount).thenReturn(0);
  getIt.registerSingleton<ConnectionRequestStreamService>(connections);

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

  await tester.pumpWidget(
    ChangeNotifierProvider<UserProvider>(
      create: (_) => UserProvider(),
      child: MultiBlocProvider(
        providers: [
          BlocProvider<PostBloc>.value(value: postBloc),
          BlocProvider<ReactionBloc>.value(value: reactionBloc),
        ],
        child: MaterialApp(
          home: DefaultTabController(
            length: 2,
            child: Scaffold(
              appBar: AppBar(bottom: const TabBar(tabs: [Tab(text: 'first'), Tab(text: 'second')])),
              body: TabBarView(children: [tab, const Center(child: Text('second page'))]),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

/// Opens the second tab and comes back, like a user looking at another profile section.
Future<void> _leaveAndComeBack(WidgetTester tester) async {
  await tester.tap(find.text('second'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  expect(find.text('second page'), findsOneWidget);
  await tester.tap(find.text('first'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUpAll(() {
    registerFallbackValue(const LoadPostsEvent());
  });

  // The posts of a profile tab used to keep the tab alive through the PostCards in them. The
  // cards no longer do, so the tab pages ask for it themselves.
  testWidgets('the Posts tab is not loaded again when the user comes back to it', (tester) async {
    final api = _RecordingApiClient();
    await _pumpTabs(tester, const UserPostPage(userId: 'user-123'), api: api);
    expect(api.authorPostReads, 1);

    await _leaveAndComeBack(tester);

    expect(api.authorPostReads, 1);
  });

  testWidgets('the Posts tab reads at most 25 pages of an endless author feed', (tester) async {
    final api = _RecordingApiClient()..endlessAuthorPosts = true;
    await _pumpTabs(tester, const UserPostPage(userId: 'user-123'), api: api);
    await tester.pump(const Duration(milliseconds: 100));
    expect(api.authorPostReads, 25);
    // The harness lacks the blocs a PostCard needs; only the reads matter here.
    expect(tester.takeException(), isNotNull);
  });

  testWidgets('a post collection tab is not loaded again when the user comes back to it', (
    tester,
  ) async {
    var loads = 0;
    final collection = ProfilePostCollectionView(
      loadPage: (page, pageSize) async {
        loads++;
        return PaginatedPostsResponse(
          items: const [],
          currentPage: 1,
          pageSize: pageSize,
          totalCount: 0,
          totalPages: 1,
          hasPreviousPage: false,
          hasNextPage: false,
        );
      },
      emptyTitle: 'Nothing here',
      emptySubtitle: 'Nothing yet.',
    );
    await _pumpTabs(tester, collection, api: _RecordingApiClient());
    expect(loads, 1);

    await _leaveAndComeBack(tester);

    expect(loads, 1);
  });
}
