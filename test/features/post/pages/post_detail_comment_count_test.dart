import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/reported_content_visibility_service.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/comment/bloc/comment_bloc.dart';
import 'package:veryfyd/features/comment/bloc/comment_event.dart';
import 'package:veryfyd/features/comment/models/comment_model.dart';
import 'package:veryfyd/features/comment/repositories/comment_repository.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/pages/post_detail.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/features/post/widgets/post_card_overrides.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:visibility_detector/visibility_detector.dart';

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class _MockPostBloc extends MockBloc<PostEvent, PostState> implements PostBloc {}

class _MockReactionBloc extends MockBloc<ReactionEvent, ReactionState> implements ReactionBloc {}

class _MockCommentRepository extends Mock implements CommentRepository {}

/// Answers the page's read of [served] like the server does; every other request fails like a
/// dropped connection.
class _OnePostApiClient extends ApiClient {
  _OnePostApiClient(this.served) : super(baseUrl: 'http://127.0.0.1:9/v1');

  final Post served;

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    if (path == '/post/posts/${served.id}') {
      return Response<dynamic>(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: served.toJson(),
      );
    }
    throw DioException(requestOptions: RequestOptions(path: path));
  }

  @override
  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async => throw DioException(requestOptions: RequestOptions(path: path));
}

Post _post(String id, {required int commentsCount}) => Post(
  id: id,
  title: '',
  content: 'Hello world $id',
  publishedAt: DateTime(2026, 1, 1),
  totalPostReactions: 0,
  like: 0,
  love: 0,
  funny: 0,
  sad: 0,
  commentsCount: commentsCount,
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

Comment _comment(String id, Post post, {int replyCount = 0}) => Comment(
  id: id,
  content: 'Comment $id',
  createdAt: DateTime(2026, 1, 1),
  postId: post.id,
  author: post.author,
  replyCount: replyCount,
);

/// The number next to the comment icon of the card [key].
String? _commentCountOf(WidgetTester tester, Key key) {
  final icon = find.descendant(
    of: find.byKey(key),
    matching: find.byIcon(Icons.chat_bubble_outline_rounded),
  );
  final row = find.ancestor(of: icon, matching: find.byType(Row)).first;
  return tester.widget<Text>(find.descendant(of: row, matching: find.byType(Text)).first).data;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Waits until [done], pumping as it goes.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 60 && !done(); i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue, reason: 'waited for it');
}

/// A feed card of [post] with a button that opens the post page, for a signed-in viewer ('viewer-1')
/// who hid one comment of it earlier, and the CommentBloc both of them listen to. The server has 17
/// comments: one on the page and 16 replies to it.
class _Rig {
  _Rig(this.commentBloc, this.comments, this.showFeedCard);

  final CommentBloc commentBloc;
  final _MockCommentRepository comments;
  final ValueNotifier<bool> showFeedCard;

  /// The feed card scrolls away and comes back: a new State that reads what was left for it.
  Future<void> remountFeedCard(WidgetTester tester) async {
    showFeedCard.value = false;
    await _settle(tester);
    showFeedCard.value = true;
    await _settle(tester);
  }
}

