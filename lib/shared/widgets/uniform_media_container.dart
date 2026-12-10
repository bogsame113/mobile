import 'package:flutter/material.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';
import 'package:veryfyd/shared/widgets/facebook_style_media_container.dart';

/// Uniform media container for consistent post image display
/// Now uses Facebook-style display for better user experience
/// Provides consistent dimensions while preserving aspect ratios in fullscreen
class UniformMediaContainer extends StatelessWidget {
  final List<String> imageFileIds;
  final List<VideoFeedItem> feedVideoItems;
  final bool hydrateVideoFeedWithGlobalPosts;
  final bool preferFullscreenImageViewer;
  final String containerName;
  final String? content;
  final bool enableFullscreenView;
  final String? postId;
  final String? groupId;
  final String? initialReactionId;
  final int initialReactionCount;
  final int initialCommentCount;
  final int initialShareCount;
  final int initialViewCount;
  final bool isVerifiedUser;
  final String? authorId;
  final String? authorName;
  final String? authorUsername;
  final bool authorUseNickname;
  final String? authorProfilePicFileId;
  final int? authorUserLevel;
  final bool hasTopRightOptionsMenu;
  final bool useFacebookStyle;
  final bool preserveVideoAspectRatio;
  final double autoplayVisibilityThreshold;
  final EdgeInsetsGeometry padding;
  final double mediaHeight;
  final bool showWholeMedia;
  final ValueChanged<double>? onVideoAspect;

  const UniformMediaContainer({
    super.key,
    required this.imageFileIds,
    this.feedVideoItems = const [],
    this.hydrateVideoFeedWithGlobalPosts = true,
    this.preferFullscreenImageViewer = false,
    this.containerName = 'user',
    this.content,
    this.enableFullscreenView = true,
    this.postId,
    this.groupId,
    this.initialReactionId,
    this.initialReactionCount = 0,
    this.initialCommentCount = 0,
    this.initialShareCount = 0,
    this.initialViewCount = 0,
    this.isVerifiedUser = false,
    this.authorId,
    this.authorName,
    this.authorUsername,
    this.authorUseNickname = false,
    this.authorProfilePicFileId,
    this.authorUserLevel,
    this.hasTopRightOptionsMenu = false,
    this.useFacebookStyle = true, // Default to Facebook-style for new behavior
    this.preserveVideoAspectRatio = false,
    this.autoplayVisibilityThreshold = 0.6,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    this.mediaHeight = 400.0,
    this.showWholeMedia = false,
    this.onVideoAspect,
  });

  // Constants for uniform sizing
  static const double singleImageHeight = 300.0;
  static const double doubleImageHeight = 200.0;
  static const double multipleImageHeight = 300.0;
  static const double multipleImageWidth = 300.0;
  static const double borderRadius = 12.0;

  @override
  Widget build(BuildContext context) {
    if (imageFileIds.isEmpty) {
      return const SizedBox.shrink();
    }

    // Use Facebook-style display if enabled
    if (useFacebookStyle) {
      return FacebookStyleMediaContainer(
        imageFileIds: imageFileIds,
        feedVideoItems: feedVideoItems,
        hydrateVideoFeedWithGlobalPosts: hydrateVideoFeedWithGlobalPosts,
        preferFullscreenImageViewer: preferFullscreenImageViewer,
        containerName: containerName,
        content: content,
        enableFullscreenView: enableFullscreenView,
        postId: postId,
        groupId: groupId,
        initialReactionId: initialReactionId,
        initialReactionCount: initialReactionCount,
        initialCommentCount: initialCommentCount,
        initialShareCount: initialShareCount,
        initialViewCount: initialViewCount,
        isVerifiedUser: isVerifiedUser,
        authorId: authorId,
        authorName: authorName,
        authorUsername: authorUsername,
        authorUseNickname: authorUseNickname,
        authorProfilePicFileId: authorProfilePicFileId,
        authorUserLevel: authorUserLevel,
        hasTopRightOptionsMenu: hasTopRightOptionsMenu,
        preserveVideoAspectRatio: preserveVideoAspectRatio,
        autoplayVisibilityThreshold: autoplayVisibilityThreshold,
        padding: padding,
        mediaHeight: mediaHeight,
        showWholeMedia: showWholeMedia,
        onVideoAspect: onVideoAspect,
      );
    }

    // Fallback to legacy uniform layout
    return Padding(padding: padding, child: _buildMediaLayout());
  }

  Widget _buildMediaLayout() {
    final imageCount = imageFileIds.length;

    switch (imageCount) {
      case 1:
        return _buildSingleImage();
      case 2:
        return _buildTwoImages();
      default:
        return _buildMultipleImages();
    }
  }

