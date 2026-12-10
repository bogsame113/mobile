import '../models/notification_model.dart';

enum NotificationKind {
  reaction,
  comment,
  mention,
  follow,
  share,
  joinCommunity,
  communityInvite,
  communityJoinApproved,
  communityJoinDeclined,
  communityPendingPost,
  communityPostApproved,
  communityPostRejected,
  communityNewPost,
  reported,
  verificationRejected,
  system,
  other,
}

enum NotificationFilter {
  all,
  reactions,
  comments,
  mentions,
  follows,
  shares,
  reported,
}

class NotificationTypeSection {
  final NotificationKind kind;
  final List<NotificationItem> notifications;

  const NotificationTypeSection({
    required this.kind,
    required this.notifications,
  });
}

class NotificationTimeSection {
  final String title;
  final List<NotificationTypeSection> groups;

  const NotificationTimeSection({required this.title, required this.groups});
}

class NotificationPresentationHelper {
  static const List<NotificationFilter> filterOrder = <NotificationFilter>[
    NotificationFilter.all,
    NotificationFilter.reactions,
    NotificationFilter.comments,
    NotificationFilter.mentions,
    NotificationFilter.follows,
    NotificationFilter.shares,
    NotificationFilter.reported,
  ];

  static const List<NotificationKind> _kindOrder = <NotificationKind>[
    NotificationKind.reaction,
    NotificationKind.comment,
    NotificationKind.mention,
    NotificationKind.follow,
    NotificationKind.share,
    NotificationKind.communityInvite,
    NotificationKind.joinCommunity,
    NotificationKind.communityJoinApproved,
    NotificationKind.communityJoinDeclined,
    NotificationKind.communityPendingPost,
    NotificationKind.communityPostApproved,
    NotificationKind.communityPostRejected,
    NotificationKind.communityNewPost,
    NotificationKind.reported,
    NotificationKind.verificationRejected,
    NotificationKind.system,
    NotificationKind.other,
  ];

  static NotificationKind resolveKind(NotificationItem notification) {
    final type = notification.type.toLowerCase();
    final contentType = notification.content?.type.toLowerCase() ?? '';
    final reactionName = notification.reaction?.name.toLowerCase() ?? '';
    final text =
        '${notification.message} ${notification.displayText} '
                '${notification.content?.preview ?? ''}'
            .toLowerCase();
    final combined = '$type $contentType $reactionName $text';

    // Exact type match, checked first — an admin note in the message body
    // could otherwise accidentally trip the keyword checks below (e.g. an
    // admin note that happens to contain "comment" or "join").
    if (type == 'report' ||
        type == 'report_resolved' ||
        type == 'report_feedback_reply') {
      return NotificationKind.reported;
    }
    if (type == 'verification_rejected') {
      return NotificationKind.verificationRejected;
    }

    // Community events are checked before generic follow/mention/comment so
    // moderation text does not get grouped as ordinary social activity.
    if (_containsAny(combined, <String>[
      'community_invite',
      'community-invite',
      'group_invite',
      'group-invite',
      'invited you to',
      'invitation to join',
    ])) {
      return NotificationKind.communityInvite;
    }

    if (_containsAny(combined, <String>[
      'community_join_request_approved',
      'community-join-request-approved',
      'group_join_request_approved',
      'join_request_approved',
      'join request approved',
      'request approved',
      'can now access',
    ])) {
      return NotificationKind.communityJoinApproved;
    }

    if (_containsAny(combined, <String>[
      'community_join_request_declined',
      'community-join-request-declined',
      'group_join_request_declined',
      'join_request_declined',
      'join request declined',
      'request declined',
      'request rejected',
    ])) {
      return NotificationKind.communityJoinDeclined;
    }

    if (_containsAny(combined, <String>[
      'community_pending_post_submitted',
      'community-pending-post-submitted',
      'community_post_pending',
      'group_post_pending',
      'pending_post',
      'pending post',
      'needs approval',
      'post needs approval',
    ])) {
      return NotificationKind.communityPendingPost;
    }

    if (_containsAny(combined, <String>[
      'community_post_approved',
      'community-post-approved',
      'community_post_published',
      'group_post_approved',
      'post approved',
      'post published',
      'now visible',
    ])) {
      return NotificationKind.communityPostApproved;
    }

    if (_containsAny(combined, <String>[
      'community_post_rejected',
      'community-post-rejected',
      'group_post_rejected',
      'post rejected',
      'post declined',
    ])) {
      return NotificationKind.communityPostRejected;
    }

    if (_containsAny(combined, <String>[
      'community_new_post',
      'community-new-post',
      'group_new_post',
      'new post in',
      'posted in',
    ])) {
      return NotificationKind.communityNewPost;
    }

    if (_containsAny(combined, <String>[
      'community_join',
      'community-join',
      'join_request',
      'join request',
      'requested access',
      'requested to join',
    ])) {
      return NotificationKind.joinCommunity;
    }

    if (_containsAny(combined, <String>['mention', '@'])) {
      return NotificationKind.mention;
    }

    if (_containsAny(combined, <String>[
      'comment',
      'reply',
      'replied',
      'commented',
    ])) {
      return NotificationKind.comment;
    }

    if (_containsAny(combined, <String>[
      'follow',
      'connection request',
      'connect',
      'connected',
      'request sent',
    ])) {
      return NotificationKind.follow;
    }

    if (_containsAny(combined, <String>[
      'share',
      'shared',
      'repost',
      're-post',
    ])) {
      return NotificationKind.share;
    }

    if (_containsAny(combined, <String>[
      'reaction',
      'reacted',
      'like',
      'liked',
      'love',
      'loved',
      'heart',
      'emoji',
    ])) {
      return NotificationKind.reaction;
    }

    if (_containsAny(combined, <String>[
      'system',
      'announcement',
      'admin',
      'update',
      'verification document was rejected',
    ])) {
      return NotificationKind.system;
    }

    return NotificationKind.other;
  }

