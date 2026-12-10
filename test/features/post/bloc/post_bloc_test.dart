import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_event.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';

class MockPostRepository extends Mock implements PostRepository {}

class MockGroupRepository extends Mock implements GroupRepository {}

void main() {
  late MockPostRepository repo;

  setUp(() {
    repo = MockPostRepository();
  });

  PostBloc buildBloc() => PostBloc(postRepository: repo);

  group('Recent community posts', () {
    late MockGroupRepository groups;
    setUp(() {
      groups = MockGroupRepository();
      when(() => repo.getPostsPaginated(any(), any(), hashtag: any(named: 'hashtag')))
          .thenAnswer((_) async => paginated(items: [buildPost(id: 'personal', authorId: 'a')], hasNextPage: false));
      when(() => groups.getRecentCommunityPosts(pageNumber: any(named: 'pageNumber'),
          pageSize: any(named: 'pageSize'), hashtag: any(named: 'hashtag'), reset: any(named: 'reset')))
          .thenAnswer((invocation) async => (
            posts: [buildPost(id: 'community-${invocation.namedArguments[#pageNumber]}', authorId: 'b')
              .copyWith(groupId: 'group')],
            hasNextPage: invocation.namedArguments[#pageNumber] == 1,
            incomplete: false,
          ));
    });
    blocTest<PostBloc, PostState>(
      'keeps available posts and retries an incomplete page without skipping it',
      build: () {
        var attempts = 0;
        when(() => groups.getRecentCommunityPosts(pageNumber: any(named: 'pageNumber'),
            pageSize: any(named: 'pageSize'), hashtag: any(named: 'hashtag'), reset: any(named: 'reset')))
            .thenAnswer((_) async {
              attempts++;
              return (posts: attempts == 1 ? <Post>[] : [buildPost(id: 'recovered', authorId: 'b')],
                hasNextPage: attempts == 1, incomplete: attempts == 1);
            });
        return PostBloc(postRepository: repo, groupRepository: groups);
      },
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        expect((bloc.state as PostLoadedState).posts.single.id, 'personal');
        expect(bloc.currentPage, 1);
        bloc.add(const LoadPostsEvent());
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        expect((bloc.state as PostLoadedState).posts.map((post) => post.id).toSet(), {'personal', 'recovered'});
        expect(bloc.currentPage, 2);
        expect(bloc.hasMore, isFalse);
        verify(() => groups.getRecentCommunityPosts(pageNumber: 1,
          pageSize: any(named: 'pageSize'), hashtag: any(named: 'hashtag'), reset: any(named: 'reset'))).called(2);
      },
    );
    blocTest<PostBloc, PostState>(
      'late newer community posts wait for refresh instead of breaking date order',
      build: () {
        when(() => groups.getRecentCommunityPosts(pageNumber: any(named: 'pageNumber'),
            pageSize: any(named: 'pageSize'), hashtag: any(named: 'hashtag'), reset: any(named: 'reset')))
            .thenAnswer((invocation) async {
              final page = invocation.namedArguments[#pageNumber] as int;
              return (posts: [buildPost(id: 'community-$page', authorId: 'b')
                .copyWith(publishedAt: DateTime(2026 + page, 1, 1))],
                hasNextPage: page == 1, incomplete: false);
            });
        return PostBloc(postRepository: repo, groupRepository: groups);
      },
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        expect((bloc.state as PostLoadedState).posts.map((post) => post.id), ['community-1', 'personal']);
        bloc.add(const LoadPostsEvent());
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        expect((bloc.state as PostLoadedState).posts.map((post) => post.id), ['community-1', 'personal']);
      },
    );
    blocTest<PostBloc, PostState>(
      'pagination appends only posts older than the displayed tail',
      build: () {
        when(() => repo.getPostsPaginated(any(), any(), hashtag: any(named: 'hashtag')))
            .thenAnswer((invocation) async {
              final page = invocation.positionalArguments.first as int;
              return paginated(items: [buildPost(id: 'personal-$page', authorId: 'a')
                .copyWith(publishedAt: DateTime(2026, 3, page == 1 ? 10 : 8))],
                hasNextPage: page == 1);
            });
        when(() => groups.getRecentCommunityPosts(pageNumber: any(named: 'pageNumber'),
            pageSize: any(named: 'pageSize'), hashtag: any(named: 'hashtag'), reset: any(named: 'reset')))
            .thenAnswer((invocation) async {
              final page = invocation.namedArguments[#pageNumber] as int;
              return (posts: [buildPost(id: 'community-$page', authorId: 'b')
                .copyWith(groupId: 'group', publishedAt: DateTime(2026, 3, page == 1 ? 12 : 11))],
                hasNextPage: page == 1, incomplete: false);
            });
        return PostBloc(postRepository: repo, groupRepository: groups);
      },
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const LoadPostsEvent());
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        expect((bloc.state as PostLoadedState).posts.map((post) => post.id),
          ['community-1', 'personal-1', 'personal-2']);
        expect(bloc.hasMore, isFalse);
      },
    );
    blocTest<PostBloc, PostState>(
      'refresh restores date order after late community pages without duplicates',
      build: () {
        when(
          () => groups.getRecentCommunityPosts(
            pageNumber: any(named: 'pageNumber'),
            pageSize: any(named: 'pageSize'),
            hashtag: any(named: 'hashtag'),
            reset: any(named: 'reset'),
          ),
        ).thenAnswer((invocation) async {
          final page = invocation.namedArguments[#pageNumber] as int;
          return (
            posts: [
              buildPost(
                id: 'community-$page',
                authorId: 'b',
              ).copyWith(groupId: 'group', publishedAt: DateTime(2026, 3, page == 1 ? 12 : 13)),
              buildPost(id: 'personal', authorId: 'a'),
            ],
            hasNextPage: page == 1,
            incomplete: false,
          );
        });
        return PostBloc(
          postRepository: repo,
          groupRepository: groups,
        );
      },
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const LoadPostsEvent());
        await bloc.stream.firstWhere((state) =>
          state is PostLoadedState && state.paginationRevision == 2);
        expect((bloc.state as PostLoadedState).posts.map((post) => post.id), [
          'community-1',
          'personal',
        ]);
        when(
          () => groups.getRecentCommunityPosts(
            pageNumber: any(named: 'pageNumber'),
            pageSize: any(named: 'pageSize'),
            hashtag: any(named: 'hashtag'),
            reset: any(named: 'reset'),
          ),
        ).thenAnswer(
          (_) async => (
            posts: [
              buildPost(
                id: 'community-2',
                authorId: 'b',
              ).copyWith(groupId: 'group', publishedAt: DateTime(2026, 3, 13)),
              buildPost(
                id: 'community-1',
                authorId: 'b',
              ).copyWith(groupId: 'group', publishedAt: DateTime(2026, 3, 12)),
            ],
            hasNextPage: false,
            incomplete: false,
          ),
        );
        bloc.add(const LoadPostsEvent(reset: true));
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        expect((bloc.state as PostLoadedState).posts.map((post) => post.id), [
          'community-2',
          'community-1',
          'personal',
        ]);
        verify(
          () => repo.getPostsPaginated(any(), any(), hashtag: any(named: 'hashtag')),
        ).called(3);
        verify(
          () => groups.getRecentCommunityPosts(
            pageNumber: any(named: 'pageNumber'),
            pageSize: any(named: 'pageSize'),
            hashtag: any(named: 'hashtag'),
            reset: any(named: 'reset'),
          ),
        ).called(3);
      },
    );
    blocTest<PostBloc, PostState>(
      'holds two-day-old community posts behind five-hour and twelve-hour posts',
      build: () {
        final now = DateTime(2026, 10, 21, 17);
        final ages = [5, 12, 24, 72];
        when(() => repo.getPostsPaginated(any(), any(),
          hashtag: any(named: 'hashtag'))).thenAnswer((invocation) async {
          final page = invocation.positionalArguments.first as int;
          return paginated(
            items: [buildPost(id: 'personal-$page', authorId: 'a').copyWith(
              publishedAt: now.subtract(Duration(hours: ages[page - 1])))],
            hasNextPage: page < ages.length,
          );
        });
        when(() => groups.getRecentCommunityPosts(
          pageNumber: any(named: 'pageNumber'), pageSize: any(named: 'pageSize'),
          hashtag: any(named: 'hashtag'), reset: any(named: 'reset'),
        )).thenAnswer((invocation) async => (
          posts: invocation.namedArguments[#pageNumber] == 1
            ? [buildPost(id: 'community-old', authorId: 'b').copyWith(
                groupId: 'group', publishedAt: now.subtract(const Duration(days: 2)))]
            : <Post>[],
          hasNextPage: false,
          incomplete: false,
        ));
        return PostBloc(postRepository: repo, groupRepository: groups);
      },
      act: (bloc) async {
        for (var page = 1; page <= 4; page++) {
          bloc.add(LoadPostsEvent(reset: page == 1));
          await bloc.stream.firstWhere((state) => state is PostLoadedState &&
            state.posts.any((post) => post.id == 'personal-$page'));
          final posts = (bloc.state as PostLoadedState).posts;
          if (page < 4) {
            expect(posts.any((post) => post.id == 'community-old'), isFalse);
          }
          for (var index = 1; index < posts.length; index++) {
            expect(PostRepository.compareRecentPosts(posts[index - 1], posts[index]),
              lessThanOrEqualTo(0));
          }
        }
      },
      verify: (bloc) {
        expect((bloc.state as PostLoadedState).posts.map((post) => post.id),
          ['personal-1', 'personal-2', 'personal-3', 'community-old', 'personal-4']);
        expect(bloc.hasMore, isFalse);
        verify(() => repo.getPostsPaginated(any(), any(),
          hashtag: any(named: 'hashtag'))).called(4);
        verify(() => groups.getRecentCommunityPosts(
          pageNumber: any(named: 'pageNumber'), pageSize: any(named: 'pageSize'),
          hashtag: any(named: 'hashtag'), reset: any(named: 'reset'),
        )).called(4);
      },
    );
    blocTest<PostBloc, PostState>(
      'refresh discards withheld community posts from the previous feed',
      build: () {
        when(() => repo.getPostsPaginated(any(), any(),
          hashtag: any(named: 'hashtag'))).thenAnswer((_) async => paginated(
            items: [buildPost(id: 'personal', authorId: 'a')], hasNextPage: true));
        when(() => groups.getRecentCommunityPosts(
          pageNumber: any(named: 'pageNumber'), pageSize: any(named: 'pageSize'),
          hashtag: any(named: 'hashtag'), reset: any(named: 'reset'),
        )).thenAnswer((_) async => (
          posts: [buildPost(id: 'withheld', authorId: 'b').copyWith(
            groupId: 'group', publishedAt: DateTime(2020))],
          hasNextPage: false, incomplete: false,
        ));
        return PostBloc(postRepository: repo, groupRepository: groups);
      },
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        expect((bloc.state as PostLoadedState).posts.single.id, 'personal');
        when(() => repo.getPostsPaginated(any(), any(),
          hashtag: any(named: 'hashtag'))).thenAnswer((_) async => paginated(
            items: [buildPost(id: 'refreshed', authorId: 'a')], hasNextPage: false));
        when(() => groups.getRecentCommunityPosts(
          pageNumber: any(named: 'pageNumber'), pageSize: any(named: 'pageSize'),
          hashtag: any(named: 'hashtag'), reset: any(named: 'reset'),
        )).thenAnswer((_) async => (posts: <Post>[], hasNextPage: false, incomplete: false));
        bloc.add(const LoadPostsEvent(reset: true));
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) => expect((bloc.state as PostLoadedState).posts.single.id, 'refreshed'),
    );
    blocTest<PostBloc, PostState>(
      'an empty regular page with more pages holds old community posts and can continue',
      build: () {
        when(() => repo.getPostsPaginated(any(), any(),
          hashtag: any(named: 'hashtag'))).thenAnswer((invocation) async => paginated(
            items: invocation.positionalArguments.first == 1 ? <Post>[] :
              [buildPost(id: 'personal', authorId: 'a')],
            hasNextPage: invocation.positionalArguments.first == 1));
        when(() => groups.getRecentCommunityPosts(
          pageNumber: any(named: 'pageNumber'), pageSize: any(named: 'pageSize'),
          hashtag: any(named: 'hashtag'), reset: any(named: 'reset'),
        )).thenAnswer((_) async => (
          posts: [buildPost(id: 'old', authorId: 'b').copyWith(
            groupId: 'group', publishedAt: DateTime(2020))],
          hasNextPage: false, incomplete: false,
        ));
        return PostBloc(postRepository: repo, groupRepository: groups);
      },
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        expect((bloc.state as PostLoadedState).posts, isEmpty);
        expect(bloc.hasMore, isTrue);
        bloc.add(const LoadPostsEvent());
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        expect((bloc.state as PostLoadedState).posts.map((post) => post.id),
          ['personal', 'old']);
        expect(bloc.hasMore, isFalse);
      },
    );
    blocTest<PostBloc, PostState>(
      'refresh ignores a stale community response and its buffered posts',
      build: () {
        var regularCalls = 0;
        var communityCalls = 0;
        final stale = Completer<({List<Post> posts, bool hasNextPage, bool incomplete})>();
        when(() => repo.getPostsPaginated(any(), any(),
          hashtag: any(named: 'hashtag'))).thenAnswer((_) async {
            regularCalls++;
            return paginated(items: [buildPost(
              id: regularCalls == 3 ? 'fresh' : 'personal', authorId: 'a')],
              hasNextPage: regularCalls < 3);
          });
        when(() => groups.getRecentCommunityPosts(
          pageNumber: any(named: 'pageNumber'), pageSize: any(named: 'pageSize'),
          hashtag: any(named: 'hashtag'), reset: any(named: 'reset'),
        )).thenAnswer((_) async {
          communityCalls++;
          if (communityCalls == 2) return stale.future;
          if (communityCalls == 3) {
            scheduleMicrotask(() => stale.complete((
              posts: [buildPost(id: 'stale', authorId: 'b')],
              hasNextPage: true, incomplete: false,
            )));
          }
          return (posts: <Post>[], hasNextPage: false, incomplete: false);
        });
        return PostBloc(postRepository: repo, groupRepository: groups);
      },
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const LoadPostsEvent());
        await Future<void>.delayed(const Duration(milliseconds: 20));
        bloc.add(const LoadPostsEvent(reset: true));
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        expect((bloc.state as PostLoadedState).posts.single.id, 'fresh');
        expect(bloc.currentPage, 2);
        expect(bloc.hasMore, isFalse);
        expect(bloc.isFetching, isFalse);
      },
    );
    blocTest<PostBloc, PostState>(
      'includes community posts and continues after the personal feed ends',
      build: () => PostBloc(postRepository: repo, groupRepository: groups),
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        expect(bloc.hasMore, isTrue);
        bloc.add(const LoadPostsEvent());
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        expect((bloc.state as PostLoadedState).posts.map((post) => post.id).toSet(),
          {'personal', 'community-1', 'community-2'});
        expect(bloc.hasMore, isFalse);
      },
    );
  });

  group('Cross-tab request ordering', () {
    late Completer<PaginatedPostsResponse> recentResponse;

    blocTest<PostBloc, PostState>(
      'a stale Recent response cannot overwrite a newer Popular response',
      setUp: () {
        recentResponse = Completer<PaginatedPostsResponse>();
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) => recentResponse.future);
        when(() => repo.getPopularPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [
                    buildPost(id: 'popular', authorId: 'popular-author'),
                  ],
                  hasNextPage: false,
                ));

        addTearDown(() {
          if (!recentResponse.isCompleted) {
            recentResponse.complete(paginated(
              items: [buildPost(id: 'recent', authorId: 'recent-author')],
              hasNextPage: false,
            ));
          }
        });
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true, showLoading: true));
        await Future<void>.delayed(Duration.zero);
        bloc.resetPagination();
        bloc.add(const LoadPopularPostsEvent(reset: true, showLoading: true));
        await Future<void>.delayed(const Duration(milliseconds: 10));
        recentResponse.complete(paginated(
          items: [buildPost(id: 'recent', authorId: 'recent-author')],
          hasNextPage: false,
        ));
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        final state = bloc.state as PostLoadedState;
        expect(state.posts.map((post) => post.id), ['popular']);
      },
    );
  });

  group('Popular paging', () {
    blocTest<PostBloc, PostState>(
      'the next page goes after the posts already shown, even with more views',
      setUp: () {
        when(() => repo.getPopularPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((invocation) async {
          final firstPage = invocation.positionalArguments[0] == 1;
          return paginated(
            items: firstPage
                ? [
                    buildPost(id: 'first', authorId: 'a').copyWith(viewCount: 50),
                    buildPost(id: 'second', authorId: 'a').copyWith(viewCount: 40),
                  ]
                : [
                    buildPost(id: 'later', authorId: 'a').copyWith(viewCount: 900),
                  ],
            hasNextPage: firstPage,
          );
        });
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const LoadPopularPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const LoadPopularPostsEvent(reset: false, showLoading: false));
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        final state = bloc.state as PostLoadedState;
        // 'later' has the most views but must not slide in above the posts
        // the user is already looking at.
        expect(state.posts.map((post) => post.id), ['first', 'second', 'later']);
      },
    );
  });

  group('Popular stale loads', () {
    // Each Popular request is held on its own Completer, so a test can finish
    // the loads in any order.
    late List<Completer<PaginatedPostsResponse>> popularCalls;
    late MockGroupRepository groups;

    List<Post> postsWith(List<String> ids) =>
        [for (final id in ids) buildPost(id: id, authorId: 'author-$id')];
    void finishPopular(int call, List<String> ids, {bool hasNextPage = false}) =>
        popularCalls[call].complete(
            paginated(items: postsWith(ids), hasNextPage: hasNextPage));
    List<String> shownIds(PostBloc bloc) =>
        (bloc.state as PostLoadedState).posts.map((post) => post.id).toList();
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 10));

    setUp(() {
      popularCalls = [];
      groups = MockGroupRepository();
      when(() => repo.getPopularPostsPaginated(any(), any(),
              hashtag: any(named: 'hashtag')))
          .thenAnswer((_) {
        final call = Completer<PaginatedPostsResponse>();
        popularCalls.add(call);
        return call.future;
      });
      when(() => repo.getPostsPaginated(any(), any(),
              hashtag: any(named: 'hashtag')))
          .thenAnswer((_) async =>
              paginated(items: postsWith(['recent']), hasNextPage: false));
      when(() => groups.getMyCommunityPosts(
              pageSize: any(named: 'pageSize'), reset: any(named: 'reset')))
          .thenAnswer((_) async => (
                posts: postsWith(['community']),
                hasNextPage: false,
                incomplete: false,
              ));
    });

    test('a Popular reset that finishes last cannot replace a newer reset',
        () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const LoadPopularPostsEvent(reset: true));
      await settle();
      bloc.add(const LoadPopularPostsEvent(reset: true, hashtag: 'foo'));
      await settle();
      finishPopular(1, ['new'], hasNextPage: true);
      await settle();
      finishPopular(0, ['old']);
      await settle();

      expect(shownIds(bloc), ['new']);
      expect(bloc.currentPage, 2);
      expect(bloc.hasMore, isTrue);
      expect(bloc.isFetching, isFalse);
    });

    test('a Popular load still running after a switch to Recent does not land on Recent',
        () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const LoadPopularPostsEvent(reset: true, showLoading: true));
      await settle();
      bloc.resetPagination();
      bloc.add(const LoadPostsEvent(reset: true));
      await settle();
      expect(shownIds(bloc), ['recent']);
      finishPopular(0, ['popular']);
      await settle();

      expect(shownIds(bloc), ['recent']);
    });

    test('a Popular load still running after a switch to Community does not land on Community',
        () async {
      final bloc = PostBloc(postRepository: repo, groupRepository: groups);
      addTearDown(bloc.close);

      bloc.add(const LoadPopularPostsEvent(reset: true, showLoading: true));
      await settle();
      bloc.resetPagination();
      bloc.add(const LoadCommunityPostsEvent(reset: true));
      await settle();
      expect(shownIds(bloc), ['community']);
      finishPopular(0, ['popular']);
      await settle();

      expect(shownIds(bloc), ['community']);
    });

    test('a Popular next page still running after a switch to Recent does not append to Recent',
        () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const LoadPopularPostsEvent(reset: true));
      await settle();
      finishPopular(0, ['p1'], hasNextPage: true);
      await settle();
      bloc.add(const LoadPopularPostsEvent());
      await settle();
      bloc.resetPagination();
      bloc.add(const LoadPostsEvent(reset: true));
      await settle();
      finishPopular(1, ['p2'], hasNextPage: true);
      await settle();

      expect(shownIds(bloc), ['recent']);
      expect(bloc.currentPage, 2);
      expect(bloc.hasMore, isFalse);
    });

    test('an error from a superseded Popular load is ignored', () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const LoadPopularPostsEvent(reset: true));
      await settle();
      bloc.add(const LoadPopularPostsEvent(reset: true));
      await settle();
      finishPopular(1, ['new']);
      await settle();
      popularCalls[0].completeError(Exception('boom'));
      await settle();

      expect(bloc.state, isA<PostLoadedState>());
      expect(shownIds(bloc), ['new']);
    });

    test('a superseded Popular load does not clear isFetching for the newer one',
        () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);
      final seen = <PostState>[];
      final subscription = bloc.stream.listen(seen.add);
      addTearDown(subscription.cancel);

      bloc.add(const LoadPopularPostsEvent(reset: true));
      await settle();
      bloc.add(const LoadPopularPostsEvent(reset: true));
      await settle();
      finishPopular(0, ['old']);
      await settle();
      expect(bloc.isFetching, isTrue);

      finishPopular(1, ['new']);
      await settle();

      expect(shownIds(bloc), ['new']);
      expect(bloc.isFetching, isFalse);
      expect(
        seen.whereType<PostLoadedState>().expand((s) => s.posts).map((p) => p.id),
        isNot(contains('old')),
      );
    });

    test('pull-to-refresh drops a Popular next page that was still loading',
        () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const LoadPopularPostsEvent(reset: true));
      await settle();
      finishPopular(0, ['p1'], hasNextPage: true);
      await settle();
      bloc.add(const LoadPopularPostsEvent());
      await settle();
      bloc.add(const LoadPopularPostsEvent(reset: true));
      await settle();
      finishPopular(2, ['fresh'], hasNextPage: true);
      await settle();
      finishPopular(1, ['p2']);
      await settle();

      expect(shownIds(bloc), ['fresh']);
    });
  });

  group('Post deletion', () {
    blocTest<PostBloc, PostState>(
      'keeps the successfully deleted post out of the visible list',
      setUp: () {
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [
                    buildPost(id: 'delete-me', authorId: 'author-1'),
                    buildPost(id: 'keep-me', authorId: 'author-1'),
                  ],
                  hasNextPage: false,
                ));
        when(() => repo.deletePost('delete-me')).thenAnswer((_) async {});
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const DeletePostEvent(postId: 'delete-me'));
      },
      skip: 2,
      expect: () => [
        isA<PostDeletedState>()
            .having(
              (state) => state.posts.map((post) => post.id),
              'visible post ids after delete success',
              ['keep-me'],
            )
            .having(
              (state) => state.deletedPostId,
              'deleted post id',
              'delete-me',
            ),
      ],
    );

    blocTest<PostBloc, PostState>(
      'restores the visible list when deletion fails',
      setUp: () {
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [
                    buildPost(id: 'delete-me', authorId: 'author-1'),
                    buildPost(id: 'keep-me', authorId: 'author-1'),
                  ],
                  hasNextPage: false,
                ));
        when(() => repo.deletePost('delete-me'))
            .thenThrow(Exception('Delete failed'));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const DeletePostEvent(postId: 'delete-me'));
      },
      skip: 2,
      expect: () => [
        isA<PostDeleteErrorState>()
            .having(
              (state) => state.posts.map((post) => post.id),
              'restored post ids',
              ['delete-me', 'keep-me'],
            )
            .having(
              (state) => state.message,
              'delete error',
              'Delete failed',
            ),
      ],
    );

    blocTest<PostBloc, PostState>(
      'overlapping successful deletes compose from the latest visible list',
      setUp: () {
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [
                    buildPost(id: 'post-a', authorId: 'author-1'),
                    buildPost(id: 'post-b', authorId: 'author-1'),
                  ],
                  hasNextPage: false,
                ));
      },
      build: buildBloc,
      act: (bloc) async {
        final deleteA = Completer<void>();
        final deleteB = Completer<void>();
        when(() => repo.deletePost('post-a')).thenAnswer((_) => deleteA.future);
        when(() => repo.deletePost('post-b')).thenAnswer((_) => deleteB.future);

        bloc.add(const LoadPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const DeletePostEvent(postId: 'post-a'));
        bloc.add(const DeletePostEvent(postId: 'post-b'));
        await Future<void>.delayed(Duration.zero);
        deleteB.complete();
        await Future<void>.delayed(Duration.zero);
        deleteA.complete();
      },
      skip: 2,
      expect: () => [
        isA<PostDeletedState>().having(
          (state) => state.posts.map((post) => post.id),
          'posts after B succeeds first',
          ['post-a'],
        ),
        isA<PostDeletedState>().having(
          (state) => state.posts.map((post) => post.id),
          'posts after A succeeds second',
          isEmpty,
        ),
      ],
    );

    blocTest<PostBloc, PostState>(
      'a delete made outside the bloc leaves the visible list without a repository call',
      setUp: () {
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [
                    buildPost(id: 'gone', authorId: 'author-1'),
                    buildPost(id: 'keep-me', authorId: 'author-1'),
                  ],
                  hasNextPage: false,
                ));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const PostDeletedExternallyEvent(postId: 'gone'));
      },
      skip: 2,
      expect: () => [
        isA<PostDeletedState>()
            .having(
              (state) => state.posts.map((post) => post.id),
              'visible post ids after the external delete',
              ['keep-me'],
            )
            .having(
              (state) => state.deletedPostId,
              'deleted post id',
              'gone',
            ),
      ],
      verify: (_) => verifyNever(() => repo.deletePost(any())),
    );

    blocTest<PostBloc, PostState>(
      'a post deleted outside the bloc stays out of the next load',
      setUp: () {
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [
                    buildPost(id: 'gone', authorId: 'author-1'),
                    buildPost(id: 'keep-me', authorId: 'author-1'),
                  ],
                  hasNextPage: false,
                ));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const PostDeletedExternallyEvent(postId: 'gone'));
        await bloc.stream.firstWhere((state) => state is PostDeletedState);
        bloc.add(const LoadPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere(
          (state) => state is PostLoadedState && state is! PostDeletedState,
        );
      },
      verify: (bloc) => expect(
        (bloc.state as PostLoadedState).posts.map((post) => post.id),
        ['keep-me'],
        reason: 'the server still returns the post; the bloc filters it',
      ),
    );

    blocTest<PostBloc, PostState>(
      'a delete made outside the bloc before any load emits nothing and still filters the load',
      setUp: () {
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async => paginated(
                  items: [
                    buildPost(id: 'gone', authorId: 'author-1'),
                    buildPost(id: 'keep-me', authorId: 'author-1'),
                  ],
                  hasNextPage: false,
                ));
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const PostDeletedExternallyEvent(postId: 'gone'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const LoadPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
      },
      expect: () => isNot(contains(isA<PostDeletedState>())),
      verify: (bloc) => expect(
        (bloc.state as PostLoadedState).posts.map((post) => post.id),
        ['keep-me'],
      ),
    );

    blocTest<PostBloc, PostState>(
      'a delete made outside the bloc drops the post from the cached posts of a network error',
      setUp: () {
        var calls = 0;
        when(() => repo.getPostsPaginated(any(), any(),
                hashtag: any(named: 'hashtag')))
            .thenAnswer((_) async {
          if (++calls > 1) {
            throw NetworkException(
              'offline',
              'getPostsPaginated',
              DioException(requestOptions: RequestOptions(path: '/posts')),
            );
          }
          return paginated(
            items: [
              buildPost(id: 'gone', authorId: 'author-1'),
              buildPost(id: 'keep-me', authorId: 'author-1'),
            ],
            hasNextPage: true,
          );
        });
      },
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true, showLoading: false));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const LoadPostsEvent(showLoading: false));
        await bloc.stream.firstWhere((state) => state is PostNetworkErrorState);
        bloc.add(const PostDeletedExternallyEvent(postId: 'gone'));
      },
      skip: 3,
      expect: () => [
        isA<PostNetworkErrorState>().having(
          (state) => state.cachedPosts.map((post) => post.id),
          'cached post ids after the external delete',
          ['keep-me'],
        ),
      ],
      verify: (_) => verifyNever(() => repo.deletePost(any())),
    );
  });

  group('Editing a just-created post', () {
    // post-service's edit response: every field the edit can change, and no
    // author level, which Author.fromJson reads as level 6.
    Post editResponse(String id, String content) => buildPost(id: id, authorId: 'a')
        .copyWith(content: content, images: ['new-image'], privacy: PostPrivacy.connectionsOnly, tags: ['news'])
        .withAuthorUserLevel(6);

    setUp(() {
      // The edited post sits beyond page 1 (or outside a feed like
      // Connections), so a reload can only show it from the bloc's memory.
      when(() => repo.getPostsPaginated(any(), any(), hashtag: any(named: 'hashtag')))
          .thenAnswer((_) async => paginated(items: [buildPost(id: 'other', authorId: 'b')], hasNextPage: true));
      when(() => repo.updatePost(any(), title: any(named: 'title'), content: any(named: 'content'),
              tags: any(named: 'tags'), privacy: any(named: 'privacy'), imageUrls: any(named: 'imageUrls'),
              mentionedUserIds: any(named: 'mentionedUserIds')))
          .thenAnswer((invocation) async => editResponse(
              invocation.positionalArguments.first as String, invocation.namedArguments[#content] as String));
      when(() => repo.getUserProfileData())
          .thenAnswer((_) async => {'profilePicture': '', 'fullName': 'Me'});
    });

    // Level 0 is a minor, who shows no level border.
    for (final (insertedLevel, expectedLevel) in [(3, 3), (0, null)]) {
      blocTest<PostBloc, PostState>(
        'a reload shows the edited post with the author level ($insertedLevel)',
        build: buildBloc,
        act: (bloc) async {
          bloc.add(const LoadPostsEvent(reset: true));
          await bloc.stream.firstWhere((state) => state is PostLoadedState);
          bloc.add(InsertCreatedPostEvent(
            post: buildPost(id: 'mine', authorId: 'a').copyWith(content: 'old text'),
            authorUserLevel: insertedLevel,
          ));
          await bloc.stream.firstWhere((state) => state is PostLoadedState);
          // EditPostPage loads the profile on open, so the edit runs with no
          // posts in the bloc's state.
          bloc.add(const LoadUserProfileEvent());
          await bloc.stream.firstWhere((state) => state is PostUserProfileLoadedState);
          bloc.add(const UpdatePostEvent(postId: 'mine', title: 'Post mine', content: 'new text'));
          await bloc.stream.firstWhere((state) => state is PostUpdatedState);
          bloc.add(const LoadPostsEvent(reset: true));
        },
        wait: const Duration(milliseconds: 50),
        verify: (bloc) {
          final mine = (bloc.state as PostLoadedState).posts.singleWhere((post) => post.id == 'mine');
          // Every edited field, with the level from when the post was created.
          expect(mine, editResponse('mine', 'new text').withAuthorUserLevel(insertedLevel));
          expect(mine.author.userLevel, expectedLevel);
        },
      );
    }

    blocTest<PostBloc, PostState>(
      'editing an older post does not pin it into the reload',
      build: buildBloc,
      act: (bloc) async {
        bloc.add(const LoadPostsEvent(reset: true));
        await bloc.stream.firstWhere((state) => state is PostLoadedState);
        bloc.add(const UpdatePostEvent(postId: 'older', title: 'Post older', content: 'new text'));
        await bloc.stream.firstWhere((state) => state is PostUpdatedState);
        bloc.add(const LoadPostsEvent(reset: true));
      },
      wait: const Duration(milliseconds: 50),
      verify: (bloc) {
        expect((bloc.state as PostLoadedState).posts.map((post) => post.id), ['other']);
      },
    );
  });
  group('Recent hashtag filter and new posts', () {
    late PostBloc bloc;

    setUp(() {
      when(() => repo.getPostsPaginated(any(), any(), hashtag: any(named: 'hashtag')))
          .thenAnswer((_) async => paginated(items: [], hasNextPage: false));
      bloc = buildBloc();
    });

    tearDown(() => bloc.close());

    Future<void> load({String? hashtag}) async {
      bloc.add(LoadPostsEvent(reset: true, hashtag: hashtag));
      await bloc.stream.firstWhere((state) => state is PostLoadedState);
    }

    Future<void> insert(Post post) async {
      bloc.add(InsertCreatedPostEvent(post: post));
      await Future<void>.delayed(Duration.zero);
    }

    List<String> shownIds() =>
        (bloc.state as PostLoadedState).posts.map((post) => post.id).toList();

    Post post(String id, {String content = 'untagged', List<String> tags = const []}) =>
        buildPost(id: id, authorId: 'me').copyWith(content: content, tags: tags);

    test('reload under a hashtag leaves out a remembered post without it', () async {
      await insert(post('p1'));
      await load(hashtag: 'foo');
      expect(shownIds(), isNot(contains('p1')));
    });

    test('reload under a hashtag keeps a remembered post whose text has it', () async {
      await insert(post('p1', content: 'hello #Foo'));
      await load(hashtag: 'foo');
      expect(shownIds(), ['p1']);
    });

    test('reload keeps a remembered post whose tags have it, filter given with #', () async {
      await insert(post('p1', content: 'hello', tags: ['#foo']));
      await load(hashtag: '#foo');
      expect(shownIds(), ['p1']);
    });

    test('reload with no hashtag merges every remembered post', () async {
      await insert(post('p1'));
      await insert(post('p2'));
      await load();
      expect(shownIds(), containsAll(['p1', 'p2']));
    });

    test('finished upload under a hashtag is not shown without it, and returns once the filter is cleared', () async {
      await load(hashtag: 'foo');
      await insert(post('p1'));
      expect(shownIds(), isNot(contains('p1')));
      await load();
      expect(shownIds(), contains('p1'));
    });

    test('finished upload under a hashtag is shown when it has it', () async {
      await load(hashtag: 'foo');
      await insert(post('p1', content: '#foo'));
      expect(shownIds().first, 'p1');
    });

    test('finished upload with no filter is shown', () async {
      await load();
      await insert(post('p1'));
      expect(shownIds().first, 'p1');
    });

    test('group post under a hashtag uses the exact community rule', () async {
      await load(hashtag: 'fun');
      await insert(post('g1', content: '#funny').copyWith(groupId: 'group'));
      expect(shownIds(), isNot(contains('g1')));
      await insert(post('g2', content: '#fun').copyWith(groupId: 'group'));
      expect(shownIds().first, 'g2');
    });

    test('invalid hashtag filter shows no new post', () async {
      // post-service answers 400 for a hashtag it rejects, so the load fails.
      when(() => repo.getPostsPaginated(any(), any(), hashtag: 'café')).thenThrow(NetworkException(
        'invalid hashtag',
        'getPostsPaginated',
        DioException(requestOptions: RequestOptions(path: '/posts')),
      ));
      bloc.add(const LoadPostsEvent(reset: true, hashtag: 'café'));
      await bloc.stream.firstWhere((state) => state is PostNetworkErrorState);
      await insert(post('p1', content: '#café'));
      expect(bloc.state, isA<PostNetworkErrorState>());
    });

    test('loading the next page does not change the filter', () async {
      when(() => repo.getPostsPaginated(any(), any(), hashtag: any(named: 'hashtag')))
          .thenAnswer((_) async => paginated(items: [], hasNextPage: true));
      await load(hashtag: 'foo');
      bloc.add(const LoadPostsEvent());
      await bloc.stream.firstWhere((state) => state is PostLoadedState);
      await insert(post('p1'));
      expect(shownIds(), isNot(contains('p1')));
    });

    test('a regular post matching only part of a longer hashtag follows the server', () async {
      await insert(post('p1', content: '#funny'));
      await load(hashtag: 'fun');
      expect(shownIds(), ['p1']);
      await insert(post('p2', content: '#funny'));
      expect(shownIds().first, 'p2');
    });

    test('finished upload with the hashtag only in its tags is shown under a mixed-case filter', () async {
      await load(hashtag: '#Foo');
      await insert(post('p1', content: 'hello', tags: ['#foo']));
      expect(shownIds().first, 'p1');
    });

    test('edited remembered post is merged under its new hashtag', () async {
      when(() => repo.updatePost(any(), title: any(named: 'title'), content: any(named: 'content'),
              tags: any(named: 'tags'), privacy: any(named: 'privacy'), imageUrls: any(named: 'imageUrls'),
              mentionedUserIds: any(named: 'mentionedUserIds')))
          .thenAnswer((invocation) async => post(invocation.positionalArguments.first as String,
              content: invocation.namedArguments[#content] as String));
      await insert(post('p1'));
      bloc.add(const UpdatePostEvent(postId: 'p1', title: 'Post p1', content: 'now #foo'));
      await bloc.stream.firstWhere((state) => state is PostUpdatedState);
      await load(hashtag: 'foo');
      expect(shownIds(), ['p1']);
    });
  });
}

// ---- Builders ----

PaginatedPostsResponse paginated({
  required List<Post> items,
  required bool hasNextPage,
  int currentPage = 1,
}) {
  return PaginatedPostsResponse(
    items: items,
    currentPage: currentPage,
    pageSize: items.length,
    totalCount: items.length,
    totalPages: hasNextPage ? currentPage + 1 : currentPage,
    hasPreviousPage: currentPage > 1,
    hasNextPage: hasNextPage,
  );
}

Post buildPost({required String id, required String authorId}) {
  return Post(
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
      id: authorId,
      firstName: 'First',
      lastName: 'Last',
      email: '$authorId@example.com',
      profile: Profile(
        id: 'profile-$authorId',
        userName: authorId,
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
}
