import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/notification/models/notification_model.dart';
import 'package:veryfyd/features/notification/utils/notification_presentation_helper.dart';

void main() {
  NotificationItem buildNotification({
    required String id,
    required String type,
    String message = '',
    String displayText = '',
    String createdAt = '',
    String relativeTime = '',
    NotificationContent? content,
    NotificationReaction? reaction,
    int actorCount = 1,
  }) {
    return NotificationItem(
      id: id,
      type: type,
      message: message,
      isRead: false,
      createdAt: createdAt,
      relativeTime: relativeTime,
      actor: NotificationActor(id: 'actor-1', fullName: 'Alice Doe'),
      content: content,
      reaction: reaction,
      actorCount: actorCount,
      displayText: displayText,
    );
  }

  group('NotificationPresentationHelper.resolveKind', () {
    test('classifies reaction notifications', () {
      final notification = buildNotification(
        id: 'n1',
        type: 'post_reaction',
        message: 'Alice liked your post',
        reaction: NotificationReaction(id: 'r1', name: 'Like'),
      );

      expect(
        NotificationPresentationHelper.resolveKind(notification),
        NotificationKind.reaction,
      );
    });

    test('classifies comment and mention notifications separately', () {
      final comment = buildNotification(
        id: 'n2',
        type: 'comment',
        message: 'Alice commented on your post',
      );
      final mention = buildNotification(
        id: 'n3',
        type: 'mention',
        message: 'Alice mentioned you in a comment',
      );

      expect(
        NotificationPresentationHelper.resolveKind(comment),
        NotificationKind.comment,
      );
      expect(
        NotificationPresentationHelper.resolveKind(mention),
        NotificationKind.mention,
      );
    });

    test('classifies follow and share notifications', () {
      final follow = buildNotification(
        id: 'n4',
        type: 'follow',
        message: 'Alice followed you',
      );
      final share = buildNotification(
        id: 'n5',
        type: 'share',
        message: 'Alice shared your post',
      );

      expect(
        NotificationPresentationHelper.resolveKind(follow),
        NotificationKind.follow,
      );
      expect(
        NotificationPresentationHelper.resolveKind(share),
        NotificationKind.share,
      );
    });

    test('classifies community invite notification', () {
      final notification = buildNotification(
        id: 'community-invite',
        type: 'community_invite_received',
        displayText: 'Alice Doe interacted with your content',
        content: NotificationContent(
          id: 'community-1',
          type: 'community',
          preview: 'Barangay Updates',
        ),
      );

      expect(
        NotificationPresentationHelper.resolveKind(notification),
        NotificationKind.communityInvite,
      );
      expect(
        NotificationPresentationHelper.buildPrimaryText(notification),
        'Alice Doe invited you to Barangay Updates',
      );
      expect(
        NotificationPresentationHelper.isHighPriorityCommunityNotification(
          notification,
        ),
        isTrue,
      );
    });

    test('classifies community moderation and status notifications', () {
      final joinRequest = buildNotification(
        id: 'join-request',
        type: 'community_join_request_submitted',
        content: NotificationContent(
          id: 'community-1',
          type: 'community',
          preview: 'Barangay Updates',
        ),
      );
      final approved = buildNotification(
        id: 'join-approved',
        type: 'community_join_request_approved',
      );
      final declined = buildNotification(
        id: 'join-declined',
        type: 'community_join_request_declined',
      );
      final pendingPost = buildNotification(
        id: 'pending-post',
        type: 'community_pending_post_submitted',
      );
      final postApproved = buildNotification(
        id: 'post-approved',
        type: 'community_post_approved',
      );
      final postRejected = buildNotification(
        id: 'post-rejected',
        type: 'community_post_rejected',
      );
      final newPost = buildNotification(
        id: 'new-post',
        type: 'community_new_post',
      );

      expect(
        NotificationPresentationHelper.resolveKind(joinRequest),
        NotificationKind.joinCommunity,
      );
      expect(
        NotificationPresentationHelper.resolveKind(approved),
        NotificationKind.communityJoinApproved,
      );
      expect(
        NotificationPresentationHelper.resolveKind(declined),
        NotificationKind.communityJoinDeclined,
      );
      expect(
        NotificationPresentationHelper.resolveKind(pendingPost),
        NotificationKind.communityPendingPost,
      );
      expect(
        NotificationPresentationHelper.resolveKind(postApproved),
        NotificationKind.communityPostApproved,
      );
      expect(
        NotificationPresentationHelper.resolveKind(postRejected),
        NotificationKind.communityPostRejected,
      );
      expect(
        NotificationPresentationHelper.resolveKind(newPost),
        NotificationKind.communityNewPost,
      );
    });
  });

  group('NotificationPresentationHelper.buildSections', () {
    test('groups notifications by time bucket and kind', () {
      final now = DateTime(2026, 3, 9, 10);
      final todayReaction = buildNotification(
        id: 'today-reaction',
        type: 'reaction',
        createdAt: now.toIso8601String(),
        message: 'Alice liked your post',
      );
      final todayComment = buildNotification(
        id: 'today-comment',
        type: 'comment',
        createdAt: now.subtract(const Duration(hours: 2)).toIso8601String(),
        message: 'Alice commented on your post',
      );
      final earlierFollow = buildNotification(
        id: 'earlier-follow',
        type: 'follow',
        createdAt: now.subtract(const Duration(days: 1)).toIso8601String(),
        message: 'Alice followed you',
      );

      final sections = NotificationPresentationHelper.buildSections(
        <NotificationItem>[todayReaction, todayComment, earlierFollow],
        filter: NotificationFilter.all,
        now: now,
      );

      expect(sections, hasLength(2));
      expect(sections.first.title, 'Today');
      expect(
        sections.first.groups.map((group) => group.kind),
        <NotificationKind>[NotificationKind.reaction, NotificationKind.comment],
      );
      expect(sections.last.title, 'Earlier');
      expect(sections.last.groups.single.kind, NotificationKind.follow);
    });

    test('respects filter selection', () {
      final now = DateTime(2026, 3, 9, 10);
      final reaction = buildNotification(
        id: 'n1',
        type: 'reaction',
        createdAt: now.toIso8601String(),
      );
      final share = buildNotification(
        id: 'n2',
        type: 'share',
        createdAt: now.toIso8601String(),
      );

      final sections = NotificationPresentationHelper.buildSections(
        <NotificationItem>[reaction, share],
        filter: NotificationFilter.shares,
        now: now,
      );

      expect(sections, hasLength(1));
      expect(sections.single.groups, hasLength(1));
      expect(sections.single.groups.single.kind, NotificationKind.share);
      expect(sections.single.groups.single.notifications.single.id, 'n2');
    });
  });

  group('NotificationPresentationHelper.sortByNewestFirst', () {
    test('orders notifications from newest to oldest by createdAt', () {
      final now = DateTime(2026, 3, 9, 10, 0, 0);
      final oldest = buildNotification(
        id: 'oldest',
        type: 'reaction',
        createdAt: now.subtract(const Duration(hours: 3)).toIso8601String(),
      );
      final newest = buildNotification(
        id: 'newest',
        type: 'comment',
        createdAt: now.toIso8601String(),
      );
      final middle = buildNotification(
        id: 'middle',
        type: 'share',
        createdAt: now.subtract(const Duration(minutes: 30)).toIso8601String(),
      );

      final sorted = NotificationPresentationHelper.sortByNewestFirst(
        <NotificationItem>[oldest, newest, middle],
        now: now,
      );

      expect(sorted.map((item) => item.id), <String>[
        'newest',
        'middle',
        'oldest',
      ]);
    });

    test('falls back to relativeTime when createdAt is missing', () {
      final now = DateTime(2026, 3, 9, 10, 0, 0);
      final recent = buildNotification(
        id: 'recent',
        type: 'reaction',
        relativeTime: '5m ago',
      );
      final older = buildNotification(
        id: 'older',
        type: 'comment',
        relativeTime: '2h ago',
      );

      final sorted = NotificationPresentationHelper.sortByNewestFirst(
        <NotificationItem>[older, recent],
        now: now,
      );

      expect(sorted.map((item) => item.id), <String>['recent', 'older']);
    });
  });

  group('NotificationPresentationHelper reaction presentation', () {
    test('builds concrete reaction labels and emoji', () {
      final notification = buildNotification(
        id: 'n-reaction',
        type: 'reaction',
        reaction: NotificationReaction(id: 'r1', name: 'funny'),
      );

      expect(
        NotificationPresentationHelper.reactionLabel(notification),
        'Haha',
      );
      expect(NotificationPresentationHelper.reactionEmoji(notification), '😂');
    });

    test('builds concrete fallback reaction text', () {
      final notification = buildNotification(
        id: 'n-reaction',
        type: 'reaction',
        reaction: NotificationReaction(id: 'r1', name: 'love'),
        content: NotificationContent(id: 'post-1', type: 'post'),
      );

      expect(
        NotificationPresentationHelper.buildPrimaryText(notification),
        'Alice Doe loved your post',
      );
      expect(
        NotificationPresentationHelper.buildReactionActionText(
          notification,
          postTarget: 'your post',
          commentTarget: 'your comment',
          defaultTarget: 'your content',
        ),
        'loved your post',
      );
    });
  });

  group('NotificationPresentationHelper.buildFilterCounts', () {
    test('counts grouped filters correctly', () {
      final notifications = <NotificationItem>[
        buildNotification(id: 'n1', type: 'reaction'),
        buildNotification(id: 'n2', type: 'comment'),
        buildNotification(id: 'n3', type: 'mention'),
        buildNotification(id: 'n4', type: 'follow'),
      ];

      final counts = NotificationPresentationHelper.buildFilterCounts(
        notifications,
      );

      expect(counts[NotificationFilter.all], 4);
      expect(counts[NotificationFilter.reactions], 1);
      expect(counts[NotificationFilter.comments], 2);
      expect(counts[NotificationFilter.mentions], 1);
      expect(counts[NotificationFilter.follows], 1);
      expect(counts[NotificationFilter.shares], 0);
    });
  });
}
