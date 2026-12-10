import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/models/post_stats_model.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';

class MockPostRepository extends Mock implements PostRepository {}

/// Two accounts, one phone, one app process (ticket 2636). Account A's session
/// ends (logout and an expired session both run [SessionCleanup.run]); account
/// B signs in and must never be shown anything of A's.
void main() {
  late MockPostRepository repo;
  late PostBloc bloc;
  late List<PostState> seenByB;
  late StreamSubscription<PostState> subscription;

  void serverReturns(List<String> ids) {
    when(
      () => repo.getPostsPaginated(any(), any(), hashtag: any(named: 'hashtag')),
    ).thenAnswer((_) async => _page(ids));
  }

  /// Account A opens the feed and gets [ids].
  Future<void> accountALoads(List<String> ids) async {
    serverReturns(ids);
    bloc.add(const LoadPostsEvent(reset: true));
    await bloc.stream.firstWhere((state) => state is PostLoadedState);
  }

  /// Account A's session ends. Everything emitted from here on is what
  /// account B can be shown.
  Future<void> sessionEnds() async {
    subscription = bloc.stream.listen(seenByB.add);
    SessionCleanup.run();
    await pumpEventQueue();
  }

  /// Account B's new HomePage asks for the feed. `showLoading: false` is what
  /// it sends when the bloc still holds a list.
  Future<void> accountBLoads() async {
    serverReturns(['b-1']);
    bloc.add(const LoadPostsEvent(showLoading: false, reset: true));
    await bloc.stream.firstWhere((state) => state is PostLoadedState);
    await pumpEventQueue();
  }

  Iterable<String> idsSeenByB() => seenByB.expand(_idsIn);

  setUp(() {
    repo = MockPostRepository();
    bloc = PostBloc(postRepository: repo);
    seenByB = <PostState>[];
    subscription = const Stream<PostState>.empty().listen((_) {});
  });

  tearDown(() async {
    await subscription.cancel();
    await bloc.close();
  });

  test('the next account is never shown the previous feed or its just-created post', () async {
    await accountALoads(['a-private']);
    bloc.add(InsertCreatedPostEvent(post: _post('a-new')));
    await bloc.stream.firstWhere((state) => _idsIn(state).contains('a-new'));

    await sessionEnds();
    await accountBLoads();
    // Every reload merges the just-created posts again.
    await accountBLoads();

    expect(idsSeenByB(), isNot(contains('a-private')));
    expect(idsSeenByB(), isNot(contains('a-new')));
    expect(_idsIn(bloc.state), ['b-1']);
  });

  test('a session end leaves no list in the state', () async {
    await accountALoads(['a-private']);

    await sessionEnds();

    expect(bloc.state, isA<PostInitialState>());
  });

  test('a post whose create request answers after the session ended is not kept', () async {
    final created = Completer<Post>();
    when(
      () => repo.createPost(
        title: any(named: 'title'),
        content: any(named: 'content'),
        tags: any(named: 'tags'),
        privacy: any(named: 'privacy'),
        imageUrls: any(named: 'imageUrls'),
      ),
    ).thenAnswer((_) => created.future);
    await accountALoads(['a-private']);
    bloc.add(const CreatePostEvent(title: 'title', content: 'content'));
    await bloc.stream.firstWhere((state) => state is PostSubmittingState);

    await sessionEnds();
    created.complete(_post('a-late'));
    // The handler waits 200 ms before its last state.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await accountBLoads();

    expect(idsSeenByB(), isNot(contains('a-late')));
    expect(_idsIn(bloc.state), ['b-1']);
  });

  test('a delete that fails after the session ended does not put the old list back', () async {
    final deleting = Completer<void>();
    when(() => repo.deletePost(any())).thenAnswer((_) => deleting.future);
    await accountALoads(['a-1', 'a-2']);
    bloc.add(const DeletePostEvent(postId: 'a-1'));
    await pumpEventQueue();

    await sessionEnds();
    deleting.completeError(Exception('offline'));
    await pumpEventQueue();

    expect(idsSeenByB(), isEmpty);
    expect(bloc.state, isA<PostInitialState>());
  });

  test('an update answering after the session ended leaks nothing', () async {
    final updating = Completer<Post>();
    when(
      () => repo.updatePost(
        any(),
        title: any(named: 'title'),
        content: any(named: 'content'),
        tags: any(named: 'tags'),
        privacy: any(named: 'privacy'),
        imageUrls: any(named: 'imageUrls'),
        mentionedUserIds: any(named: 'mentionedUserIds'),
      ),
    ).thenAnswer((_) => updating.future);
    await accountALoads(['a-1', 'a-2']);
    bloc.add(const UpdatePostEvent(postId: 'a-1', title: 't', content: 'c'));
    await pumpEventQueue();

    await sessionEnds();
    updating.complete(_post('a-1'));
    await pumpEventQueue();

    expect(idsSeenByB(), isEmpty);
    expect(bloc.state, isA<PostInitialState>());
  });

  test('a share that fails after the session ended does not put the old list back', () async {
    final sharing = Completer<Post>();
    when(
      () => repo.sharePost(
        sharedPostId: any(named: 'sharedPostId'),
        title: any(named: 'title'),
        content: any(named: 'content'),
        mentionedUserIds: any(named: 'mentionedUserIds'),
      ),
    ).thenAnswer((_) => sharing.future);
    await accountALoads(['a-1', 'a-2']);
    bloc.add(const SharePostToFeedEvent(postId: 'a-1'));
    await pumpEventQueue();

    await sessionEnds();
    sharing.completeError(Exception('offline'));
    await pumpEventQueue();

    expect(idsSeenByB(), isEmpty);
    expect(bloc.state, isA<PostInitialState>());
  });

  test('a reaction that fails after the session ended does not put the old list back', () async {
    final reacting = Completer<void>();
    when(() => repo.reactToPost(any(), any())).thenAnswer((_) => reacting.future);
    await accountALoads(['a-1', 'a-2']);
    bloc.add(const ReactToPostEvent(postId: 'a-1', reactionType: 'like'));
    await pumpEventQueue();

    await sessionEnds();
    reacting.completeError(Exception('offline'));
    await pumpEventQueue();

    expect(idsSeenByB(), isEmpty);
    expect(bloc.state, isA<PostInitialState>());
  });

  test('a post with media whose upload answers after the session ended is not kept', () async {
    final creating = Completer<Post>();
    when(
      () => repo.createPostWithImages(
        title: any(named: 'title'),
        content: any(named: 'content'),
        tags: any(named: 'tags'),
        privacy: any(named: 'privacy'),
        imageFiles: any(named: 'imageFiles'),
        videoFile: any(named: 'videoFile'),
        mentionedUserIds: any(named: 'mentionedUserIds'),
      ),
    ).thenAnswer((_) => creating.future);
    await accountALoads(['a-private']);
    bloc.add(const CreatePostWithMediaEvent(title: 'title', content: 'content'));
    await bloc.stream.firstWhere((state) => state is PostSubmittingState);

    await sessionEnds();
    creating.complete(_post('a-late'));
    // The handler waits 200 ms before its last state.
    await Future<void>.delayed(const Duration(milliseconds: 300));

    expect(idsSeenByB(), isEmpty);
  });

  test('a single-post refresh answering after the session ended leaks nothing', () async {
    final refreshing = Completer<Post>();
    when(() => repo.getPostById(any())).thenAnswer((_) => refreshing.future);
    await accountALoads(['a-1', 'a-2']);
    bloc.add(const RefreshSinglePostEvent(postId: 'a-1'));
    await pumpEventQueue();

    await sessionEnds();
    refreshing.complete(_post('a-1'));
    await pumpEventQueue();

    expect(idsSeenByB(), isEmpty);
  });

  test('a profile answering after the session ended is not shown to the next account', () async {
    final loading = Completer<Map<String, String>>();
    when(() => repo.getUserProfileData()).thenAnswer((_) => loading.future);
    bloc.add(const LoadUserProfileEvent());
    await pumpEventQueue();

    await sessionEnds();
    loading.complete({'profilePicture': 'a.png', 'fullName': 'Alice A'});
    await pumpEventQueue();

    expect(seenByB.whereType<PostUserProfileLoadedState>(), isEmpty);
    expect(bloc.state, isA<PostInitialState>());
  });

  test('post stats answering after the session ended are not shown to the next account', () async {
    final loading = Completer<PostStats>();
    when(() => repo.getPostStats(any())).thenAnswer((_) => loading.future);
    bloc.add(const FetchPostStatsEvent('a'));
    await pumpEventQueue();

    await sessionEnds();
    loading.complete(PostStats(total: 3, publicCount: 1, privateCount: 2));
    await pumpEventQueue();

    expect(seenByB.whereType<PostStatsLoadedState>(), isEmpty);
    expect(bloc.state, isA<PostInitialState>());
  });

  test('an update without images answering after the session ended leaks nothing', () async {
    final updating = Completer<Post>();
    when(
      () => repo.updatePost(
        any(),
        title: any(named: 'title'),
        content: any(named: 'content'),
        tags: any(named: 'tags'),
        privacy: any(named: 'privacy'),
        imageUrls: any(named: 'imageUrls'),
        mentionedUserIds: any(named: 'mentionedUserIds'),
      ),
    ).thenAnswer((_) => updating.future);
    await accountALoads(['a-1', 'a-2']);
    bloc.add(const UpdatePostWithImagesEvent(postId: 'a-1', title: 't', content: 'c'));
    await pumpEventQueue();

    await sessionEnds();
    updating.complete(_post('a-1'));
    await pumpEventQueue();

    expect(idsSeenByB(), isEmpty);
    expect(bloc.state, isA<PostInitialState>());
  });

  test('ending the session of a closed bloc does nothing', () async {
    await bloc.close();

    expect(bloc.endSession, returnsNormally);
  });
}

