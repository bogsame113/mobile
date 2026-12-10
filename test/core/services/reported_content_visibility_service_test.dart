import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/services/reported_content_visibility_service.dart';

void main() {
  test('reported posts are hidden only for the reporting user', () {
    final service = ReportedContentVisibilityService.instance;

    service.hidePost('reporting-user', 'reported-post');

    expect(service.isPostHidden('reporting-user', 'reported-post'), isTrue);
    expect(service.isPostHidden('other-user', 'reported-post'), isFalse);
  });

  test('reported comments are hidden only for the reporting user', () {
    final service = ReportedContentVisibilityService.instance;

    service.hideComment('comment-reporter', 'reported-comment');

    expect(
      service.isCommentHidden('comment-reporter', 'reported-comment'),
      isTrue,
    );
    expect(
      service.isCommentHidden('another-user', 'reported-comment'),
      isFalse,
    );
  });

  test('empty user identifiers never hide content', () {
    final service = ReportedContentVisibilityService.instance;

    service.hidePost('', 'post-without-user');
    service.hideComment('  ', 'comment-without-user');

    expect(service.isPostHidden('', 'post-without-user'), isFalse);
    expect(service.isCommentHidden('', 'comment-without-user'), isFalse);
  });

  test(
    'reported comment count adjustments are user scoped and deduplicated',
    () {
      final service = ReportedContentVisibilityService.instance;

      service.hideComment(
        'count-user',
        'thread-comment',
        postId: 'count-post',
        removedCount: 3,
      );
      service.hideComment(
        'count-user',
        'thread-comment',
        postId: 'count-post',
        removedCount: 3,
      );

      expect(service.adjustedCommentCount('count-user', 'count-post', 5), 2);
      expect(service.adjustedCommentCount('other-user', 'count-post', 5), 5);
    },
  );

  test(
    'reporting a thread does not double count an already reported reply',
    () {
      final service = ReportedContentVisibilityService.instance;

      service.hideComment(
        'overlap-user',
        'reported-reply',
        postId: 'overlap-post',
        parentCommentId: 'reported-parent',
      );
      service.hideComment(
        'overlap-user',
        'reported-parent',
        postId: 'overlap-post',
        removedCount: 3,
      );

      expect(
        service.adjustedCommentCount('overlap-user', 'overlap-post', 4),
        1,
      );
    },
  );
}
