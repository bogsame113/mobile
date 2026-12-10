import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/feed_video_aspect_cache.dart';

void main() {
  setUp(FeedVideoAspectCache.clear);
  tearDown(FeedVideoAspectCache.clear);

  test('remembers the shape of a video by its id', () {
    FeedVideoAspectCache.put('a', 16 / 9);

    expect(FeedVideoAspectCache.get('a'), 16 / 9);
    expect(FeedVideoAspectCache.get('b'), isNull);
  });

  test('ignores an unusable shape or id', () {
    FeedVideoAspectCache.put('a', 0);
    FeedVideoAspectCache.put('b', double.nan);
    FeedVideoAspectCache.put('c', double.infinity);
    FeedVideoAspectCache.put('d', -1);
    FeedVideoAspectCache.put('', 1.5);

    for (final id in ['a', 'b', 'c', 'd', '']) {
      expect(FeedVideoAspectCache.get(id), isNull);
    }
  });

  test('keeps the most recent entries within its limit', () {
    for (var i = 0; i < FeedVideoAspectCache.maxEntries + 10; i++) {
      FeedVideoAspectCache.put('v$i', 1.5);
    }

    expect(FeedVideoAspectCache.get('v0'), isNull);
    expect(
      FeedVideoAspectCache.get('v${FeedVideoAspectCache.maxEntries + 9}'),
      1.5,
    );
  });
}