  static bool matchesFilter(
    NotificationItem notification,
    NotificationFilter filter,
  ) {
    if (filter == NotificationFilter.all) return true;

    final kind = resolveKind(notification);
    return switch (filter) {
      NotificationFilter.all => true,
      NotificationFilter.reactions => kind == NotificationKind.reaction,
      NotificationFilter.comments =>
        kind == NotificationKind.comment || kind == NotificationKind.mention,
      NotificationFilter.mentions => kind == NotificationKind.mention,
      NotificationFilter.follows => kind == NotificationKind.follow,
      NotificationFilter.shares => kind == NotificationKind.share,
      NotificationFilter.reported => kind == NotificationKind.reported,
    };
  }

  static Map<NotificationFilter, int> buildFilterCounts(
    List<NotificationItem> notifications,
  ) {
    return <NotificationFilter, int>{
      for (final filter in filterOrder)
        filter:
            filter == NotificationFilter.all
                ? notifications.length
                : notifications
                    .where((item) => matchesFilter(item, filter))
                    .length,
    };
  }

  static List<NotificationItem> sortByNewestFirst(
    List<NotificationItem> notifications, {
    DateTime? now,
  }) {
    final referenceTime = now ?? DateTime.now();
    final ordered = List<NotificationItem>.from(notifications);
    ordered.sort((a, b) {
      final aDate = _resolveSortDate(a, referenceTime);
      final bDate = _resolveSortDate(b, referenceTime);
      final dateComparison = bDate.compareTo(aDate);
      if (dateComparison != 0) return dateComparison;
      return b.id.compareTo(a.id);
    });
    return ordered;
  }

  static List<NotificationTimeSection> buildSections(
    List<NotificationItem> notifications, {
    required NotificationFilter filter,
    DateTime? now,
  }) {
    final referenceTime = now ?? DateTime.now();
    final filtered = sortByNewestFirst(
      notifications.where((item) => matchesFilter(item, filter)).toList(),
      now: referenceTime,
    );

    final today = <NotificationItem>[];
    final earlier = <NotificationItem>[];

    for (final notification in filtered) {
      if (isToday(notification, now: referenceTime)) {
        today.add(notification);
      } else {
        earlier.add(notification);
      }
    }

    final sections = <NotificationTimeSection>[];
    final todayGroups = _buildTypeSections(today);
    if (todayGroups.isNotEmpty) {
      sections.add(
        NotificationTimeSection(title: 'Today', groups: todayGroups),
      );
    }

    final earlierGroups = _buildTypeSections(earlier);
    if (earlierGroups.isNotEmpty) {
      sections.add(
        NotificationTimeSection(title: 'Earlier', groups: earlierGroups),
      );
    }

    return sections;
  }