  Widget _buildSingleImage() {
    return SizedBox(
      height: singleImageHeight,
      width: double.infinity,
      child: AppImage(
        containerName: containerName,
        fileId: imageFileIds.first,
        width: double.infinity,
        height: singleImageHeight,
        fit: BoxFit.cover, // Use cover for uniform appearance
        shape: ImageShape.roundedRect,
        borderRadius: borderRadius,
        placeholder: Container(
          width: double.infinity,
          height: singleImageHeight,
          color: Colors.grey[200],
          child: const Center(child: CircularProgressIndicator()),
        ),
        errorWidget: Container(
          width: double.infinity,
          height: singleImageHeight,
          color: Colors.grey[200],
          child: const Icon(Icons.broken_image, size: 40),
        ),
        allImageFileIds: imageFileIds,
        imageIndex: 0,
        content: content,
        fullscreenPostId: postId,
        fullscreenInitialReactionId: initialReactionId,
        fullscreenInitialReactionCount: initialReactionCount,
        fullscreenInitialCommentCount: initialCommentCount,
        fullscreenInitialShareCount: initialShareCount,
        fullscreenInitialViewCount: initialViewCount,
        fullscreenIsVerifiedUser: isVerifiedUser,
        fullscreenAuthorId: authorId,
        fullscreenAuthorName: authorName,
        fullscreenAuthorUsername: authorUsername,
        fullscreenAuthorUseNickname: authorUseNickname,
        fullscreenAuthorProfilePicFileId: authorProfilePicFileId,
        fullscreenAuthorUserLevel: authorUserLevel,
        useMetadataAspectRatio: false, // Disable for uniform sizing
        enableFullscreenView: enableFullscreenView,
        preserveAspectRatioInFullscreen:
            true, // Preserve aspect ratio in fullscreen
      ),
    );
  }

  Widget _buildTwoImages() {
    return Row(
      children:
          imageFileIds.asMap().entries.map((entry) {
            final index = entry.key;
            final imageId = entry.value;
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  left: index == 0 ? 0 : 4,
                  right: index == imageFileIds.length - 1 ? 0 : 4,
                ),
                child: SizedBox(
                  height: doubleImageHeight,
                  child: AppImage(
                    containerName: containerName,
                    fileId: imageId,
                    width: double.infinity,
                    height: doubleImageHeight,
                    fit: BoxFit.cover, // Use cover for uniform appearance
                    shape: ImageShape.roundedRect,
                    borderRadius: borderRadius,
                    placeholder: Container(
                      width: double.infinity,
                      height: doubleImageHeight,
                      color: Colors.grey[200],
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                    errorWidget: Container(
                      width: double.infinity,
                      height: doubleImageHeight,
                      color: Colors.grey[200],
                      child: const Icon(Icons.broken_image, size: 40),
                    ),
                    allImageFileIds: imageFileIds,
                    imageIndex: index,
                    content: content,
                    fullscreenPostId: postId,
                    fullscreenInitialReactionId: initialReactionId,
                    fullscreenInitialReactionCount: initialReactionCount,
                    fullscreenInitialCommentCount: initialCommentCount,
                    fullscreenInitialShareCount: initialShareCount,
                    fullscreenInitialViewCount: initialViewCount,
                    fullscreenIsVerifiedUser: isVerifiedUser,
                    fullscreenAuthorId: authorId,
                    fullscreenAuthorName: authorName,
                    fullscreenAuthorUsername: authorUsername,
                    fullscreenAuthorUseNickname: authorUseNickname,
                    fullscreenAuthorProfilePicFileId: authorProfilePicFileId,
                    fullscreenAuthorUserLevel: authorUserLevel,
                    useMetadataAspectRatio: false, // Disable for uniform sizing
                    enableFullscreenView: enableFullscreenView,
                    preserveAspectRatioInFullscreen:
                        true, // Preserve aspect ratio in fullscreen
                  ),
                ),
              ),
            );
          }).toList(),
    );
  }

  Widget _buildMultipleImages() {
    return Stack(
      children: [
        SizedBox(
          height: multipleImageHeight,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: imageFileIds.length,
            addAutomaticKeepAlives: false,
            addRepaintBoundaries: true,
            cacheExtent: 400.0,
            itemBuilder: (context, index) {
              final imageId = imageFileIds[index];
              return Padding(
                padding: EdgeInsets.only(
                  right: index < imageFileIds.length - 1 ? 8.0 : 0,
                ),
                child: SizedBox(
                  width: multipleImageWidth,
                  height: multipleImageHeight,
                  child: AppImage(
                    containerName: containerName,
                    fileId: imageId,
                    width: multipleImageWidth,
                    height: multipleImageHeight,
                    fit: BoxFit.cover, // Use cover for uniform appearance
                    shape: ImageShape.roundedRect,
                    borderRadius: borderRadius,
                    placeholder: Container(
                      width: multipleImageWidth,
                      height: multipleImageHeight,
                      color: Colors.grey[200],
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                    errorWidget: Container(
                      width: multipleImageWidth,
                      height: multipleImageHeight,
                      color: Colors.grey[200],
                      child: const Icon(Icons.broken_image, size: 40),
                    ),
                    allImageFileIds: imageFileIds,
                    imageIndex: index,
                    content: content,
                    fullscreenPostId: postId,
                    fullscreenInitialReactionId: initialReactionId,
                    fullscreenInitialReactionCount: initialReactionCount,
                    fullscreenInitialCommentCount: initialCommentCount,
                    fullscreenInitialShareCount: initialShareCount,
                    fullscreenInitialViewCount: initialViewCount,
                    fullscreenIsVerifiedUser: isVerifiedUser,
                    fullscreenAuthorId: authorId,
                    fullscreenAuthorName: authorName,
                    fullscreenAuthorUsername: authorUsername,
                    fullscreenAuthorUseNickname: authorUseNickname,
                    fullscreenAuthorProfilePicFileId: authorProfilePicFileId,
                    fullscreenAuthorUserLevel: authorUserLevel,
                    useMetadataAspectRatio: false, // Disable for uniform sizing
                    enableFullscreenView: enableFullscreenView,
                    preserveAspectRatioInFullscreen:
                        true, // Preserve aspect ratio in fullscreen
                  ),
                ),
              );
            },
          ),
        ),
        if (imageFileIds.length > 1)
          Positioned(
            right: 8,
            top: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.photo_library_outlined,
                    color: Colors.white,
                    size: 16,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${imageFileIds.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
