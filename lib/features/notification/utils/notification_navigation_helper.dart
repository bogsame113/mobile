import 'package:veryfyd/features/comment/repositories/comment_repository.dart';

import '../models/notification_model.dart';
import 'notification_presentation_helper.dart';

class NotificationNavigationTarget {
  final String postId;
  final String? focusCommentId;
  final String? focusReplyId;

  const NotificationNavigationTarget({
    required this.postId,
    this.focusCommentId,
    this.focusReplyId,
  });
}

class NotificationNavigationHelper {
  NotificationNavigationHelper({CommentRepository? commentRepository})
    : _commentRepository = commentRepository ?? CommentRepository();

  final CommentRepository _commentRepository;

  static bool isMentionNotification(NotificationItem notification) {
    final type = notification.type.toLowerCase();
    final contentType = notification.content?.type.toLowerCase() ?? '';
    final text =
        '${notification.message} ${notification.displayText}'.toLowerCase();

    return type.contains('mention') ||
        contentType.contains('mention') ||
        text.contains('mention');
  }

  static bool isCommentNotification(NotificationItem notification) {
    final type = notification.type.toLowerCase();
    final contentType = notification.content?.type.toLowerCase() ?? '';
    final text =
        '${notification.message} ${notification.displayText}'.toLowerCase();

    return type.contains('comment') ||
        contentType.contains('comment') ||
        text.contains('comment');
  }

  static bool opensVerificationDocuments(NotificationItem notification) {
    if (notification.type.trim().toLowerCase() != 'verification_rejected') {
      return false;
    }
    final route = notification.metadata?.route?.trim().toLowerCase();
    return route == null || route.isEmpty || route == 'verification_documents';
  }

  static String? verificationDocumentType(NotificationItem notification) {
    if (!opensVerificationDocuments(notification)) return null;
    return switch (notification.metadata?.documentType?.trim().toLowerCase()) {
      'passport' => 'passport',
      'identification_card_1' => 'identification_card_1',
      'identification_card_2' => 'identification_card_2',
      'video_selfie' => 'video_selfie',
      _ => null,
    };
  }

  static String? extractPostId(NotificationItem notification) {
    final content = notification.content;
    if (content == null) return null;

    final explicitPostId = content.postId?.trim();
    if (explicitPostId != null && explicitPostId.isNotEmpty) {
      return explicitPostId;
    }

    final contentId = content.id.trim();
    if (contentId.isEmpty) return null;

    final contentType = content.type.toLowerCase().trim();
    final notificationType = notification.type.toLowerCase().trim();

    if (contentType.contains('post')) return contentId;
    if (contentType.contains('community') ||
        contentType.contains('group') ||
        contentType.contains('organization')) {
      return null;
    }
    if (notificationType.contains('post') &&
        !contentType.contains('comment') &&
        !contentType.contains('reply')) {
      return contentId;
    }
    return null;
  }

  static String? extractCommunityId(NotificationItem notification) {
    final content = notification.content;
    if (content == null) return null;

    final explicitCommunityId = content.communityId?.trim();
    if (explicitCommunityId != null && explicitCommunityId.isNotEmpty) {
      return explicitCommunityId;
    }

    final contentId = content.id.trim();
    if (contentId.isEmpty) return null;

    final contentType = content.type.toLowerCase().trim();
    final notificationType = notification.type.toLowerCase().trim();

    if (contentType.contains('community') ||
        contentType.contains('group') ||
        contentType.contains('organization')) {
      return contentId;
    }

    if ((notificationType.contains('community') ||
            notificationType.contains('group') ||
            notificationType.contains('organization')) &&
        !contentType.contains('post') &&
        !contentType.contains('comment') &&
        !contentType.contains('reply')) {
      return contentId;
    }

    return null;
  }

  static bool opensCommunityJoinRequests(NotificationItem notification) {
    return NotificationPresentationHelper.resolveKind(notification) ==
        NotificationKind.joinCommunity;
  }

  static bool opensCommunityPendingPosts(NotificationItem notification) {
    return NotificationPresentationHelper.resolveKind(notification) ==
        NotificationKind.communityPendingPost;
  }

  static bool opensMyCommunities(NotificationItem notification) {
    return NotificationPresentationHelper.resolveKind(notification) ==
        NotificationKind.communityInvite;
  }

  static bool opensCommunityDetail(NotificationItem notification) {
    return switch (NotificationPresentationHelper.resolveKind(notification)) {
      NotificationKind.communityJoinApproved ||
      NotificationKind.communityJoinDeclined => true,
      _ => false,
    };
  }

  static String? extractCommentContentId(NotificationItem notification) {
    final content = notification.content;
    if (content == null) return null;

    final contentId = content.id.trim();
    if (contentId.isEmpty) return null;

    final contentType = content.type.toLowerCase().trim();
    if (contentType.contains('post')) return null;

    final notificationType = notification.type.toLowerCase().trim();
    final text =
        '${notification.message} ${notification.displayText}'.toLowerCase();

    final looksLikeCommentContent =
        contentType.contains('comment') || contentType.contains('reply');
    final looksLikeCommentNotification =
        notificationType.contains('comment') ||
        notificationType.contains('reply') ||
        text.contains('comment') ||
        text.contains('reply');

    if (looksLikeCommentContent || looksLikeCommentNotification) {
      return contentId;
    }

    return null;
  }

  Future<NotificationNavigationTarget?> resolveTarget(
    NotificationItem notification,
  ) async {
    final fallbackPostId = extractPostId(notification)?.trim() ?? '';
    final contentCommentId =
        extractCommentContentId(notification)?.trim() ?? '';

    if (contentCommentId.isEmpty) {
      if (fallbackPostId.isEmpty) return null;
      return NotificationNavigationTarget(postId: fallbackPostId);
    }

    try {
      final detailedComment = await _commentRepository.getCommentDetails(
        contentCommentId,
      );

      final resolvedPostId =
          detailedComment.postId.trim().isNotEmpty
              ? detailedComment.postId.trim()
              : fallbackPostId;
      if (resolvedPostId.isEmpty) return null;

      final parentCommentId = detailedComment.parentCommentId?.trim();
      if (parentCommentId != null && parentCommentId.isNotEmpty) {
        return NotificationNavigationTarget(
          postId: resolvedPostId,
          focusCommentId: parentCommentId,
          focusReplyId: detailedComment.id,
        );
      }

      return NotificationNavigationTarget(
        postId: resolvedPostId,
        focusCommentId: detailedComment.id,
      );
    } catch (_) {
      if (fallbackPostId.isEmpty) return null;

      final parentCommentId = notification.content?.parentCommentId?.trim();
      if (parentCommentId != null && parentCommentId.isNotEmpty) {
        return NotificationNavigationTarget(
          postId: fallbackPostId,
          focusCommentId: parentCommentId,
          focusReplyId: contentCommentId,
        );
      }

      return NotificationNavigationTarget(
        postId: fallbackPostId,
        focusCommentId: contentCommentId,
      );
    }
  }
}