Future<_Rig> _pumpFeedAndPage(WidgetTester tester, String postId) async {
  // The viewer hid one comment of this post: every count they see is the server's less one.
  ReportedContentVisibilityService.instance.hideComment(
    'viewer-1',
    'hidden-on-$postId',
    postId: postId,
  );
  final feedPost = _post(postId, commentsCount: 17);

  tester.view.physicalSize = const Size(360, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final getIt = GetIt.instance;
  await getIt.reset();
  addTearDown(getIt.reset);
  getIt.registerSingleton<ApiClient>(_OnePostApiClient(feedPost));
  getIt.registerLazySingleton<ImageRepository>(() => ImageRepository());
  final comments = _MockCommentRepository();
  when(
    () => comments.getPostComments(postId),
  ).thenAnswer((_) async => [_comment('c1', feedPost, replyCount: 16)]);
  when(
    () => comments.addComment(
      postId: postId,
      content: any(named: 'content'),
      imageFileId: any(named: 'imageFileId'),
      mentionedUserIds: any(named: 'mentionedUserIds'),
    ),
  ).thenAnswer((_) async => _comment('c2', feedPost));
  final commentBloc = CommentBloc(commentRepository: comments);
  addTearDown(commentBloc.close);
  final authBloc = _MockAuthBloc();
  whenListen(authBloc, const Stream<AuthState>.empty(), initialState: AuthUnauthenticatedState());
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
  final users =
      UserProvider()..setUser(
        UserFullProfile(
          id: 'viewer-1',
          workplaces: [],
          educationalBackgrounds: [],
          contactInformations: [],
        ),
      );
  final showFeedCard = ValueNotifier<bool>(true);
  addTearDown(showFeedCard.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeService>.value(value: ThemeService.instance),
        ChangeNotifierProvider<UserProvider>.value(value: users),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<PostBloc>.value(value: postBloc),
          BlocProvider<ReactionBloc>.value(value: reactionBloc),
          BlocProvider<CommentBloc>.value(value: commentBloc),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => SingleChildScrollView(
                    child: Column(
                      children: [
                        TextButton(
                          onPressed:
                              () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => PostDetailPage(postId: postId),
                                ),
                              ),
                          child: const Text('Open the post'),
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: showFeedCard,
                          builder:
                              (_, show, _) =>
                                  show
                                      ? PostCard(key: const Key('feed-card'), post: feedPost)
                                      : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  expect(_commentCountOf(tester, const Key('feed-card')), '16', reason: '17, less the hidden');
  return _Rig(commentBloc, comments, showFeedCard);
}

/// Opens the post page over the feed and waits for it to show the 17 comments, 16 for the viewer.
Future<void> _openPostPage(WidgetTester tester) async {
  await tester.tap(find.text('Open the post'));
  await tester.pump(const Duration(milliseconds: 500));
  await _until(tester, () => find.text('Comments (16)').evaluate().isNotEmpty);
}

/// Leaves the post page, and lets its pending timers run out.
Future<void> _leavePostPage(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(PostDetailPage))).pop();
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  await tester.pump(const Duration(seconds: 4));
}

void main() {
  final reportException = reportTestException;

  setUpAll(() {
    // Pictures and videos reach for plugins the test has not.
    reportTestException = (details, description) {
      if (details.exception is MissingPluginException) return;
      reportException(details, description);
    };
    registerFallbackValue(const LoadPostsEvent());
  });

  tearDownAll(() => reportTestException = reportException);

  setUp(() {
    PostCardOverrides.clear();
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(PostCardOverrides.clear);

  testWidgets('a comment added on the post page shows on the feed card of a viewer who hid one', (
    tester,
  ) async {
    final rig = await _pumpFeedAndPage(tester, 'p-detail');
    await _openPostPage(tester);

    // The viewer adds a comment there: 18 on the server, 17 for them.
    rig.commentBloc.add(const AddCommentEvent(postId: 'p-detail', content: 'Nice'));
    await _until(tester, () => find.text('Comments (17)').evaluate().isNotEmpty);
    expect(
      PostCardOverrides.commentsCount('p-detail'),
      18,
      reason: 'the count of the server is kept for the card of the feed, whichever page is shown',
    );

    await _leavePostPage(tester);
    await rig.remountFeedCard(tester);
    expect(_commentCountOf(tester, const Key('feed-card')), '17');
  });

  testWidgets('a comment hidden on the post page shows on the page and on the feed card', (
    tester,
  ) async {
    final rig = await _pumpFeedAndPage(tester, 'p-hide');
    await _openPostPage(tester);

    // The viewer reports and hides another comment: the server still has 17, they see 15.
    rig.commentBloc.add(
      const HideReportedCommentEvent(
        userId: 'viewer-1',
        postId: 'p-hide',
        commentId: 'c1',
        removedCount: 1,
      ),
    );
    await _until(tester, () => find.text('Comments (15)').evaluate().isNotEmpty);
    expect(PostCardOverrides.commentsCount('p-hide'), 17, reason: 'the count of the server');

    await _leavePostPage(tester);
    await rig.remountFeedCard(tester);
    expect(_commentCountOf(tester, const Key('feed-card')), '15');
  });
}
