import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:veryfyd/core/api/paged_fetch.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/models/post_privacy.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';
import 'package:veryfyd/shared/widgets/fullscreen_video_player.dart';

class GalleryView extends StatefulWidget {
  final String userId;
  final bool isOwnProfile;
  final bool isConnected;

  const GalleryView({
    super.key,
    required this.userId,
    required this.isOwnProfile,
    required this.isConnected,
  });

  @override
  State<GalleryView> createState() => _GalleryViewState();
}

class _GalleryViewState extends State<GalleryView> {
  static const int _pageSize = 20;
  static const int _maxPages = 10;

  late Future<Map<String, List<Post>>> _postsByMonthFuture;

  @override
  void initState() {
    super.initState();
    _postsByMonthFuture = _fetchAndGroupPostsByMonth();
  }

  Future<Map<String, List<Post>>> _fetchAndGroupPostsByMonth() async {
    try {
      final postRepository = PostRepository();
      // The gallery used to read every post the user ever made, page after
      // page. It reads the latest [_maxPages] pages, and stops as soon as the
      // tab is left.
      final result = await fetchAllPages<Post>(
        maxPages: _maxPages,
        maxItems: _maxPages * _pageSize,
        shouldContinue: () => mounted,
        loadPage: (page) async {
          final response = await postRepository.getPostsByAuthorPaginated(
            widget.userId,
            page: page,
            pageSize: _pageSize,
          );
          return PageData<Post>(
            items: response.items,
            hasNext: response.hasNextPage,
          );
        },
      );
      final allPosts = result.items;

      var postsWithImages = allPosts.where((post) => post.images.isNotEmpty);

      if (!widget.isOwnProfile && !widget.isConnected) {
        postsWithImages = postsWithImages.where(
          (post) => post.privacy == PostPrivacy.public,
        );
      }

      final Map<String, List<Post>> postsByMonth = {};
      for (final post in postsWithImages) {
        final monthKey = DateFormat('MMMM yyyy').format(post.publishedAt);
        if (postsByMonth.containsKey(monthKey)) {
          postsByMonth[monthKey]!.add(post);
        } else {
          postsByMonth[monthKey] = [post];
        }
      }

      return postsByMonth;
    } catch (e) {
      rethrow;
    }
  }

  List<VideoFeedItem> _collectVideoFeedItems(List<Post> posts) {
    final feedItems = <VideoFeedItem>[];
    final seen = <String>{};

    for (final post in posts) {
      final authorId = post.author.id.trim();
      final authorFullName = post.author.fullName.trim();
      final authorProfilePicFileId = post.author.profile.profilePic.trim();

      for (final mediaEntry in post.images) {
        final videoId = _extractVideoFileId(mediaEntry);
        if (videoId == null) continue;
        if (!seen.add(videoId)) continue;

        feedItems.add(
          VideoFeedItem(
            fileId: videoId,
            postId: post.id.trim().isEmpty ? null : post.id.trim(),
            authorId: authorId.isEmpty ? null : authorId,
            authorFullName: authorFullName.isEmpty ? null : authorFullName,
            authorNickname: post.author.profile.userName,
            authorUseNickname: post.author.profile.useNickname,
            authorProfilePicFileId:
                authorProfilePicFileId.isEmpty ? null : authorProfilePicFileId,
            authorUserLevel: post.author.userLevel,
            postContent:
                post.content.trim().isEmpty ? null : post.content.trim(),
            commentCount: post.commentsCount,
            shareCount: post.shareCount,
            viewCount: post.viewCount,
          ),
        );
      }
    }

    return feedItems;
  }