  static String filterLabel(NotificationFilter filter) {
    return switch (filter) {
      NotificationFilter.all => 'All',
      NotificationFilter.reactions => 'Reactions',
      NotificationFilter.comments => 'Comments',
      NotificationFilter.mentions => 'Mentions',
      NotificationFilter.follows => 'Follows',
      NotificationFilter.shares => 'Shares',
      NotificationFilter.reported => 'Reported',
    };
  }

  static String kindLabel(NotificationKind kind) {
    return switch (kind) {
      NotificationKind.reaction => 'Reactions',
      NotificationKind.comment => 'Comments & Replies',
      NotificationKind.mention => 'Mentions',
      NotificationKind.follow => 'Follows',
      NotificationKind.share => 'Shares',
      NotificationKind.joinCommunity => 'Join Requests',
      NotificationKind.communityInvite => 'Community Invites',
      NotificationKind.communityJoinApproved => 'Community Approved',
      NotificationKind.communityJoinDeclined => 'Community Updates',
      NotificationKind.communityPendingPost => 'Pending Posts',
      NotificationKind.communityPostApproved => 'Post Published',
      NotificationKind.communityPostRejected => 'Post Rejected',
      NotificationKind.communityNewPost => 'Community Posts',
      NotificationKind.reported => 'Reported',
      NotificationKind.verificationRejected => 'Verification Rejected',
      NotificationKind.system => 'Updates',
      NotificationKind.other => 'Activity',
    };
  }

  static bool isHighPriorityCommunityNotification(
    NotificationItem notification,
  ) {
    return switch (resolveKind(notification)) {
      NotificationKind.joinCommunity ||
      NotificationKind.communityInvite ||
      NotificationKind.communityJoinApproved ||
      NotificationKind.communityPendingPost ||
      NotificationKind.communityPostApproved ||
      NotificationKind.communityPostRejected => true,
      NotificationKind.communityJoinDeclined ||
      NotificationKind.communityNewPost => false,
      _ => false,
    };
  }

  static String reactionLabel(NotificationItem notification) {
    final normalized = notification.reaction?.name.trim().toLowerCase() ?? '';
    return switch (normalized) {
      'like' => 'Like',
      'love' => 'Love',
      'haha' || 'funny' => 'Haha',
      'wow' => 'Wow',
      'sad' => 'Sad',
      'angry' => 'Angry',
      _ =>
        normalized.isEmpty
            ? 'Reaction'
            : '${normalized[0].toUpperCase()}${normalized.substring(1)}',
    };
  }

  static String reactionEmoji(NotificationItem notification) {
    final fromPayload = notification.reaction?.emoji?.trim() ?? '';
    if (fromPayload.isNotEmpty) return fromPayload;

    final normalized = notification.reaction?.name.trim().toLowerCase() ?? '';
    return switch (normalized) {
      'like' => '👍',
      'love' => '❤️',
      'haha' || 'funny' => '😂',
      'wow' => '😮',
      'sad' => '😢',
      'angry' => '😡',
      _ => '💬',
    };
  }

