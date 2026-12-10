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

Author _author(String id) => Author(
  id: id,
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
);

Post _post(String id, {String content = 'Hello'}) => Post(
  id: id,
  title: '',
  content: content,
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
  author: _author('author-$id'),
);

/// The post [id] shared again, with [pictures] on the original.
Post _repost(String id, {List<String> pictures = const []}) =>
    _post(id, content: 'Look at this one ' * 6).copyWith(
      sharedPost: SharedPost(
        id: 'orig-$id',
        title: '',
        content: 'The original post, long enough to need a few lines. ' * 40,
        publishedAt: DateTime(2026, 1, 1),
        totalPostReactions: 0,
        like: 0,
        love: 0,
        funny: 0,
        sad: 0,
        commentsCount: 0,
        tags: const [],
        images: pictures,
        privacy: PostPrivacy.public,
        createdAt: DateTime(2026, 1, 1),
        author: _author('orig-author'),
      ),
    );

/// The result list of a search (the Posts tab) with [results], and what scrolls inside its cards.
/// A scroll view without a key of its own inside a list that has one takes the offset the list
/// saved, so the cards are looked at after the list has been scrolled.
class _Rig {
  _Rig(this.tester, this.list);

  final WidgetTester tester;
  final ScrollController list;

  /// Every scrollable inside the cards: not the list itself.
  List<ScrollPosition> get insideTheCards =>
      tester
          .stateList<ScrollableState>(
            find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)),
          )
          .map((state) => state.position)
          .where((position) => !identical(position, list.position))
          .toList();

  /// The list is scrolled and the finger lifted, which is when the list saves its offset.
  Future<void> scrollTheList(double by) async {
    await tester.drag(find.byType(ListView).first, Offset(0, -by));
    await settle();
  }

  /// Not pumpAndSettle: a post with a picture keeps something turning.
  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

Future<_Rig> _pumpResults(WidgetTester tester, List<Post> results) async {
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
  whenListen(commentBloc, const Stream<CommentState>.empty(), initialState: CommentInitialState());
  final list = ScrollController();
  addTearDown(list.dispose);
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
          home: Scaffold(
            body: PostResultsList(
              results: results,
              status: SearchStatus.loaded,
              hasMore: false,
              query: 'hello',
              resultLabel: 'post',
              scrollController: list,
              onPostTap: (_) {},
              currentUserIsVerified: true,
              onRetry: () {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  return _Rig(tester, list);
}

void main() {
  testWidgets('the strip of pictures of a repost starts at its first picture', (tester) async {
    final rig = await _pumpResults(tester, [
      for (var i = 0; i < 30; i++) _repost('p$i', pictures: const ['a', 'b', 'c', 'd']),
    ]);
    expect(
      rig.insideTheCards.where((p) => p.axis == Axis.horizontal && p.maxScrollExtent > 0),
      isNotEmpty,
      reason: 'a repost has a strip of pictures that is wider than the card',
    );

    await rig.scrollTheList(2000);
    expect(rig.list.offset, greaterThan(1000), reason: 'the list was scrolled and saved it');
    await rig.scrollTheList(1200); // new cards are made after the save

    expect(rig.insideTheCards, isNotEmpty);
    expect(
      rig.insideTheCards.map((p) => p.pixels),
      everyElement(0),
      reason: 'a card made while scrolling starts at its beginning, not at the offset of the list',
    );
  });
}
