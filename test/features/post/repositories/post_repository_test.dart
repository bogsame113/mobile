import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  setUpAll(() {
    registerFallbackValue(Options());
  });

  group('PostRepository.getConnectionPostsPaginated', () {
    test('requests the gateway-routed /v2/post/ path', () async {
      final apiClient = MockApiClient();
      when(
        () => apiClient.get(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (invocation) async => Response(
          requestOptions: RequestOptions(path: invocation.positionalArguments.first as String),
          statusCode: 200,
          data: <String, dynamic>{
            'items': <dynamic>[],
            'currentPage': 1,
            'pageSize': 10,
            'totalCount': 0,
            'totalPages': 1,
            'hasPreviousPage': false,
            'hasNextPage': false,
          },
        ),
      );

      await PostRepository(apiClient: apiClient).getConnectionPostsPaginated(1, 10);

      // The gateway only routes service-prefixed paths; /v2/posts/... has no
      // ingress rule and 404s in production.
      final requestedPath =
          verify(
            () => apiClient.get(
              captureAny(),
              queryParameters: any(named: 'queryParameters'),
              options: any(named: 'options'),
            ),
          ).captured.single;
      expect(requestedPath, '/v2/post/posts/connections');
    });
  });

  group('PostRepository page-1 cache after an edit or delete', () {
    late MockApiClient apiClient;
    late Map<String, String> serverPosts; // id -> content
    late PostRepository repository;

    // What the server returns for any feed page right now.
    Response<dynamic> serverPage() => Response(
      requestOptions: RequestOptions(path: '/post/posts'),
      statusCode: 200,
      data: <String, dynamic>{
        'items': [
          for (final entry in serverPosts.entries) _postJson(entry.key, entry.value),
        ],
        'currentPage': 1,
        'pageSize': 5,
        'totalCount': serverPosts.length,
        'totalPages': 1,
        'hasPreviousPage': false,
        'hasNextPage': false,
      },
    );

    setUp(() async {
      await PostRepository.clearCache();
      apiClient = MockApiClient();
      serverPosts = {'post-1': 'old text', 'post-2': 'other post'};
      repository = PostRepository(apiClient: apiClient);

      when(
        () => apiClient.get(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) async => serverPage());
      when(
        () => apiClient.patch(
          any(),
          data: any(named: 'data'),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((invocation) async {
        final path = invocation.positionalArguments.first as String;
        final id = path.split('/').last;
        final data = invocation.namedArguments[#data] as Map<String, dynamic>;
        serverPosts[id] = data['content'] as String;
        return Response(
          requestOptions: RequestOptions(path: path),
          statusCode: 200,
          data: _postJson(id, serverPosts[id]!),
        );
      });
      when(
        () => apiClient.delete(
          any(),
          data: any(named: 'data'),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((invocation) async {
        final path = invocation.positionalArguments.first as String;
        serverPosts.remove(path.split('/').last);
        return Response(requestOptions: RequestOptions(path: path), statusCode: 204);
      });
    });

    int getCalls() => verify(
      () => apiClient.get(
        any(),
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).callCount;

    String contentOf(PaginatedPostsResponse page, String id) =>
        page.items.singleWhere((post) => post.id == id).content;

    // Page sizes the screens actually load with: PostBloc for Recent and
    // Popular, HashtagPostsPage for hashtags.
    const feedPageSize = 5;
    const hashtagPageSize = 10;

    test('Recent shows the edited text on the next load, with one extra request', () async {
      final before = await repository.getPostsPaginated(1, feedPageSize);
      expect(contentOf(before, 'post-1'), 'old text');

      await repository.updatePost('post-1', title: 'Title', content: 'new text');
      final after = await repository.getPostsPaginated(1, feedPageSize);

      expect(contentOf(after, 'post-1'), 'new text');
      expect(getCalls(), 2);
    });

    test('Recent, Popular and hashtag pages drop a deleted post on the next load', () async {
      await repository.getPostsPaginated(1, feedPageSize);
      await repository.getPopularPostsPaginated(1, feedPageSize);
      await repository.getPostsByHashtagPaginated('news', pageSize: hashtagPageSize);

      await repository.deletePost('post-1');
      final recent = await repository.getPostsPaginated(1, feedPageSize);
      final popular = await repository.getPopularPostsPaginated(1, feedPageSize);
      final hashtag = await repository.getPostsByHashtagPaginated('news', pageSize: hashtagPageSize);

      expect(recent.items.map((post) => post.id), ['post-2']);
      expect(popular.items.map((post) => post.id), ['post-2']);
      expect(hashtag.items.map((post) => post.id), ['post-2']);
    });

    test('a session end drops the cached first pages, so the next account loads its own', () async {
      await repository.getPostsPaginated(1, feedPageSize);
      await repository.getPopularPostsPaginated(1, feedPageSize);

      // An expired session runs only this (ApiClient._clearSession).
      SessionCleanup.run();
      serverPosts = {'b-1': 'next account'};
      final recent = await repository.getPostsPaginated(1, feedPageSize);
      final popular = await repository.getPopularPostsPaginated(1, feedPageSize);

      expect(recent.items.map((post) => post.id), ['b-1']);
      expect(popular.items.map((post) => post.id), ['b-1']);
      // Two loads before, two after: nothing was answered from the cache.
      expect(getCalls(), 4);
    });

    test('Popular shows the edited text on the next load', () async {
      await repository.getPopularPostsPaginated(1, feedPageSize);

      await repository.updatePost('post-1', title: 'Title', content: 'new text');
      final after = await repository.getPopularPostsPaginated(1, feedPageSize);

      expect(contentOf(after, 'post-1'), 'new text');
    });

    test('a hashtag page shows the edited text on the next load', () async {
      await repository.getPostsByHashtagPaginated('news', pageSize: hashtagPageSize);

      await repository.updatePost('post-1', title: 'Title', content: 'new text');
      final after = await repository.getPostsByHashtagPaginated(
        'news',
        pageSize: hashtagPageSize,
      );

      expect(contentOf(after, 'post-1'), 'new text');
    });

    test('a feed load still in flight during an edit does not cache the old page', () async {
      final slowLoad = Completer<Response<dynamic>>();
      var calls = 0;
      when(
        () => apiClient.get(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) => ++calls == 1 ? slowLoad.future : Future.value(serverPage()));

      final pageBeforeEdit = serverPage();
      final inFlight = repository.getPostsPaginated(1, feedPageSize);
      await repository.updatePost('post-1', title: 'Title', content: 'new text');
      slowLoad.complete(pageBeforeEdit);
      await inFlight;
      final after = await repository.getPostsPaginated(1, feedPageSize);

      expect(contentOf(after, 'post-1'), 'new text');
    });

    test('a Popular load still in flight during an edit does not cache the old page', () async {
      final slowLoad = Completer<Response<dynamic>>();
      var calls = 0;
      when(
        () => apiClient.get(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) => ++calls == 1 ? slowLoad.future : Future.value(serverPage()));

      final pageBeforeEdit = serverPage();
      final inFlight = repository.getPopularPostsPaginated(1, feedPageSize);
      await repository.updatePost('post-1', title: 'Title', content: 'new text');
      slowLoad.complete(pageBeforeEdit);
      await inFlight;
      final after = await repository.getPopularPostsPaginated(1, feedPageSize);

      expect(contentOf(after, 'post-1'), 'new text');
    });

    test('a hashtag load still in flight during a delete does not cache the old page', () async {
      final slowLoad = Completer<Response<dynamic>>();
      var calls = 0;
      when(
        () => apiClient.get(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) => ++calls == 1 ? slowLoad.future : Future.value(serverPage()));

      final pageBeforeDelete = serverPage();
      final inFlight = repository.getPostsByHashtagPaginated('news', pageSize: hashtagPageSize);
      await repository.deletePost('post-1');
      slowLoad.complete(pageBeforeDelete);
      await inFlight;
      final after = await repository.getPostsByHashtagPaginated('news', pageSize: hashtagPageSize);

      expect(after.items.map((post) => post.id), ['post-2']);
    });

    // Dio's default validateStatus makes the real ApiClient throw on a 5xx.
    DioException serverError() => DioException(
      requestOptions: RequestOptions(path: '/post/posts/post-1'),
      type: DioExceptionType.badResponse,
      response: Response(requestOptions: RequestOptions(path: '/post/posts/post-1'), statusCode: 500),
    );

    test('a failed delete keeps the cached page', () async {
      await repository.getPostsPaginated(1, feedPageSize);
      when(
        () => apiClient.delete(
          any(),
          data: any(named: 'data'),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenThrow(serverError());

      await expectLater(repository.deletePost('post-1'), throwsA(anything));
      await repository.getPostsPaginated(1, feedPageSize);

      expect(getCalls(), 1);
    });

    test('a failed edit keeps the cached page', () async {
      await repository.getPostsPaginated(1, feedPageSize);
      when(
        () => apiClient.patch(
          any(),
          data: any(named: 'data'),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenThrow(serverError());

      await expectLater(
        repository.updatePost('post-1', title: 'Title', content: 'new text'),
        throwsA(isA<NetworkException>()),
      );
      await repository.getPostsPaginated(1, feedPageSize);

      expect(getCalls(), 1);
    });

    test('page 1 is still served from the cache when nothing changed', () async {
      await repository.getPostsPaginated(1, feedPageSize);
      await repository.getPostsPaginated(1, feedPageSize);

      expect(getCalls(), 1);
    });
  });

  group('PostRepository.sortPopularPosts', () {
    test('sorts popular posts by views first, then engagement fallbacks', () {
      final posts = [
        _buildPost(
          id: 'low-views',
          viewCount: 12,
          shareCount: 9,
          reactionCount: 30,
          commentsCount: 11,
        ),
        _buildPost(
          id: 'high-views-low-shares',
          viewCount: 120,
          shareCount: 1,
          reactionCount: 5,
          commentsCount: 2,
        ),
        _buildPost(
          id: 'high-views-high-shares',
          viewCount: 120,
          shareCount: 8,
          reactionCount: 4,
          commentsCount: 1,
        ),
      ];

      final sortedPosts = PostRepository.sortPopularPosts(posts);

      expect(sortedPosts.map((post) => post.id).toList(), [
        'high-views-high-shares',
        'high-views-low-shares',
        'low-views',
      ]);
    });
  });
}

Map<String, dynamic> _postJson(String id, String content) => {
  'id': id,
  'title': 'Title',
  'content': content,
  'publishedAt': '2026-03-10T08:00:00.000Z',
  'createdAt': '2026-03-10T08:00:00.000Z',
  'privacy': 'public',
  'author': {
    'id': 'author-1',
    'firstName': 'Dindo',
    'lastName': 'Reyes',
    'email': 'dindo@example.com',
    'profile': {
      'id': 'profile-1',
      'userName': 'dindo',
      'profilePic': '',
      'aboutMe': '',
      'gender': '',
      'birthdate': '1990-01-01T00:00:00.000Z',
    },
  },
};

Post _buildPost({
  required String id,
  required int viewCount,
  required int shareCount,
  required int reactionCount,
  required int commentsCount,
}) {
  return Post(
    id: id,
    title: 'Popular post',
    content: 'Sorting check',
    publishedAt: DateTime(2026, 3, 10, 8),
    totalPostReactions: reactionCount,
    like: 0,
    love: 0,
    funny: 0,
    sad: 0,
    commentsCount: commentsCount,
    tags: const [],
    images: const [],
    privacy: PostPrivacy.public,
    createdAt: DateTime(2026, 3, 10, 8),
    author: Author(
      id: 'author-1',
      firstName: 'Dindo',
      lastName: 'Reyes',
      email: 'dindo@example.com',
      profile: Profile(
        id: 'profile-1',
        userName: 'dindo',
        profilePic: '',
        aboutMe: '',
        gender: '',
        birthdate: DateTime(1990, 1, 1),
      ),
      educationalBackground: const [],
      contactInformation: const [],
      workplace: const [],
    ),
    reactionCount: reactionCount,
    shareCount: shareCount,
    viewCount: viewCount,
  );
}
