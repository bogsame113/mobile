import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/notification/models/notification_model.dart';
import 'package:veryfyd/features/notification/utils/notification_navigation_helper.dart';

void main() {
  NotificationItem buildNotification({
    required String type,
    String message = '',
    String displayText = '',
    NotificationContent? content,
  }) {
    return NotificationItem(
      id: 'notif-1',
      type: type,
      message: message,
      isRead: false,
      createdAt: '',
      relativeTime: '',
      actor: NotificationActor(id: 'actor-1', fullName: 'User'),
      content: content,
      displayText: displayText,
    );
  }

  group('NotificationNavigationHelper', () {
    test('detects mention notification', () {
      final notification = buildNotification(
        type: 'mention',
        message: 'Alice mentioned you in a comment',
      );

      expect(
        NotificationNavigationHelper.isMentionNotification(notification),
        isTrue,
      );
    });

    test('extracts post id from explicit content.postId', () {
      final notification = buildNotification(
        type: 'mention',
        content: NotificationContent(
          id: 'comment-1',
          type: 'comment',
          postId: 'post-123',
        ),
      );

      expect(
        NotificationNavigationHelper.extractPostId(notification),
        equals('post-123'),
      );
    });

    test('extracts comment content id for reply payload', () {
      final notification = buildNotification(
        type: 'reply_mention',
        content: NotificationContent(id: 'reply-44', type: 'reply'),
      );

      expect(
        NotificationNavigationHelper.extractCommentContentId(notification),
        equals('reply-44'),
      );
    });

    test('does not treat post content id as comment id', () {
      final notification = buildNotification(
        type: 'mention',
        content: NotificationContent(id: 'post-1', type: 'post'),
      );

      expect(
        NotificationNavigationHelper.extractCommentContentId(notification),
        isNull,
      );
    });

    test('extracts community id from explicit content field', () {
      final notification = buildNotification(
        type: 'community_pending_post_submitted',
        content: NotificationContent(
          id: 'post-1',
          type: 'post',
          communityId: 'community-123',
        ),
      );

      expect(
        NotificationNavigationHelper.extractCommunityId(notification),
        equals('community-123'),
      );
      expect(
        NotificationNavigationHelper.opensCommunityPendingPosts(notification),
        isTrue,
      );
    });

    test('uses content id for community-shaped payloads', () {
      final notification = buildNotification(
        type: 'community_invite_received',
        content: NotificationContent(id: 'community-456', type: 'community'),
      );

      expect(
        NotificationNavigationHelper.extractCommunityId(notification),
        equals('community-456'),
      );
      expect(
        NotificationNavigationHelper.opensMyCommunities(notification),
        isTrue,
      );
      expect(
        NotificationNavigationHelper.opensCommunityDetail(notification),
        isFalse,
      );
    });

    test('does not treat community content id as a post id', () {
      final notification = buildNotification(
        type: 'community_pending_post_submitted',
        content: NotificationContent(id: 'community-789', type: 'community'),
      );

      expect(NotificationNavigationHelper.extractPostId(notification), isNull);
    });
  });
}
