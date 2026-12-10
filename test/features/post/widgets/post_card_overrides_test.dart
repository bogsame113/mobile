import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';
import 'package:veryfyd/features/post/widgets/post_card_overrides.dart';

void main() {
  setUp(PostCardOverrides.clear);

  test('values are kept per post id and read back', () {
    PostCardOverrides.setSaved('a', true);
    PostCardOverrides.setPinned('a', false);
    PostCardOverrides.setCommentsCount('a', 7);

    expect(PostCardOverrides.isSaved('a'), isTrue);
    expect(PostCardOverrides.isPinned('a'), isFalse);
    expect(PostCardOverrides.commentsCount('a'), 7);
    expect(PostCardOverrides.isSaved('b'), isNull);
  });

  test('null clears one value and an emptied entry disappears', () {
    PostCardOverrides.setSaved('a', true);
    PostCardOverrides.setCommentsCount('a', 3);
    PostCardOverrides.setSaved('a', null);

    expect(PostCardOverrides.isSaved('a'), isNull);
    expect(PostCardOverrides.commentsCount('a'), 3);

    PostCardOverrides.setCommentsCount('a', null);

    expect(PostCardOverrides.length, 0);
  });

  test('the oldest entries are dropped beyond maxEntries', () {
    for (var i = 0; i <= PostCardOverrides.maxEntries; i++) {
      PostCardOverrides.setSaved('post-$i', true);
    }

    expect(PostCardOverrides.length, PostCardOverrides.maxEntries);
    expect(PostCardOverrides.isSaved('post-0'), isNull);
    expect(PostCardOverrides.isSaved('post-${PostCardOverrides.maxEntries}'), isTrue);
  });

  test('touching an entry keeps it from being the oldest', () {
    PostCardOverrides.setSaved('keep', true);
    for (var i = 0; i < PostCardOverrides.maxEntries - 1; i++) {
      PostCardOverrides.setSaved('post-$i', true);
    }
    PostCardOverrides.setPinned('keep', true);
    PostCardOverrides.setSaved('one-more', true);

    expect(PostCardOverrides.isSaved('keep'), isTrue);
    expect(PostCardOverrides.isSaved('post-0'), isNull);
  });

  test('clear forgets everything', () {
    PostCardOverrides.setSaved('a', true);
    PostCardOverrides.clear();

    expect(PostCardOverrides.length, 0);
  });

  test('the end of a session (logout or expiry runs SessionCleanup) forgets everything', () {
    PostCardOverrides.setSaved('a', true);
    PostCardOverrides.setCommentsCount('b', 4);
    PostCardOverrides.setReaction('c', 'like');

    SessionCleanup.run();

    expect(PostCardOverrides.length, 0);
    expect(PostCardOverrides.hasReaction('c'), isFalse);
  });

  group('the generation of the session', () {
    test('a write made with the generation of a session that ended is ignored', () {
      final before = PostCardOverrides.generation;
      SessionCleanup.run();
      expect(PostCardOverrides.generation, isNot(before));

      PostCardOverrides.setSaved('a', true, generation: before);
      PostCardOverrides.setPinned('a', true, generation: before);
      PostCardOverrides.setCommentsCount('a', 5, generation: before);
      PostCardOverrides.setReaction('a', 'like', generation: before);

      expect(PostCardOverrides.length, 0);
    });

    test('a write made with the current generation is kept', () {
      final current = PostCardOverrides.generation;

      PostCardOverrides.setSaved('a', true, generation: current);
      PostCardOverrides.setPinned('a', false, generation: current);
      PostCardOverrides.setCommentsCount('a', 5, generation: current);
      PostCardOverrides.setReaction('a', null, generation: current);

      expect(PostCardOverrides.isSaved('a'), isTrue);
      expect(PostCardOverrides.isPinned('a'), isFalse);
      expect(PostCardOverrides.commentsCount('a'), 5);
      expect(PostCardOverrides.hasReaction('a'), isTrue);
    });

    test('a write without a generation is always kept', () {
      SessionCleanup.run();

      PostCardOverrides.setSaved('a', true);

      expect(PostCardOverrides.isSaved('a'), isTrue);
    });

    test('only the end of a session changes it, writes and reads do not', () {
      final before = PostCardOverrides.generation;

      PostCardOverrides.setSaved('a', true);
      PostCardOverrides.isSaved('a');
      PostCardOverrides.setSaved('a', null);
      expect(PostCardOverrides.generation, before);

      SessionCleanup.run();
      expect(PostCardOverrides.generation, before + 1);
    });

    test('clear ends the session as well', () {
      final before = PostCardOverrides.generation;

      PostCardOverrides.clear();

      expect(PostCardOverrides.generation, before + 1);
    });
  });

  group('the viewer reaction', () {
    test('is kept per post id and read back', () {
      PostCardOverrides.setReaction('a', 'like');

      expect(PostCardOverrides.hasReaction('a'), isTrue);
      expect(PostCardOverrides.reaction('a'), 'like');
      expect(PostCardOverrides.hasReaction('b'), isFalse);
      expect(PostCardOverrides.reaction('b'), isNull);
    });

    test('a removed reaction is a value of its own, not a missing override', () {
      PostCardOverrides.setReaction('a', 'like');
      PostCardOverrides.setReaction('a', null);

      expect(PostCardOverrides.hasReaction('a'), isTrue);
      expect(PostCardOverrides.reaction('a'), isNull);
      expect(PostCardOverrides.length, 1);
    });

    test('an entry that holds a reaction stays when its other values are cleared', () {
      PostCardOverrides.setSaved('a', true);
      PostCardOverrides.setReaction('a', null);
      PostCardOverrides.setSaved('a', null);

      expect(PostCardOverrides.length, 1);
      expect(PostCardOverrides.hasReaction('a'), isTrue);
    });

    test('setting it leaves the other values of the post alone', () {
      PostCardOverrides.setPinned('a', true);
      PostCardOverrides.setCommentsCount('a', 5);
      PostCardOverrides.setReaction('a', 'love');

      expect(PostCardOverrides.isPinned('a'), isTrue);
      expect(PostCardOverrides.commentsCount('a'), 5);
      expect(PostCardOverrides.reaction('a'), 'love');
    });

    test('clear drops it', () {
      PostCardOverrides.setReaction('a', 'like');
      PostCardOverrides.clear();

      expect(PostCardOverrides.hasReaction('a'), isFalse);
      expect(PostCardOverrides.length, 0);
    });
  });

  group('the age of an entry', () {
    final start = DateTime(2026, 10, 26, 12);
    var clock = start;

    setUp(() {
      clock = start;
      PostCardOverrides.now = () => clock;
    });

    tearDown(() => PostCardOverrides.now = DateTime.now);

    test('an entry 9 minutes old reads back', () {
      PostCardOverrides.setSaved('a', true);
      PostCardOverrides.setReaction('a', 'like');

      clock = start.add(const Duration(minutes: 9));

      expect(PostCardOverrides.isSaved('a'), isTrue);
      expect(PostCardOverrides.reaction('a'), 'like');
      expect(PostCardOverrides.length, 1);
    });

    test('an entry 11 minutes old reads null and is gone from length', () {
      PostCardOverrides.setSaved('a', true);
      PostCardOverrides.setPinned('a', true);
      PostCardOverrides.setCommentsCount('a', 4);
      PostCardOverrides.setReaction('a', 'like');

      clock = start.add(const Duration(minutes: 11));

      expect(PostCardOverrides.isSaved('a'), isNull);
      expect(PostCardOverrides.length, 0);
      expect(PostCardOverrides.isPinned('a'), isNull);
      expect(PostCardOverrides.commentsCount('a'), isNull);
      expect(PostCardOverrides.hasReaction('a'), isFalse);
      expect(PostCardOverrides.reaction('a'), isNull);
    });

    test('every write starts the entry age again', () {
      PostCardOverrides.setSaved('a', true);
      clock = start.add(const Duration(minutes: 9));
      PostCardOverrides.setPinned('a', true);

      clock = start.add(const Duration(minutes: 18)); // 18 minutes after the first write

      expect(PostCardOverrides.isPinned('a'), isTrue);
      expect(PostCardOverrides.isSaved('a'), isTrue);
    });

    test('a write does not bring back the values of an entry that has expired', () {
      PostCardOverrides.setSaved('a', true);
      clock = start.add(const Duration(minutes: 11));

      PostCardOverrides.setPinned('a', true);

      expect(PostCardOverrides.isPinned('a'), isTrue);
      expect(PostCardOverrides.isSaved('a'), isNull);
      expect(PostCardOverrides.length, 1);
    });

    test('a clock moved backwards counts as expired', () {
      PostCardOverrides.setSaved('a', true);

      clock = start.subtract(const Duration(minutes: 5));

      expect(PostCardOverrides.isSaved('a'), isNull);
      expect(PostCardOverrides.length, 0);
    });

    test('entries age on their own, one post does not keep another alive', () {
      PostCardOverrides.setSaved('old', true);
      clock = start.add(const Duration(minutes: 8));
      PostCardOverrides.setSaved('new', true);

      clock = start.add(const Duration(minutes: 12));

      expect(PostCardOverrides.isSaved('old'), isNull);
      expect(PostCardOverrides.isSaved('new'), isTrue);
    });
  });
}
