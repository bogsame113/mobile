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
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/bloc/comment_state.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/features/search/bloc/search_state.dart';
import 'package:veryfyd/features/search/widgets/post_results_list.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _MockPostBloc extends MockBloc<PostEvent, PostState> implements PostBloc {}

class _MockReactionBloc extends MockBloc<ReactionEvent, ReactionState> implements ReactionBloc {}

class _MockCommentBloc extends MockBloc<CommentEvent, CommentState> implements CommentBloc {}

/// Every request fails: the cards under test only need to build.
class _OfflineApiClient extends ApiClient {
  _OfflineApiClient() : super(baseUrl: 'http://127.0.0.1:9/v1');

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async => throw DioException(requestOptions: RequestOptions(path: path));

  @override
  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async => throw DioException(requestOptions: RequestOptions(path: path));
}

List<Post> _posts(String prefix, int count) => [
  for (var i = 0; i < count; i++)
    Post(
      id: '$prefix-$i',
      title: '',
      content: 'Hello $prefix $i',
      publishedAt: DateTime(2026, 1, 1),
      totalPostReactions: 0,
      like: 0,
      love: 0,
      funny: 0,
      sad: 0,
      commentsCount: 0,
      tags: const [],
      images: const [],
      privacy: PostPrivacy.public,
      createdAt: DateTime(2026, 1, 1),
      author: Author(
        id: 'author-$prefix-$i',
        firstName: 'Jane',
        lastName: 'Doe',
        email: 'jane@example.com',
        profile: Profile(
          id: 'profile-$prefix-$i',
          userName: 'janedoe',
          profilePic: '',
          aboutMe: '',
          gender: '',
          birthdate: DateTime(2000, 1, 1),
        ),
        educationalBackground: const [],
        contactInformation: const [],
        workplace: const [],
      ),
    ),
];

void main() {
  // Nothing keeps these pages alive any more (their PostCards used to), so a tab that is left is
  // disposed. The page storage restores the scroll offset of the list when it comes back, and only
  // when each list has a key of its own: the Posts and the Mentions tab are two lists of the same
  // widget on one page.
  testWidgets('each search tab gets its own scroll position back after a tab switch', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final getIt = GetIt.instance;
    await getIt.reset();
    addTearDown(getIt.reset);
    getIt.registerSingleton<ApiClient>(_OfflineApiClient());
    getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());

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

    final postsScroll = ScrollController();
    final mentionsScroll = ScrollController();
    addTearDown(postsScroll.dispose);
    addTearDown(mentionsScroll.dispose);
    PostResultsList list(String label, List<Post> results, ScrollController controller) =>
        PostResultsList(
          results: results,
          status: SearchStatus.loaded,
          hasMore: false,
          query: 'hello',
          resultLabel: label,
          scrollController: controller,
          onPostTap: (_) {},
          currentUserIsVerified: true,
          onRetry: () {},
        );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeService>.value(value: ThemeService.instance),
          ChangeNotifierProvider<UserProvider>(create: (_) => UserProvider()),
        ],
        child: MultiBlocProvider(
          providers: [
            BlocProvider<PostBloc>.value(value: postBloc),
            BlocProvider<ReactionBloc>.value(value: reactionBloc),
            BlocProvider<CommentBloc>.value(value: commentBloc),
          ],
          child: MaterialApp(
            home: DefaultTabController(
              length: 2,
              child: Scaffold(
                appBar: AppBar(
                  bottom: const TabBar(tabs: [Tab(text: 'Posts'), Tab(text: 'Mentions')]),
                ),
                body: TabBarView(
                  children: [
                    list('post', _posts('post', 30), postsScroll),
                    list('mention', _posts('mention', 30), mentionsScroll),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    Future<void> openTab(String name) async {
      await tester.tap(find.text(name));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    await tester.drag(find.byType(ListView).first, const Offset(0, -1500));
    await tester.pump(const Duration(milliseconds: 500));
    final postsOffset = postsScroll.offset;
    expect(postsOffset, greaterThan(500), reason: 'the Posts tab was scrolled');

    await openTab('Mentions');
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pump(const Duration(milliseconds: 500));
    final mentionsOffset = mentionsScroll.offset;
    expect(mentionsOffset, greaterThan(100), reason: 'the Mentions tab was scrolled');
    expect(mentionsOffset, isNot(closeTo(postsOffset, 1)), reason: 'two different positions');

    await openTab('Posts');
    expect(postsScroll.offset, closeTo(postsOffset, 1), reason: 'the Posts tab is where it was');

    await openTab('Mentions');
    expect(
      mentionsScroll.offset,
      closeTo(mentionsOffset, 1),
      reason: 'the Mentions tab is where it was, not at the position of the Posts tab',
    );
  });
}