  static String buildPrimaryText(NotificationItem notification) {
    final kind = resolveKind(notification);

    if (kind == NotificationKind.verificationRejected) {
      final document = verificationDocumentLabel(notification.metadata?.documentType);
      return document == null
          ? 'Your verification document was rejected'
          : 'Your $document was rejected';
    }

    if (kind == NotificationKind.reported) {
      // For "reported" notifications the plain line should read as what
      // got reported (the original post/comment content) — the admin's
      // note goes in the highlighted box instead, via buildPreviewText.
      final preview = notification.content?.preview?.trim() ?? '';
      if (preview.isNotEmpty) {
        return preview;
      }
      // No content preview available (e.g. the content is already gone) —
      // fall through to the normal displayText/message handling below so
      // the admin's note still shows somewhere rather than a blank line.
    }

    final actorSummary = buildActorSummary(notification);
    if (_isCommunityKind(kind)) {
      return switch (kind) {
        NotificationKind.joinCommunity => _buildCommunityJoinPrimaryText(
          actorSummary,
          notification,
        ),
        NotificationKind.communityInvite => _buildCommunityInvitePrimaryText(
          actorSummary,
          notification,
        ),
        NotificationKind.communityJoinApproved =>
          _buildCommunityJoinApprovedPrimaryText(notification),
        NotificationKind.communityJoinDeclined =>
          _buildCommunityJoinDeclinedPrimaryText(notification),
        NotificationKind.communityPendingPost =>
          _buildCommunityPendingPostPrimaryText(actorSummary, notification),
        NotificationKind.communityPostApproved =>
          _buildCommunityPostApprovedPrimaryText(notification),
        NotificationKind.communityPostRejected =>
          _buildCommunityPostRejectedPrimaryText(notification),
        NotificationKind.communityNewPost =>
          _buildCommunityNewPostPrimaryText(actorSummary, notification),
        _ => '',
      };
    }

    final displayText = notification.displayText.trim();
    if (displayText.isNotEmpty) {
      return displayText;
    }

    final message = notification.message.trim();
    if (message.isNotEmpty) {
      return message;
    }

    return switch (kind) {
      NotificationKind.reaction => _buildReactionPrimaryText(
        actorSummary,
        notification,
      ),
      NotificationKind.comment => '$actorSummary commented on your post',
      NotificationKind.mention => '$actorSummary mentioned you',
      NotificationKind.follow => '$actorSummary followed you',
      NotificationKind.share => '$actorSummary shared your post',
      NotificationKind.joinCommunity => _buildCommunityJoinPrimaryText(
        actorSummary,
        notification,
      ),
      NotificationKind.communityInvite => _buildCommunityInvitePrimaryText(
        actorSummary,
        notification,
      ),
      NotificationKind.communityJoinApproved =>
        _buildCommunityJoinApprovedPrimaryText(notification),
      NotificationKind.communityJoinDeclined =>
        _buildCommunityJoinDeclinedPrimaryText(notification),
      NotificationKind.communityPendingPost =>
        _buildCommunityPendingPostPrimaryText(actorSummary, notification),
      NotificationKind.communityPostApproved =>
        _buildCommunityPostApprovedPrimaryText(notification),
      NotificationKind.communityPostRejected =>
        _buildCommunityPostRejectedPrimaryText(notification),
      NotificationKind.communityNewPost =>
        _buildCommunityNewPostPrimaryText(actorSummary, notification),
      // In practice unreachable: the backend always sends a non-empty
      // message/displayText (the admin's note, or a fallback sentence) for
      // "report"/"report_resolved" notifications, so this only exists to
      // keep the switch exhaustive.
      NotificationKind.reported => 'Your content was reported',
      NotificationKind.verificationRejected =>
        'Your verification document was rejected',
      NotificationKind.system => 'You have a new update',
      NotificationKind.other => '$actorSummary interacted with your content',
    };
  }

  static bool _isCommunityKind(NotificationKind kind) {
    return switch (kind) {
      NotificationKind.joinCommunity ||
      NotificationKind.communityInvite ||
      NotificationKind.communityJoinApproved ||
      NotificationKind.communityJoinDeclined ||
      NotificationKind.communityPendingPost ||
      NotificationKind.communityPostApproved ||
      NotificationKind.communityPostRejected ||
      NotificationKind.communityNewPost => true,
      _ => false,
    };
  }

  static String buildReactionActionText(
    NotificationItem notification, {
    required String postTarget,
    required String commentTarget,
    required String defaultTarget,
  }) {
    final contentType = notification.content?.type.toLowerCase().trim() ?? '';
    final target =
        contentType.contains('post')
            ? postTarget
            : contentType.contains('comment')
            ? commentTarget
            : notification.content?.postId?.trim().isNotEmpty == true
            ? postTarget
            : defaultTarget;

    final normalized = notification.reaction?.name.trim().toLowerCase() ?? '';
    return switch (normalized) {
      'like' => 'liked $target',
      'love' => 'loved $target',
      'haha' || 'funny' => 'reacted with Haha to $target',
      'wow' => 'reacted with Wow to $target',
      'sad' => 'reacted with Sad to $target',
      'angry' => 'reacted with Angry to $target',
      _ => 'reacted to $target',
    };
  }

