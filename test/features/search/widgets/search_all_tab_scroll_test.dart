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
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/bloc/comment_state.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/features/search/models/search_hashtag_result.dart';
import 'package:veryfyd/features/search/pages/search_page.dart';
import 'package:veryfyd/features/search/repositories/search_repository.dart';
import 'package:veryfyd/features/search/services/recent_searches_service.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _MockPostBloc extends MockBloc<PostEvent, PostState> implements PostBloc {}

class _MockReactionBloc extends MockBloc<ReactionEvent, ReactionState> implements ReactionBloc {}

class _MockCommentBloc extends MockBloc<CommentEvent, CommentState> implements CommentBloc {}

/// Every request fails: the page gets its results from [_FakeSearchRepository].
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

Post _post(String id) => Post(
  id: id,
  title: '',
  content: 'Hello world $id',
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
    id: 'author-$id',
    firstName: 'Jane',
    lastName: 'Doe',
    email: 'jane@example.com',
    profile: Profile(
      id: 'profile-$id',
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
);

/// Eight hashtags (a row wider than the screen), three mentions and three posts, with more behind
/// each: the All tab is long enough to scroll, and has a row of its own that scrolls sideways.
class _FakeSearchRepository extends SearchRepository {
  _FakeSearchRepository(ApiClient api) : super(apiClient: api);

  @override
  Future<UnifiedSearchResponse> search({required String query}) async => UnifiedSearchResponse(
    query: query,
    people: const [],
    peopleTotalCount: 0,
    hasMorePeople: false,
    hashtags: [for (var i = 0; i < 8; i++) SearchHashtagResult(tag: 'hashtag$i', postCount: 5)],
    hashtagsTotalCount: 8,
    hasMoreHashtags: false,
    mentions: [for (var i = 0; i < 3; i++) _post('m$i')],
    mentionsTotalCount: 10,
    hasMoreMentions: true,
    posts: [for (var i = 0; i < 3; i++) _post('p$i')],
    postsTotalCount: 10,
    hasMorePosts: true,
  );
}

void main() {
  // Nothing keeps a search tab alive while another one is shown (the PostCards in it used to), so
  // the All tab is disposed too. Like the lists of the other tabs it is restored by the page
  // storage, which needs a key on the scroll view.
  testWidgets('the All tab and its hashtag row get their scroll positions back after a visit to '
      'another tab', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final getIt = GetIt.instance;
    await getIt.reset();
    addTearDown(getIt.reset);
    final api = _OfflineApiClient();
    getIt.registerSingleton<ApiClient>(api);
    getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());
    getIt.registerSingleton<SearchRepository>(_FakeSearchRepository(api));
    getIt.registerSingleton<RecentSearchesService>(RecentSearchesService());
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
          ChangeNotifierProvider<ThemeService>.value(value: ThemeService.instance),
          ChangeNotifierProvider<UserProvider>.value(value: users),
        ],
        child: MultiBlocProvider(
          providers: [
            BlocProvider<PostBloc>.value(value: postBloc),
            BlocProvider<ReactionBloc>.value(value: reactionBloc),
            BlocProvider<CommentBloc>.value(value: commentBloc),
          ],
          child: const MaterialApp(home: SearchPage()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField), 'hello');
    await tester.pump(const Duration(milliseconds: 500)); // the search is debounced
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(PostCard), findsWidgets, reason: 'the All tab shows the results');

    final allScroll = find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.scrollDirection == Axis.vertical,
    );
    double allOffset() =>
        tester
            .state<ScrollableState>(
              find.descendant(of: allScroll.first, matching: find.byType(Scrollable)).first,
            )
            .position
            .pixels;

    Future<void> openTab(String label) async {
      final chip = find.descendant(
        of: find.byType(ChoiceChip),
        matching: find.textContaining('$label ('),
      );
      await tester.ensureVisible(chip);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(chip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    // The row scrolls sideways inside the All tab: the page storage must not mix its offset up
    // with the one of the tab, which the tab's key would do for a scrollable without a key.
    final hashtagRow = find.byWidgetPredicate(
      (w) => w is ListView && w.scrollDirection == Axis.horizontal,
    );
    double rowOffset() =>
        tester
            .state<ScrollableState>(
              find.descendant(of: hashtagRow.first, matching: find.byType(Scrollable)).first,
            )
            .position
            .pixels;
    await tester.drag(hashtagRow.first, const Offset(-300, 0));
    await tester.pump(const Duration(milliseconds: 500));
    final rowScrolled = rowOffset();
    expect(rowScrolled, greaterThan(100), reason: 'the hashtag row was scrolled');

    await tester.drag(allScroll.first, const Offset(0, -900));
    await tester.pump(const Duration(milliseconds: 500));
    final scrolled = allOffset();
    expect(scrolled, greaterThan(500), reason: 'the All tab was scrolled');
    expect(rowOffset(), rowScrolled, reason: 'scrolling the tab leaves the row where it is');

    await openTab('Posts');
    expect(allScroll, findsNothing, reason: 'the All tab is gone while another one is shown');
    await openTab('All');

    expect(allOffset(), closeTo(scrolled, 1), reason: 'the All tab is where it was');
    expect(rowOffset(), closeTo(rowScrolled, 1), reason: 'the row is where it was, not at the tab');

    // The page's debounce and focus timers must not outlive the test.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