/// The ids of every post [state] carries, whichever state it is.
Iterable<String> _idsIn(PostState state) => switch (state) {
  PostLoadedState s => s.posts.map((post) => post.id),
  PostRefreshingState s => s.posts.map((post) => post.id),
  PostNetworkErrorState s => s.cachedPosts.map((post) => post.id),
  PostRetryingState s => s.cachedPosts.map((post) => post.id),
  PostSubmittedState s => [s.post.id],
  _ => const <String>[],
};

PaginatedPostsResponse _page(List<String> ids) => PaginatedPostsResponse(
  items: [for (final id in ids) _post(id)],
  currentPage: 1,
  pageSize: ids.length,
  totalCount: ids.length,
  totalPages: 1,
  hasPreviousPage: false,
  hasNextPage: false,
);

Post _post(String id) => Post(
  id: id,
  title: 'Post $id',
  content: 'content $id',
  publishedAt: DateTime(2026, 3, 10, 8),
  totalPostReactions: 0,
  like: 0,
  love: 0,
  funny: 0,
  sad: 0,
  commentsCount: 0,
  tags: const [],
  images: const [],
  privacy: PostPrivacy.public,
  createdAt: DateTime(2026, 3, 10, 8),
  author: Author(
    id: 'author-$id',
    firstName: 'First',
    lastName: 'Last',
    email: '$id@example.com',
    profile: Profile(
      id: 'profile-$id',
      userName: id,
      profilePic: '',
      aboutMe: '',
      gender: '',
      birthdate: DateTime(1990, 1, 1),
    ),
    educationalBackground: const [],
    contactInformation: const [],
    workplace: const [],
  ),
  reactionCount: 0,
  shareCount: 0,
  viewCount: 0,
);