  static String buildPreviewText(NotificationItem notification) {
    if (resolveKind(notification) == NotificationKind.verificationRejected) {
      final displayText = notification.displayText.trim();
      if (displayText.isNotEmpty) return displayText;
      final message = notification.message.trim();
      if (message.isNotEmpty) return message;
      return 'Open My Documents to upload a replacement.';
    }

    if (resolveKind(notification) == NotificationKind.reported) {
      // Mirrors buildPrimaryText's swap above: the admin's note (sent
      // verbatim as displayText/message) belongs in the highlighted box
      // for reported notifications, not the plain line.
      final preview = notification.content?.preview?.trim() ?? '';
      if (preview.isEmpty) {
        // buildPrimaryText had no content preview to swap in, so it fell
        // back to showing the note as the plain line instead — don't
        // repeat the same text again here in the box.
        return '';
      }
      final displayText = notification.displayText.trim();
      if (displayText.isNotEmpty) {
        return displayText;
      }
      final message = notification.message.trim();
      if (message.isNotEmpty) {
        return message;
      }
      return '';
    }

    final preview = notification.content?.preview?.trim() ?? '';
    if (preview.isNotEmpty) {
      return preview;
    }
    return '';
  }

  static String? verificationDocumentLabel(String? documentType) {
    return switch (documentType?.trim().toLowerCase()) {
      'passport' => 'passport',
      'identification_card_1' => 'Identification Card 1',
      'identification_card_2' => 'Identification Card 2',
      'video_selfie' => 'video selfie',
      _ => null,
    };
  }

  static String buildActorSummary(NotificationItem notification) {
    final primaryActor = notification.actor.fullName.trim();
    final actorName = primaryActor.isNotEmpty ? primaryActor : 'Someone';
    if (notification.actorCount <= 1) {
      return actorName;
    }
    final othersCount = notification.actorCount - 1;
    if (othersCount <= 0) return actorName;
    return '$actorName and $othersCount others';
  }

  static bool isToday(NotificationItem notification, {DateTime? now}) {
    final referenceTime = now ?? DateTime.now();
    final createdAt = parseCreatedAt(notification.createdAt);
    if (createdAt != null) {
      return createdAt.year == referenceTime.year &&
          createdAt.month == referenceTime.month &&
          createdAt.day == referenceTime.day;
    }

    return _isTodayFromRelativeTime(notification.relativeTime);
  }

  static DateTime? parseCreatedAt(String rawValue) {
    final raw = rawValue.trim();
    if (raw.isEmpty) return null;

    final epochMillis = int.tryParse(raw);
    if (epochMillis != null && epochMillis > 0) {
      return DateTime.fromMillisecondsSinceEpoch(epochMillis).toLocal();
    }

    return DateTime.tryParse(raw)?.toLocal();
  }

  static List<NotificationTypeSection> _buildTypeSections(
    List<NotificationItem> notifications,
  ) {
    final byKind = <NotificationKind, List<NotificationItem>>{};
    for (final notification in notifications) {
      final kind = resolveKind(notification);
      byKind.putIfAbsent(kind, () => <NotificationItem>[]).add(notification);
    }

    return _kindOrder
        .map(
          (kind) => NotificationTypeSection(
            kind: kind,
            notifications: byKind[kind] ?? const <NotificationItem>[],
          ),
        )
        .where((section) => section.notifications.isNotEmpty)
        .toList();
  }

  static bool _isTodayFromRelativeTime(String rawRelativeTime) {
    final relativeTime = rawRelativeTime.trim().toLowerCase();
    if (relativeTime.isEmpty) return false;

    if (relativeTime.contains('just now') ||
        relativeTime == 'now' ||
        relativeTime == 'today') {
      return true;
    }

    final compactMatch = RegExp(
      r'^\d+\s*(s|sec|secs|second|seconds|m|min|mins|minute|minutes|h|hr|hrs|hour|hours)\s*ago?$',
    ).hasMatch(relativeTime);
    if (compactMatch) return true;

    return false;
  }

  static String _buildReactionPrimaryText(
    String actorSummary,
    NotificationItem notification,
  ) {
    final action = buildReactionActionText(
      notification,
      postTarget: 'your post',
      commentTarget: 'your comment',
      defaultTarget: 'your content',
    );
    return '$actorSummary $action';
  }

  static String _buildCommunityJoinPrimaryText(
    String actorSummary,
    NotificationItem notification,
  ) {
    final communityName = notification.content?.preview?.trim();
    if (communityName != null && communityName.isNotEmpty) {
      return '$actorSummary requested to join your $communityName';
    }
    return '$actorSummary requested to join your community';
  }