  String? _extractVideoFileId(String mediaEntry) {
    final trimmed = mediaEntry.trim();
    if (trimmed.isEmpty) return null;

    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final mediaType =
            (decoded['type'] ??
                    decoded['content_type'] ??
                    decoded['contentType'] ??
                    decoded['media_type'] ??
                    decoded['mediaType'] ??
                    decoded['mime_type'] ??
                    decoded['mimeType'])
                ?.toString()
                .toLowerCase();
        final mediaId =
            (decoded['id'] ?? decoded['fileId'] ?? decoded['file_id'])
                ?.toString()
                .trim();
        if (mediaType != null &&
            mediaType.contains('video') &&
            mediaId != null &&
            mediaId.isNotEmpty) {
          return mediaId;
        }
      }
    } catch (_) {
      // Handle non-JSON media strings below.
    }

    final lower = trimmed.toLowerCase();
    final isVideoLike = VideoStreamSupport.isVideoLikeMediaReference(lower);
    if (!isVideoLike) return null;

    final idMatch = RegExp(
      r'''(?:"id"|'id'|\bid\b|file_id|fileId)\s*[:=]\s*["']?([^,"'}\s]+)''',
    ).firstMatch(trimmed);

    final extractedId = idMatch?.group(1)?.trim();
    if (extractedId != null && extractedId.isNotEmpty) {
      return extractedId;
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }

    return null;
  }

  Future<void> _openGalleryFullscreenVideo({
    required String currentVideoFileId,
    required List<VideoFeedItem> galleryVideoFeedItems,
  }) async {
    if (currentVideoFileId.trim().isEmpty) return;
    await prewarmFullscreenVideoFeed(
      containerName: 'user',
      videoFeedItems: galleryVideoFeedItems,
      currentVideoFileId: currentVideoFileId,
    );
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => FullScreenVideoPlayer(
              videoUrl: '',
              videoFeedItems: galleryVideoFeedItems,
              hydrateWithGlobalFeed: false,
              videoFileIds: [currentVideoFileId],
              currentVideoFileId: currentVideoFileId,
              containerName: 'user',
            ),
      ),
    );
  }

  List<Widget> _buildGalleryMosaicSections({
    required List<String> images,
    required List<VideoFeedItem> galleryVideoFeedItems,
  }) {
    const chunkSize = 6;
    final sections = <Widget>[];

    for (var start = 0; start < images.length; start += chunkSize) {
      final end =
          (start + chunkSize < images.length)
              ? start + chunkSize
              : images.length;
      final chunk = images.sublist(start, end);

      sections.add(
        _buildGalleryMosaicChunk(
          chunk: chunk,
          chunkStartIndex: start,
          allImages: images,
          galleryVideoFeedItems: galleryVideoFeedItems,
        ),
      );

      if (end < images.length) {
        sections.add(const SizedBox(height: 12));
      }
    }

    return sections;
  }

  Widget _buildGalleryMosaicChunk({
    required List<String> chunk,
    required int chunkStartIndex,
    required List<String> allImages,
    required List<VideoFeedItem> galleryVideoFeedItems,
  }) {
    const gap = 10.0;
    const topRowHeight = 270.0;
    const bottomRowHeight = 128.0;
    const radius = 22.0;

    if (chunk.length == 1) {
      return SizedBox(
        height: topRowHeight,
        child: _buildGalleryTile(
          mediaEntry: chunk.first,
          imageIndex: chunkStartIndex,
          allImages: allImages,
          galleryVideoFeedItems: galleryVideoFeedItems,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
    }

    if (chunk.length == 2) {
      return SizedBox(
        height: topRowHeight * 0.72,
        child: Row(
          children: [
            Expanded(
              child: _buildGalleryTile(
                mediaEntry: chunk[0],
                imageIndex: chunkStartIndex,
                allImages: allImages,
                galleryVideoFeedItems: galleryVideoFeedItems,
                borderRadius: BorderRadius.circular(radius),
              ),
            ),
            const SizedBox(width: gap),
            Expanded(
              child: _buildGalleryTile(
                mediaEntry: chunk[1],
                imageIndex: chunkStartIndex + 1,
                allImages: allImages,
                galleryVideoFeedItems: galleryVideoFeedItems,
                borderRadius: BorderRadius.circular(radius),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        SizedBox(
          height: topRowHeight,
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: _buildGalleryTile(
                  mediaEntry: chunk[0],
                  imageIndex: chunkStartIndex,
                  allImages: allImages,
                  galleryVideoFeedItems: galleryVideoFeedItems,
                  borderRadius: BorderRadius.circular(radius),
                ),
              ),
              const SizedBox(width: gap),
              Expanded(
                flex: 2,
                child: Column(
                  children: [
                    Expanded(
                      child: _buildGalleryTile(
                        mediaEntry: chunk[1],
                        imageIndex: chunkStartIndex + 1,
                        allImages: allImages,
                        galleryVideoFeedItems: galleryVideoFeedItems,
                        borderRadius: BorderRadius.circular(radius),
                      ),
                    ),
                    const SizedBox(height: gap),
                    Expanded(
                      child: _buildGalleryTile(
                        mediaEntry: chunk[2],
                        imageIndex: chunkStartIndex + 2,
                        allImages: allImages,
                        galleryVideoFeedItems: galleryVideoFeedItems,
                        borderRadius: BorderRadius.circular(radius),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (chunk.length > 3) ...[
          const SizedBox(height: gap),
          SizedBox(
            height: bottomRowHeight,
            child: Row(
              children: [
                for (var i = 3; i < chunk.length; i++) ...[
                  Expanded(
                    child: _buildGalleryTile(
                      mediaEntry: chunk[i],
                      imageIndex: chunkStartIndex + i,
                      allImages: allImages,
                      galleryVideoFeedItems: galleryVideoFeedItems,
                      borderRadius: BorderRadius.circular(radius),
                    ),
                  ),
                  if (i < chunk.length - 1) const SizedBox(width: gap),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildGalleryTile({
    required String mediaEntry,
    required int imageIndex,
    required List<String> allImages,
    required List<VideoFeedItem> galleryVideoFeedItems,
    required BorderRadius borderRadius,
  }) {
    final videoFileId = _extractVideoFileId(mediaEntry);
    final isVideo = videoFileId != null;

    final mediaWidget = AppImage(
      containerName: 'user',
      fileId: mediaEntry,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      allImageFileIds: allImages,
      imageIndex: imageIndex,
      enableFullscreenView: !isVideo,
    );

    Widget tileBody = Stack(
      fit: StackFit.expand,
      children: [
        mediaWidget,
        if (isVideo)
          IgnorePointer(
            child: Container(color: Colors.black.withValues(alpha: 0.14)),
          ),
        if (isVideo)
          const IgnorePointer(
            child: Center(
              child: SizedBox(
                width: 58,
                height: 58,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color.fromRGBO(255, 255, 255, 0.88),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.black87,
                    size: 34,
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    if (isVideo) {
      tileBody = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap:
            () => _openGalleryFullscreenVideo(
              currentVideoFileId: videoFileId,
              galleryVideoFeedItems: galleryVideoFeedItems,
            ),
        child: tileBody,
      );
    }

    return ClipRRect(borderRadius: borderRadius, child: tileBody);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, List<Post>>>(
      future: _postsByMonthFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        } else if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.photo_library_outlined,
                  size: 64,
                  color: AppColors.getTextSecondary(context),
                ),
                const SizedBox(height: 16),
                Text(
                  'No Images Yet',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    color: AppColors.getTextPrimary(context),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'This gallery is empty.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.getTextSecondary(context),
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          );
        } else {
          final postsByMonth = snapshot.data!;
          final allPosts =
              postsByMonth.values.expand((items) => items).toList();
          final galleryVideoFeedItems = _collectVideoFeedItems(allPosts);
          final months = postsByMonth.keys.toList();

          return ListView.builder(
            itemCount: months.length,
            itemBuilder: (context, index) {
              final month = months[index];
              final posts = postsByMonth[month]!;
              final images = posts.expand((post) => post.images).toList();

              if (images.isEmpty) {
                return const SizedBox.shrink();
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
                    child: Text(
                      month,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Column(
                      children: _buildGalleryMosaicSections(
                        images: images,
                        galleryVideoFeedItems: galleryVideoFeedItems,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
              );
            },
          );
        }
      },
    );
  }
}
