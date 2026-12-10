import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';
import 'package:veryfyd/features/reaction/repositories/reaction_repository.dart';

class _ApiClient extends Mock implements ApiClient {}

void main() {
  late _ApiClient api;
  late ReactionRepository repository;
  final start = DateTime(2026, 10, 25, 12);
  var clock = start;
  var gets = 0; // GET /v2/reactions/summary
  var bulkPosts = 0; // POST /reactions/bulk-summary
  var userBulkPosts = 0; // POST /reactions/user-reactions-bulk

  Response<dynamic> ok(String path, dynamic data) =>
      Response<dynamic>(requestOptions: RequestOptions(path: path), statusCode: 200, data: data);

  Future<Response> summaryGet() => api.get(any(), queryParameters: any(named: 'queryParameters'));

  void answerGets() {
    when(summaryGet).thenAnswer((_) async {
      gets++;
      return ok('/v2/reactions/summary', [
        {'reaction_id': 'like', 'emoji': '👍', 'count': 2},
      ]);
    });
  }

  // A GET that stays on its way until the test completes the returned completer.
  Completer<Response<dynamic>> holdGets() {
    final held = Completer<Response<dynamic>>();
    when(summaryGet).thenAnswer((_) {
      gets++;
      return held.future;
    });
    return held;
  }

  Response<dynamic> reactionSummary() => ok('/v2/reactions/summary', [
    {'reaction_id': 'like', 'emoji': '👍', 'count': 2},
  ]);

  void answerBulks() {
    when(() => api.post(any(), data: any(named: 'data'))).thenAnswer((call) async {
      final path = call.positionalArguments.first as String;
      final items = call.namedArguments[#data] as List;
      // One answer per requested item, like the real bulk endpoints.
      if (path == '/reactions/user-reactions-bulk') {
        userBulkPosts++;
        return ok(path, [
          for (final item in items)
            {
              'content_type': item['content_type'],
              'content_id': item['content_id'],
              'user_reaction': {'reaction_id': 'like', 'user_id': 'u1'},
            },
        ]);
      }
      bulkPosts++;
      return ok(path, [
        for (final item in items)
          {
            'content_type': item['content_type'],
            'content_id': item['content_id'],
            'reactions': <dynamic>[],
          },
      ]);
    });
  }

  setUp(() {
    api = _ApiClient();
    gets = 0;
    bulkPosts = 0;
    userBulkPosts = 0;
    clock = start;
    GetIt.instance.registerSingleton<ApiClient>(api);
    ReactionRepository.clearSummaryCache();
    ReactionRepository.now = () => clock;
    answerGets();
    answerBulks();
    when(
      () => api.post(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer((_) async => ok('/reactions/toggle', <String, dynamic>{}));
    when(
      () => api.delete(any()),
    ).thenAnswer((_) async => ok('/reactions/react-to-post/p1', <String, dynamic>{}));
    repository = ReactionRepository();
  });

  tearDown(() async {
    ReactionRepository.now = DateTime.now;
    ReactionRepository.clearSummaryCache();
    await GetIt.instance.reset();
  });

  group('the feed card reads', () {
    test('a second summary request within 60 s is served from the cache', () async {
      await repository.getReactionSummary2('post', 'p1', cache: true);
      await repository.getReactionSummary2('post', 'p1', cache: true);

      expect(gets, 1);
    });

    test('a hit at 59 s returns the same data without a request', () async {
      final first = await repository.getReactionSummary2('post', 'p1', cache: true);
      clock = clock.add(const Duration(seconds: 59));
      final second = await repository.getReactionSummary2('post', 'p1', cache: true);

      expect(second, first);
      expect(gets, 1);
    });

    test('the cache expires after 60 s', () async {
      await repository.getReactionSummary2('post', 'p1', cache: true);
      clock = clock.add(const Duration(seconds: 61));
      await repository.getReactionSummary2('post', 'p1', cache: true);

      expect(gets, 2);
    });

    test('a clock moved backwards counts as expired', () async {
      await repository.getReactionSummary2('post', 'p1', cache: true);
      clock = clock.subtract(const Duration(minutes: 5));
      await repository.getReactionSummary2('post', 'p1', cache: true);

      expect(gets, 2);
    });

    test('different query shapes are cached separately', () async {
      for (var i = 0; i < 2; i++) {
        await repository.getReactionSummary2('post', 'p1', cache: true);
        await repository.getReactionSummary2('post', 'p1', reactionType: 'like', cache: true);
      }

      expect(gets, 2);
    });

    test("a feed card's mount-time reads, repeated within 60 s, make no request", () async {
      // What PostCard asks for when it mounts, and again when it is scrolled back into view.
      Future<void> mountFeedCard() async {
        await repository.getReactionSummaryBatched('post', 'p1');
        await repository.getReactionSummary2(
          'post',
          'p1',
          page: 1,
          size: 6,
          includeUsers: true,
          cache: true,
        );
        await repository.getUserReactionBatched(contentType: 'post', contentId: 'p1');
      }

      await mountFeedCard();
      expect((bulkPosts, gets, userBulkPosts), (1, 1, 1));

      await mountFeedCard();
      expect((bulkPosts, gets, userBulkPosts), (1, 1, 1));
    });

    test('user reactions are cached too', () async {
      final first = await repository.getUserReactionBatched(contentType: 'post', contentId: 'p1');
      final second = await repository.getUserReactionBatched(contentType: 'post', contentId: 'p1');

      expect(first?['reaction_id'], 'like');
      expect(second, first);
      expect(userBulkPosts, 1);
    });

    test('a user reaction is one cache entry, and clearSummaryCache drops it', () async {
      await repository.getUserReactionBatched(contentType: 'post', contentId: 'p1');
      expect(ReactionRepository.summaryCacheLength, 1);

      ReactionRepository.clearSummaryCache();
      expect(ReactionRepository.summaryCacheLength, 0);
      await repository.getUserReactionBatched(contentType: 'post', contentId: 'p1');
      expect(userBulkPosts, 2);
    });

    test('a failed user-reaction lookup is not cached', () async {
      // The bulk answer leaves the post out, so it is looked up on its own, and that fails.
      when(() => api.post(any(), data: any(named: 'data'))).thenAnswer((_) async {
        userBulkPosts++;
        return ok('/reactions/user-reactions-bulk', [
          {'content_type': 'post', 'content_id': 'other', 'user_reaction': null},
        ]);
      });
      when(summaryGet).thenAnswer((_) {
        gets++;
        return Future<Response<dynamic>>.error(Exception('offline'));
      });
      final failed = await repository.getUserReactionBatched(contentType: 'post', contentId: 'p1');

      expect(failed, isNull); // reads as "no reaction" and does not throw
      expect(gets, 1);

      // Back online: the next call asks again instead of replaying the failure.
      answerBulks();
      final retried = await repository.getUserReactionBatched(contentType: 'post', contentId: 'p1');

      expect(retried?['reaction_id'], 'like');
      expect(userBulkPosts, 2);
    });

    test('batched summaries are cached too', () async {
      await repository.getReactionSummaryBatched('post', 'p1');
      await repository.getReactionSummaryBatched('post', 'p1');

      expect(bulkPosts, 1);
    });

    test('a failed load is not cached', () async {
      when(summaryGet).thenAnswer((_) {
        gets++;
        return Future<Response<dynamic>>.error(Exception('offline'));
      });
      await expectLater(repository.getReactionSummary2('post', 'p1', cache: true), throwsException);

      answerGets();
      await repository.getReactionSummary2('post', 'p1', cache: true);

      expect(gets, 2);
    });
  });

  group('reads that are never cached', () {
    test('a v2 read without cache: true', () async {
      await repository.getReactionSummary2('post', 'p1');
      await repository.getReactionSummary2('post', 'p1');

      expect(gets, 2);
    });

    test('comment summaries, even with cache: true', () async {
      for (var i = 0; i < 2; i++) {
        await repository.getReactionSummary2('comment', 'c1', cache: true);
        await repository.getReactionSummary2(
          'comment',
          'c1',
          page: 1,
          size: 6,
          includeUsers: true,
          cache: true,
        );
      }

      expect(gets, 4);
    });

    test('user reactions of comments', () async {
      await repository.getUserReactionBatched(contentType: 'comment', contentId: 'c1');
      await repository.getUserReactionBatched(contentType: 'comment', contentId: 'c1');

      expect(userBulkPosts, 2);
    });

    test('batched comment summaries', () async {
      await repository.getReactionSummaryBatched('comment', 'c1');
      await repository.getReactionSummaryBatched('comment', 'c1');

      expect(bulkPosts, 2);
    });

    test('the reactors page shape without the flag', () async {
      for (var i = 0; i < 2; i++) {
        for (final page in [1, 2]) {
          await repository.getReactionSummary2(
            'post',
            'p1',
            page: page,
            size: 20,
            includeUsers: true,
            reactionType: '',
          );
        }
      }

      expect(gets, 4);
    });

    test('a list handed to the reactors page can be appended to without leaking', () async {
      Future<List<dynamic>> readPage() async {
        final data = await repository.getReactionSummary2(
          'post',
          'p1',
          page: 1,
          size: 20,
          includeUsers: true,
          reactionType: '',
        );
        return data as List<dynamic>;
      }

      final first = await readPage();
      first.add({'reaction_id': 'appended'}); // what the page does when it loads page 2
      final second = await readPage();

      expect(second, hasLength(1));
    });
  });

  group('invalidation', () {
    test('reacting invalidates the cached summaries for that post only', () async {
      await repository.getReactionSummary2('post', 'p1', cache: true);
      await repository.getReactionSummary2('post', 'p2', cache: true);
      await repository.toggleReaction('post', 'p1', 'like');
      await repository.getReactionSummary2('post', 'p1', cache: true);
      await repository.getReactionSummary2('post', 'p2', cache: true);

      expect(gets, 3);
    });

    test('adding a reaction invalidates the cached summaries for that post', () async {
      await repository.getReactionSummary2('post', 'p1', cache: true);
      await repository.addReactionToPost('p1', 'like');
      await repository.getReactionSummary2('post', 'p1', cache: true);

      expect(gets, 2);
    });

    test('removing a reaction invalidates the cached summaries for that post', () async {
      await repository.getReactionSummary2('post', 'p1', cache: true);
      await repository.deleteReactionFromPost('p1');
      await repository.getReactionSummary2('post', 'p1', cache: true);

      expect(gets, 2);
    });

    test('reacting invalidates the batched summary too', () async {
      await repository.getReactionSummaryBatched('post', 'p1');
      await repository.toggleReaction('post', 'p1', 'like');
      await repository.getReactionSummaryBatched('post', 'p1');

      expect(bulkPosts, 2);
    });

    test('reacting invalidates the user reaction too', () async {
      await repository.getUserReactionBatched(contentType: 'post', contentId: 'p1');
      await repository.toggleReaction('post', 'p1', 'like');
      await repository.getUserReactionBatched(contentType: 'post', contentId: 'p1');

      expect(userBulkPosts, 2);
    });

    test('ending the session drops the cached summaries', () async {
      await repository.getReactionSummary2('post', 'p1', cache: true);
      SessionCleanup.run();
      await repository.getReactionSummary2('post', 'p1', cache: true);

      expect(gets, 2);
    });
  });

  group('a reaction in flight', () {
    // A card that mounts while the request is on its way reads the state from before the reaction,
    // and the cache keeps it (the read starts after the invalidation made before the request).
    // The refresh after the reaction must not be served that.
    Future<void> readsDuringAndAfter(
      Completer<Response<dynamic>> held,
      Future<void> Function() react,
    ) async {
      final reacting = react();
      await repository.getReactionSummary2('post', 'p1', cache: true);
      expect(gets, 1);

      held.complete(ok('/reactions/answer', <String, dynamic>{}));
      await reacting;
      await repository.getReactionSummary2('post', 'p1', cache: true); // the refresh after it

      expect(gets, 2, reason: 'not served the answer that came before the reaction');
    }

    test('toggling: a read that completes meanwhile is not served after it', () async {
      final held = Completer<Response<dynamic>>();
      when(
        () => api.post(any(), queryParameters: any(named: 'queryParameters')),
      ).thenAnswer((_) => held.future);

      await readsDuringAndAfter(held, () => repository.toggleReaction('post', 'p1', 'like'));
    });

    test('adding: a read that completes meanwhile is not served after it', () async {
      final held = Completer<Response<dynamic>>();
      when(
        () => api.post(any(), queryParameters: any(named: 'queryParameters')),
      ).thenAnswer((_) => held.future);

      await readsDuringAndAfter(held, () => repository.addReactionToPost('p1', 'like'));
    });

    test('removing: a read that completes meanwhile is not served after it', () async {
      final held = Completer<Response<dynamic>>();
      when(() => api.delete(any())).thenAnswer((_) => held.future);

      await readsDuringAndAfter(held, () => repository.deleteReactionFromPost('p1'));
    });

    test('a failed reaction drops them too: the outcome is not known', () async {
      final held = Completer<Response<dynamic>>();
      when(
        () => api.post(any(), queryParameters: any(named: 'queryParameters')),
      ).thenAnswer((_) => held.future);

      final reacting = repository.toggleReaction('post', 'p1', 'like');
      await repository.getReactionSummary2('post', 'p1', cache: true);
      held.completeError(DioException(requestOptions: RequestOptions(path: '/reactions/toggle')));
      await expectLater(reacting, throwsException);
      await repository.getReactionSummary2('post', 'p1', cache: true);

      expect(gets, 2);
    });
  });

  group('a load in flight', () {
    test('is not stored when its post is invalidated meanwhile', () async {
      final held = holdGets();
      final read = repository.getReactionSummary2('post', 'p1', cache: true);
      expect(gets, 1);

      ReactionRepository.invalidateSummaries('post', 'p1');
      held.complete(reactionSummary());

      expect(await read, isNotEmpty); // the caller that asked still gets its answer
      expect(ReactionRepository.summaryCacheLength, 0);
      answerGets();
      await repository.getReactionSummary2('post', 'p1', cache: true);
      expect(gets, 2);
    });

    test('is not stored when the session ends meanwhile', () async {
      final held = holdGets();
      final read = repository.getReactionSummary2('post', 'p1', cache: true);
      expect(gets, 1);

      SessionCleanup.run();
      held.complete(reactionSummary());

      expect(await read, isNotEmpty);
      expect(ReactionRepository.summaryCacheLength, 0);
      answerGets();
      await repository.getReactionSummary2('post', 'p1', cache: true);
      expect(gets, 2);
    });

    test('is stored when nothing invalidates it meanwhile', () async {
      final held = holdGets();
      final read = repository.getReactionSummary2('post', 'p1', cache: true);
      held.complete(reactionSummary());
      await read;

      expect(ReactionRepository.summaryCacheLength, 1);
      await repository.getReactionSummary2('post', 'p1', cache: true);
      expect(gets, 1);
    });

    test('a user reaction that lands after the session ended is not kept', () async {
      final held = Completer<Response<dynamic>>();
      when(() => api.post(any(), data: any(named: 'data'))).thenAnswer((_) {
        userBulkPosts++;
        return held.future;
      });
      final read = repository.getUserReactionBatched(contentType: 'post', contentId: 'p1');
      while (userBulkPosts == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 5)); // the batcher waits a moment
      }

      SessionCleanup.run(); // the account logs out while the request is still on its way
      held.complete(
        ok('/reactions/user-reactions-bulk', [
          {
            'content_type': 'post',
            'content_id': 'p1',
            'user_reaction': {'reaction_id': 'like', 'user_id': 'u1'},
          },
        ]),
      );

      expect((await read)?['reaction_id'], 'like'); // the caller that asked still gets it
      expect(ReactionRepository.summaryCacheLength, 0); // the next account does not
    });
  });

  group('the 600 entry cap', () {
    const cap = 600; // three reads for each of 200 cards

    test('holds the three reads of 200 cards, the length of a long feed', () async {
      Future<void> mount(int i) => Future.wait([
        repository.getReactionSummaryBatched('post', 'p$i'),
        repository.getReactionSummary2(
          'post',
          'p$i',
          page: 1,
          size: 6,
          includeUsers: true,
          cache: true,
        ),
        repository.getUserReactionBatched(contentType: 'post', contentId: 'p$i'),
      ]);

      await Future.wait([for (var i = 0; i < 200; i++) mount(i)]);
      expect(ReactionRepository.summaryCacheLength, cap);
      final asked = [gets, bulkPosts, userBulkPosts];

      await Future.wait([
        for (var i = 0; i < 200; i++) mount(i),
      ]); // the whole feed again, within 60 s

      expect([gets, bulkPosts, userBulkPosts], asked, reason: 'every read comes from the cache');
    });

    test('drops the oldest entry first', () async {
      for (var i = 0; i <= cap; i++) {
        await repository.getReactionSummary2('post', 'p$i', cache: true);
      }
      expect(ReactionRepository.summaryCacheLength, cap);

      await repository.getReactionSummary2('post', 'p$cap', cache: true); // newest: still cached
      expect(gets, cap + 1);
      await repository.getReactionSummary2('post', 'p0', cache: true); // oldest: was dropped
      expect(gets, cap + 2);
    });

    test('drops expired entries before fresh ones', () async {
      for (var i = 0; i < cap - 50; i++) {
        await repository.getReactionSummary2('post', 'old$i', cache: true);
      }
      clock = clock.add(const Duration(seconds: 61));
      for (var i = 0; i < 51; i++) {
        await repository.getReactionSummary2('post', 'new$i', cache: true);
      }

      expect(ReactionRepository.summaryCacheLength, 51);
    });

    test('counts a refreshed entry as the newest', () async {
      await repository.getReactionSummary2('post', 'p0', cache: true);
      clock = clock.add(const Duration(seconds: 40));
      for (var i = 1; i < cap; i++) {
        await repository.getReactionSummary2('post', 'p$i', cache: true);
      }
      clock = clock.add(const Duration(seconds: 30)); // p0 is 70 s old, the rest 30 s
      // p0 expired: fetched again and stored last.
      await repository.getReactionSummary2('post', 'p0', cache: true);
      // Entry 601: the oldest goes.
      await repository.getReactionSummary2('post', 'p$cap', cache: true);
      final before = gets;

      await repository.getReactionSummary2('post', 'p0', cache: true);
      expect(gets, before, reason: 'p0 was just refreshed');
      await repository.getReactionSummary2('post', 'p1', cache: true);
      expect(gets, before + 1, reason: 'p1 was the oldest');
    });
  });

  group('the available reactions', () {
    var availableGets = 0; // GET /reactions/available

    Response<dynamic> available() => ok('/reactions/available', [
      {'id': 'like', 'name': 'like'},
      {'id': 'love', 'name': 'love'},
    ]);

    setUp(() {
      availableGets = 0;
      when(() => api.get('/reactions/available')).thenAnswer((_) async {
        availableGets++;
        return available();
      });
    });

    test('are asked for once, however many repositories and cards ask', () async {
      final first = await repository.getAvailableReactions();
      // The feed makes a repository for every card.
      final second = await ReactionRepository().getAvailableReactions();

      expect(availableGets, 1);
      expect(second.map((reaction) => reaction.name), ['like', 'love']);
      expect(second, isNot(same(first)), reason: 'each caller gets a list of its own');
    });

    test('are shared by calls made while the first is still on its way', () async {
      final held = Completer<Response<dynamic>>();
      when(() => api.get('/reactions/available')).thenAnswer((_) {
        availableGets++;
        return held.future;
      });

      final reads = Future.wait([
        repository.getAvailableReactions(),
        ReactionRepository().getAvailableReactions(),
      ]);
      held.complete(available());

      expect((await reads).map((reactions) => reactions.length), [2, 2]);
      expect(availableGets, 1);
    });

    test('are not kept after a failed read: the next call asks again', () async {
      var calls = 0;
      when(() => api.get('/reactions/available')).thenAnswer((_) async {
        calls++;
        if (calls == 1) {
          throw DioException(requestOptions: RequestOptions(path: '/reactions/available'));
        }
        return available();
      });

      await expectLater(repository.getAvailableReactions(), throwsException);
      final retried = await repository.getAvailableReactions();

      expect(calls, 2);
      expect(retried, hasLength(2));
    });

    test('an empty answer is not kept: the next call asks again', () async {
      var calls = 0;
      when(() => api.get('/reactions/available')).thenAnswer((_) async {
        calls++;
        return calls == 1 ? ok('/reactions/available', <dynamic>[]) : available();
      });

      expect(await repository.getAvailableReactions(), isEmpty);
      final next = await repository.getAvailableReactions();

      expect(calls, 2);
      expect(next, hasLength(2));
    });

    test('are asked for again in the next session', () async {
      await repository.getAvailableReactions();
      SessionCleanup.run();
      await repository.getAvailableReactions();

      expect(availableGets, 2);
    });

    test('clearSummaryCache drops them too, for tests that start from nothing', () async {
      await repository.getAvailableReactions();
      ReactionRepository.clearSummaryCache();
      await repository.getAvailableReactions();

      expect(availableGets, 2);
    });
  });
}
