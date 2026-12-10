import 'package:veryfyd/shared/widgets/account_display_name.dart';
import 'post_author_name.dart';
import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';
import 'package:veryfyd/shared/widgets/uniform_media_container.dart';
import '../models/post_model.dart';

class EmbeddedSharedPostCard extends StatelessWidget {
  static const double _sharedMediaScale = 1.4;
  final SharedPost? sharedPost;
  final VoidCallback? onTap;
  final List<VideoFeedItem> feedVideoItems;
  final bool hydrateVideoFeedWithGlobalPosts;

  const EmbeddedSharedPostCard({
    super.key,
    required this.sharedPost,
    this.onTap,
    this.feedVideoItems = const [],
    this.hydrateVideoFeedWithGlobalPosts = true,
  });

  @override
  Widget build(BuildContext context) {
    if (sharedPost == null || _isDeletedPost(sharedPost!)) {
      return _buildUnavailableFallback(context);
    }

    final card = _buildEmbeddedCard(context, sharedPost!);
    if (onTap != null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: card,
      );
    }
    return card;
  }

  bool _isDeletedPost(SharedPost post) {
    return post.id.isEmpty && post.author.id.isEmpty;
  }

  Widget _buildUnavailableFallback(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context).withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.getTextSecondary(context).withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            color: AppColors.getTextSecondary(context),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'This post is no longer available',
              style: TextStyle(
                color: AppColors.getTextSecondary(context),
                fontSize: 13,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmbeddedCard(BuildContext context, SharedPost post) {
    final hasImages = post.images.isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context).withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.getTextSecondary(context).withValues(alpha: 0.15),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!hasImages) _buildEmbeddedHeader(context, post),
          if (post.content.isNotEmpty && !hasImages)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(
                post.content,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.getTextPrimary(context),
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ),
          if (hasImages) _buildEmbeddedImages(context, post),
        ],
      ),
    );
  }

  Widget _buildEmbeddedHeader(BuildContext context, SharedPost post) {
    final profilePicFileId = post.author.profile.profilePic;
    final initial =
        post.author.firstName.isNotEmpty
            ? post.author.firstName[0].toUpperCase()
            : '?';

    final authorInfo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PostAuthorName(
          authorId: post.author.id,
          hasBadge: post.author.profile.hasBadge,
          name: AccountDisplayName(
            realName: post.author.fullName,
            nickname: post.author.profile.userName,
            useNickname: post.author.profile.useNickname,
            authorId: post.author.id,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Text(
          _formatTimestamp(post.publishedAt),
          style: TextStyle(
            color: AppColors.getTextSecondary(context),
            fontSize: 10,
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Row(
        children: [
          CircularProfilePicture(
            imageUrl: profilePicFileId,
            radius: 14,
            useAppImage: true,
            containerName: 'user',
            backgroundColor: Colors.grey.shade300,
            fallbackChild: Text(
              initial,
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: authorInfo),
        ],
      ),
    );
  }

  Widget _buildEmbeddedImages(BuildContext context, SharedPost post) {
    final sharedVideoHeight = _scaleSharedMediaSize(220);
    final sharedSingleImageHeight = _scaleSharedMediaSize(160);
    final sharedMultiImageSize = _scaleSharedMediaSize(120);
    final hasVideoMedia = post.images.any(
      (media) =>
          VideoStreamSupport.isVideoLikeMediaReference(media.toLowerCase()),
    );

    if (hasVideoMedia) {
      final media = ClipRRect(
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(11),
          bottomRight: Radius.circular(11),
        ),
        child: Stack(
          children: [
            IgnorePointer(
              ignoring: onTap != null,
              child: UniformMediaContainer(
                imageFileIds: post.images,
                feedVideoItems: feedVideoItems,
                hydrateVideoFeedWithGlobalPosts:
                    hydrateVideoFeedWithGlobalPosts,
                preferFullscreenImageViewer: false,
                containerName: 'user',
                content: post.content,
                enableFullscreenView: true,
                postId: post.id,
                initialReactionCount: post.totalPostReactions,
                initialCommentCount: post.commentsCount,
                initialShareCount: post.shareCount,
                isVerifiedUser: false,
                authorId: post.author.id,
                authorName: post.author.fullName,
                authorUsername: post.author.profile.userName,
                authorUseNickname: post.author.profile.useNickname,
                authorProfilePicFileId: post.author.profile.profilePic,
                authorUserLevel: post.author.userLevel,
                hasTopRightOptionsMenu: false,
                preserveVideoAspectRatio: post.images.length == 1,
                autoplayVisibilityThreshold: 0.12,
                padding: EdgeInsets.zero,
                mediaHeight: sharedVideoHeight,
              ),
            ),
            _buildMediaReadabilityFade(),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: _buildMediaOverlay(post),
            ),
          ],
        ),
      );

      return media;
    }

    if (post.images.length == 1) {
      return ClipRRect(
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(11),
          bottomRight: Radius.circular(11),
        ),
        child: SizedBox(
          height: sharedSingleImageHeight,
          width: double.infinity,
          child: Stack(
            children: [
              Positioned.fill(
                child: AppImage(
                  containerName: 'user',
                  fileId: post.images.first,
                  fit: BoxFit.cover,
                  enableFullscreenView: false,
                  noImageUrl: 'assets/images/no-profile-pic.png',
                ),
              ),
              _buildMediaReadabilityFade(),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: _buildMediaOverlay(post),
              ),
            ],
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: const BorderRadius.only(
        bottomLeft: Radius.circular(11),
        bottomRight: Radius.circular(11),
      ),
      child: SizedBox(
        height: sharedMultiImageSize,
        child: Stack(
          children: [
            IgnorePointer(
              ignoring: onTap != null,
              child: ListView.builder(
                // Under a list with a PageStorageKey (the search results) a
                // scroll view without a key of its own takes the offset of the
                // list.
                key: PageStorageKey<String>('shared-strip-${post.id}'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: post.images.length > 4 ? 4 : post.images.length,
                itemBuilder: (context, index) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: sharedMultiImageSize,
                        child: AppImage(
                          containerName: 'user',
                          fileId: post.images[index],
                          fit: BoxFit.cover,
                          enableFullscreenView: false,
                          noImageUrl: 'assets/images/no-profile-pic.png',
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            _buildMediaReadabilityFade(),
            Positioned(
              left: 18,
              right: 18,
              bottom: 12,
              child: _buildMediaOverlay(post, compact: true),
            ),
          ],
        ),
      ),
    );
  }

  double _scaleSharedMediaSize(double baseSize) => baseSize * _sharedMediaScale;

  Widget _buildMediaReadabilityFade() {
    return const Positioned.fill(
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.fromRGBO(0, 0, 0, 0.0),
                Color.fromRGBO(0, 0, 0, 0.0),
                Color.fromRGBO(0, 0, 0, 0.46),
              ],
              stops: [0.0, 0.55, 1.0],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMediaOverlay(SharedPost post, {bool compact = false}) {
    final hasContent = post.content.trim().isNotEmpty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildMediaOverlayIdentity(post),
        if (hasContent) ...[
          const SizedBox(height: 8),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 10,
              vertical: compact ? 6 : 8,
            ),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.42),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              post.content,
              maxLines: compact ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.96),
                fontSize: compact ? 11 : 12,
                fontWeight: FontWeight.w500,
                height: 1.25,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMediaOverlayIdentity(SharedPost post) {
    final initial =
        post.author.firstName.isNotEmpty
            ? post.author.firstName[0].toUpperCase()
            : '?';

    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(999),
        boxShadow: const [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, 0.28),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.6),
            ),
            child: CircularProfilePicture(
              imageUrl: post.author.profile.profilePic,
              radius: 15,
              useAppImage: true,
              containerName: 'user',
              backgroundColor: Colors.grey.shade300,
              fallbackChild: Text(
                initial,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PostAuthorName(
                  authorId: post.author.id,
                  hasBadge: post.author.profile.hasBadge,
                  name: AccountDisplayName(
                    realName: post.author.fullName,
                    nickname: post.author.profile.userName,
                    useNickname: post.author.profile.useNickname,
                    authorId: post.author.id,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  _formatTimestamp(post.publishedAt),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 9,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inMinutes < 1) return 'just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes}m ago';
    if (difference.inHours < 24) return '${difference.inHours}h ago';
    if (difference.inDays < 7) return '${difference.inDays}d ago';
    if (difference.inDays < 30) {
      return '${(difference.inDays / 7).floor()}w ago';
    }
    return '${dateTime.day}/${dateTime.month}/${dateTime.year}';
  }
}
