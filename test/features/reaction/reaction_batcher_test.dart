import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_batcher.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';

class _ApiClient extends Mock implements ApiClient {}

Response<dynamic> _ok(dynamic data) => Response<dynamic>(
  requestOptions: RequestOptions(path: '/'),
  statusCode: 200,
  data: data,
);

void main() {
  group('ReactionLookupBatcher', () {
    test('lookups made together are one bulk request', () async {
      var bulkCalls = 0;
      var singleCalls = 0;
      final batcher = ReactionLookupBatcher<String>(
        bulk: (api, refs) async {
          bulkCalls++;
          return {for (final ref in refs) ref.key: 'bulk-${ref.contentId}'};
        },
        single: (api, ref) async {
          singleCalls++;
          return 'single-${ref.contentId}';
        },
      );
      final api = _ApiClient();

      final results = await Future.wait([
        for (var i = 0; i < 30; i++)
          batcher.load(api, ReactionContentRef('post', 'p$i')),
      ]);

      expect(bulkCalls, 1);
      expect(singleCalls, 0);
      expect(results.first, 'bulk-p0');
      expect(results.last, 'bulk-p29');
    });

    test('the same item asked twice is sent once', () async {
      var asked = <String>[];
      final batcher = ReactionLookupBatcher<String>(
        bulk: (api, refs) async {
          asked = [for (final ref in refs) ref.contentId];
          return {for (final ref in refs) ref.key: 'x'};
        },
        single: (api, ref) async => 'single',
      );
      final api = _ApiClient();

      await Future.wait([
        batcher.load(api, const ReactionContentRef('post', 'a')),
        batcher.load(api, const ReactionContentRef('post', 'a')),
      ]);

      expect(asked, ['a']);
    });

    test('a full batch is sent without waiting', () async {
      final sizes = <int>[];
      final batcher = ReactionLookupBatcher<String>(
        maxBatch: 10,
        window: const Duration(seconds: 30),
        bulk: (api, refs) async {
          sizes.add(refs.length);
          return {for (final ref in refs) ref.key: 'x'};
        },
        single: (api, ref) async => 'single',
      );
      final api = _ApiClient();

      await Future.wait([
        for (var i = 0; i < 10; i++)
          batcher.load(api, ReactionContentRef('post', 'p$i')),
      ]);

      expect(sizes, [10]);
    });

    test(
      'a failed bulk request falls back once and is not tried again',
      () async {
        var bulkCalls = 0;
        var singleCalls = 0;
        final batcher = ReactionLookupBatcher<String>(
          bulk: (api, refs) async {
            bulkCalls++;
            throw Exception('404');
          },
          single: (api, ref) async {
            singleCalls++;
            return 'single-${ref.contentId}';
          },
        );
        final api = _ApiClient();

        final first = await Future.wait([
          batcher.load(api, const ReactionContentRef('post', 'a')),
          batcher.load(api, const ReactionContentRef('post', 'b')),
        ]);
        final later = await batcher.load(
          api,
          const ReactionContentRef('post', 'c'),
        );

        expect(first, ['single-a', 'single-b']);
        expect(later, 'single-c');
        expect(bulkCalls, 1);
        expect(singleCalls, 3);
      },
    );

    test(
      'an item the bulk answer leaves out is asked for on its own',
      () async {
        final batcher = ReactionLookupBatcher<String>(
          bulk: (api, refs) async => {refs.first.key: 'bulk'},
          single: (api, ref) async => 'single-${ref.contentId}',
        );
        final api = _ApiClient();

        final results = await Future.wait([
          batcher.load(api, const ReactionContentRef('post', 'a')),
          batcher.load(api, const ReactionContentRef('post', 'b')),
        ]);

        expect(results, ['bulk', 'single-b']);
      },
    );
  });

  group('ReactionRepository batched lookups', () {
    test('user reactions for a feed go out as one POST', () async {
      final api = _ApiClient();
      when(
        () => api.post(
          '/reactions/user-reactions-bulk',
          data: any(named: 'data'),
        ),
      ).thenAnswer((call) async {
        final items = call.namedArguments[#data] as List;
        return _ok([
          for (final item in items)
            {
              'content_type': item['content_type'],
              'content_id': item['content_id'],
              'user_reaction':
                  item['content_id'] == 'liked-post'
                      ? {'reaction_id': 'like', 'user_id': 'u1'}
                      : null,
            },
        ]);
      });

      final repository = ReactionRepository(apiClient: api);
      final results = await Future.wait([
        repository.getUserReactionBatched(
          contentType: 'post',
          contentId: 'liked-post',
        ),
        for (var i = 0; i < 20; i++)
          repository.getUserReactionBatched(
            contentType: 'post',
            contentId: 'other-$i',
          ),
      ]);

      expect(results.first?['reaction_id'], 'like');
      expect(results.skip(1).every((r) => r == null), isTrue);
      verify(
        () => api.post(
          '/reactions/user-reactions-bulk',
          data: any(named: 'data'),
        ),
      ).called(1);
      verifyNever(
        () => api.get(any(), queryParameters: any(named: 'queryParameters')),
      );
    });

    test('an empty bulk answer is not read as "no reaction"', () async {
      final api = _ApiClient();
      when(
        () => api.post(
          '/reactions/user-reactions-bulk',
          data: any(named: 'data'),
        ),
      ).thenAnswer((_) async => _ok(<dynamic>[]));
      when(
        () => api.get(
          '/reactions/user-reaction',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenAnswer((_) async => _ok({'reaction_id': 'love'}));

      final result = await ReactionRepository(
        apiClient: api,
      ).getUserReactionBatched(contentType: 'post', contentId: 'empty-case');

      expect(result?['reaction_id'], 'love');
    });
  });
}
