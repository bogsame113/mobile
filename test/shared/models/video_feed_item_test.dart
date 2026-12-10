import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';

void main() {
  test('the author level is part of the item, so a level change is a change', () {
    const withLevel = VideoFeedItem(fileId: 'v1', authorUserLevel: 3);
    const sameLevel = VideoFeedItem(fileId: 'v1', authorUserLevel: 3);
    const otherLevel = VideoFeedItem(fileId: 'v1', authorUserLevel: 5);
    const noLevel = VideoFeedItem(fileId: 'v1');

    expect(withLevel, sameLevel);
    expect(withLevel, isNot(otherLevel));
    expect(withLevel, isNot(noLevel));
    expect(noLevel.authorUserLevel, isNull);
  });
}
