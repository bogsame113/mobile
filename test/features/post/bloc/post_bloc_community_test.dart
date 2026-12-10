import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';

import 'post_bloc_test.dart'
    show
        MockGroupRepository,
        MockPostRepository,
        buildPost;

typedef _Page = ({List<Post> posts, bool hasNextPage, bool incomplete});

/// The Community tab reads one bounded page per scroll through
/// `GroupRepository.getMyCommunityPosts`. These tests count the loader calls:
/// one per page, `reset` only on refresh, and no call once paging has ended.
void main() {
  late MockPostRepository posts;
  late MockGroupRepository groups;
  late PostBloc bloc;

  _Page page(
    List<Post> items, {
    bool hasNextPage = true,
    bool incomplete = false,
  }) => (posts: items, hasNextPage: hasNextPage, incomplete: incomplete);

  List<Post> batch(String prefix, {int count = 10}) => [
    for (var i = 0; i < count; i++) buildPost(id: '$prefix$i', authorId: 'a'),
  ];

  void stubLoader(
    Future<_Page> Function(Invocation invocation, bool reset) answer,
  ) {
    when(
      () => groups.getMyCommunityPosts(
        pageSize: any(named: 'pageSize'),
        reset: any(named: 'reset'),
      ),
    ).thenAnswer((invocation) {
      return answer(invocation, invocation.namedArguments[#reset] as bool);
    });
  }

  void verifyLoaderCalls(int count, {required bool reset}) {
    verify(
      () => groups.getMyCommunityPosts(pageSize: 10, reset: reset),
    ).called(count);
  }

  void verifyNoLoaderCall() {
    verifyNever(
      () => groups.getMyCommunityPosts(
        pageSize: any(named: 'pageSize'),
        reset: any(named: 'reset'),
      ),
    );
  }

  List<Post> shownPosts() => (bloc.state as PostLoadedState).posts;

  Future<void> loadPage({bool reset = false, String? hashtag}) async {
    bloc.add(
      LoadCommunityPostsEvent(
        showLoading: reset,
        reset: reset,
        hashtag: hashtag,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }

  setUp(() {
    posts = MockPostRepository();
    groups = MockGroupRepository();
    bloc = PostBloc(
      postRepository: posts,
      groupRepository: groups,
    );
  });

  tearDown(() => bloc.close());

  test('one loader call per page, reset only on refresh', () async {
    var n = 0;
    stubLoader((_, _) async => page(batch('n${n++}-')));

    await loadPage(reset: true);
    await loadPage();
    await loadPage();

    verifyLoaderCalls(1, reset: true);
    verifyLoaderCalls(2, reset: false);
    verifyNever(
      () => groups.getMyGroups(
        pageNumber: any(named: 'pageNumber'),
        pageSize: any(named: 'pageSize'),
      ),
    );
    verifyNever(
      () => groups.getGroupPosts(
        groupId: any(named: 'groupId'),
        pageNumber: any(named: 'pageNumber'),
        pageSize: any(named: 'pageSize'),
      ),
    );
  });

  test('hasMore follows hasNextPage', () async {
    stubLoader((_, _) async => page(batch('a'), hasNextPage: false));

    await loadPage(reset: true);
    clearInteractions(groups);
    await loadPage();

    expect(bloc.hasMore, isFalse);
    verifyNoLoaderCall();
  });

  test('empty result stops paging', () async {
    final first = batch('a');
    stubLoader((_, reset) async => reset ? page(first) : page([]));

    await loadPage(reset: true);
    await loadPage();
    clearInteractions(groups);
    await loadPage();

    verifyNoLoaderCall();
    expect(bloc.hasMore, isFalse);
    expect(bloc.state, isA<PostLoadedState>());
    expect(
      shownPosts().map((p) => p.id).toSet(),
      first.map((p) => p.id).toSet(),
    );
  });

  test('filtered-out page keeps paging', () async {
    final first = batch('a');
    stubLoader((_, reset) async => page(first));

    await loadPage(reset: true);
    await loadPage();
    expect(shownPosts().length, first.length);
    clearInteractions(groups);
    await loadPage();

    verifyLoaderCalls(1, reset: false);
    expect(bloc.hasMore, isTrue);
  });

  test('empty incomplete first load shows the error', () async {
    stubLoader((_, _) async => page([], incomplete: true));

    await loadPage(reset: true);

    expect(bloc.state, isA<PostErrorState>());
    expect(
      (bloc.state as PostErrorState).message,
      'Unable to load community posts',
    );
  });

  test('merged list is newest first', () async {
    final first = batch('a', count: 2);
    final newer = buildPost(
      id: 'newer',
      authorId: 'a',
    ).copyWith(publishedAt: DateTime(2026, 3, 11, 8));
    stubLoader((_, reset) async => reset ? page(first) : page([newer]));

    await loadPage(reset: true);
    await loadPage();

    final shown = shownPosts();
    expect(shown.length, 3);
    expect(shown.first.id, 'newer');
    expect(
      shown.map((p) => p.id).toList(),
      PostRepository.sortRecentPosts([
        ...first,
        newer,
      ]).map((p) => p.id).toList(),
    );
  });

  for (final staleEmpty in [false, true]) {
    test('refresh mid-flight drops the older page '
        '(stale ${staleEmpty ? 'empty' : 'with posts'})', () async {
      final a = batch('A');
      final b = batch('B');
      final held = Completer<_Page>();
      var heldTaken = false;
      stubLoader((_, reset) {
        if (reset) return Future.value(page(b));
        if (!heldTaken) {
          heldTaken = true;
          return held.future;
        }
        return Future.value(page(batch('later')));
      });

      await loadPage(reset: true);
      bloc.add(const LoadCommunityPostsEvent(showLoading: false));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await loadPage(reset: true);
      held.complete(staleEmpty ? page([]) : page(a));
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final ids = shownPosts().map((p) => p.id).toSet();
      expect(ids, b.map((p) => p.id).toSet());
      expect(ids.any((id) => id.startsWith('A')), isFalse);
      expect(bloc.hasMore, isTrue);
      expect(bloc.isFetching, isFalse);

      clearInteractions(groups);
      await loadPage();
      verifyLoaderCalls(1, reset: false);
    });
  }

  test('resetPagination drops a community page still in flight', () async {
    final first = batch('A');
    final held = Completer<_Page>();
    stubLoader((_, reset) => reset ? Future.value(page(first)) : held.future);

    await loadPage(reset: true);
    bloc.add(const LoadCommunityPostsEvent(showLoading: false));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(bloc.isFetching, isTrue);

    // Tab switch while the page is in flight.
    bloc.resetPagination();
    held.complete(page(batch('stale'), hasNextPage: false));
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(
      shownPosts().map((p) => p.id).toSet(),
      first.map((p) => p.id).toSet(),
    );
    expect(bloc.hasMore, isTrue);
    expect(bloc.isFetching, isFalse);
    expect(bloc.currentPage, 1);

    // The page is already out of the repository buffer, so the next load
    // shows it instead of losing it.
    stubLoader((_, _) async => page(batch('B'), hasNextPage: false));
    await loadPage();

    final ids = shownPosts().map((p) => p.id).toSet();
    expect(ids, {
      ...first.map((p) => p.id),
      ...batch('stale').map((p) => p.id),
      ...batch('B').map((p) => p.id),
    });
  });

  test('a community reset clears a page held back by resetPagination', () async {
    final held = Completer<_Page>();
    stubLoader(
      (_, reset) => reset ? Future.value(page(batch('A'))) : held.future,
    );

    await loadPage(reset: true);
    bloc.add(const LoadCommunityPostsEvent(showLoading: false));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    bloc.resetPagination();
    held.complete(page(batch('stale')));
    await Future<void>.delayed(const Duration(milliseconds: 100));

    stubLoader((_, _) async => page(batch('N')));
    await loadPage(reset: true);
    await loadPage();

    final ids = shownPosts().map((p) => p.id).toSet();
    expect(ids.any((id) => id.startsWith('stale')), isFalse);
    expect(ids.any((id) => id.startsWith('N')), isTrue);
  });

  test('a refresh held back by resetPagination replaces the list on the next '
      'load', () async {
    final held = Completer<_Page>();
    stubLoader(
      (_, reset) =>
          reset ? Future.value(page(batch('A'))) : Future.value(page(batch('C'))),
    );
    await loadPage(reset: true);

    // Pull-to-refresh that stays in flight.
    stubLoader((_, reset) => reset ? held.future : Future.value(page(batch('C'))));
    bloc.add(const LoadCommunityPostsEvent(showLoading: false, reset: true));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    bloc.resetPagination();
    held.complete(page(batch('B')));
    await Future<void>.delayed(const Duration(milliseconds: 100));

    await loadPage();

    final ids = shownPosts().map((p) => p.id).toSet();
    expect(ids, {
      ...batch('B').map((p) => p.id),
      ...batch('C').map((p) => p.id),
    });
  });

  test('a refresh that throws after resetPagination replaces the list on the '
      'next load', () async {
    final held = Completer<_Page>();
    stubLoader((_, _) => Future.value(page(batch('A'))));
    await loadPage(reset: true);

    stubLoader((_, reset) => reset ? held.future : Future.value(page(batch('C'))));
    bloc.add(const LoadCommunityPostsEvent(showLoading: false, reset: true));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    bloc.resetPagination();
    held.completeError(Exception('getMyGroups failed'));
    await Future<void>.delayed(const Duration(milliseconds: 100));

    await loadPage();

    final ids = shownPosts().map((p) => p.id).toSet();
    expect(ids, batch('C').map((p) => p.id).toSet());
  });

  test('hashtag is ignored', () async {
    stubLoader((_, _) async => page(batch('a')));

    await loadPage(reset: true, hashtag: 'x');

    verifyLoaderCalls(1, reset: true);
  });
}