  static String _buildCommunityInvitePrimaryText(
    String actorSummary,
    NotificationItem notification,
  ) {
    final communityName = notification.content?.preview?.trim();
    if (communityName != null && communityName.isNotEmpty) {
      return '$actorSummary invited you to $communityName';
    }
    return '$actorSummary invited you to a community';
  }

  static String _buildCommunityJoinApprovedPrimaryText(
    NotificationItem notification,
  ) {
    final communityName = notification.content?.preview?.trim();
    if (communityName != null && communityName.isNotEmpty) {
      return 'Your request to join $communityName was approved';
    }
    return 'Your community join request was approved';
  }

  static String _buildCommunityJoinDeclinedPrimaryText(
    NotificationItem notification,
  ) {
    final communityName = notification.content?.preview?.trim();
    if (communityName != null && communityName.isNotEmpty) {
      return 'Your request to join $communityName was declined';
    }
    return 'Your community join request was declined';
  }

  static String _buildCommunityPendingPostPrimaryText(
    String actorSummary,
    NotificationItem notification,
  ) {
    final communityName = notification.content?.preview?.trim();
    if (communityName != null && communityName.isNotEmpty) {
      return '$actorSummary submitted a post for approval in $communityName';
    }
    return '$actorSummary submitted a community post for approval';
  }

  static String _buildCommunityPostApprovedPrimaryText(
    NotificationItem notification,
  ) {
    final communityName = notification.content?.preview?.trim();
    if (communityName != null && communityName.isNotEmpty) {
      return 'Your post in $communityName is now visible';
    }
    return 'Your community post is now visible';
  }

  static String _buildCommunityPostRejectedPrimaryText(
    NotificationItem notification,
  ) {
    final communityName = notification.content?.preview?.trim();
    if (communityName != null && communityName.isNotEmpty) {
      return 'Your post in $communityName was rejected';
    }
    return 'Your community post was rejected';
  }

  static String _buildCommunityNewPostPrimaryText(
    String actorSummary,
    NotificationItem notification,
  ) {
    final communityName = notification.content?.preview?.trim();
    if (communityName != null && communityName.isNotEmpty) {
      return '$actorSummary posted in $communityName';
    }
    return '$actorSummary posted in a community';
  }

  static DateTime _resolveSortDate(
    NotificationItem notification,
    DateTime referenceTime,
  ) {
    final createdAt = parseCreatedAt(notification.createdAt);
    if (createdAt != null) return createdAt;

    final relativeDate = _parseRelativeDateTime(
      notification.relativeTime,
      referenceTime,
    );
    if (relativeDate != null) return relativeDate;

    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  static DateTime? _parseRelativeDateTime(
    String rawRelativeTime,
    DateTime referenceTime,
  ) {
    final relativeTime = rawRelativeTime.trim().toLowerCase();
    if (relativeTime.isEmpty) return null;

    if (relativeTime == 'now' || relativeTime == 'just now') {
      return referenceTime;
    }

    if (relativeTime == 'today') {
      return DateTime(
        referenceTime.year,
        referenceTime.month,
        referenceTime.day,
        23,
        59,
        59,
      );
    }

    if (relativeTime == 'yesterday') {
      return DateTime(
        referenceTime.year,
        referenceTime.month,
        referenceTime.day,
      ).subtract(const Duration(seconds: 1));
    }

    final match = RegExp(
      r'^(\d+)\s*(s|sec|secs|second|seconds|m|min|mins|minute|minutes|h|hr|hrs|hour|hours|d|day|days|w|wk|wks|week|weeks)\s*ago?$',
    ).firstMatch(relativeTime);
    if (match == null) return null;

    final amount = int.tryParse(match.group(1) ?? '');
    final unit = match.group(2) ?? '';
    if (amount == null || amount < 0) return null;

    if (unit.startsWith('s')) {
      return referenceTime.subtract(Duration(seconds: amount));
    }
    if (unit.startsWith('m')) {
      return referenceTime.subtract(Duration(minutes: amount));
    }
    if (unit.startsWith('h')) {
      return referenceTime.subtract(Duration(hours: amount));
    }
    if (unit.startsWith('d')) {
      return referenceTime.subtract(Duration(days: amount));
    }
    return referenceTime.subtract(Duration(days: amount * 7));
  }

  static bool _containsAny(String value, List<String> tokens) {
    for (final token in tokens) {
      if (value.contains(token)) {
        return true;
      }
    }
    return false;
  }
}
