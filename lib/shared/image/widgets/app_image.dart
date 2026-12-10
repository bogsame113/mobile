import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/image/models/image_model.dart';
import 'package:veryfyd/shared/media/repositories/multimedia_repository.dart';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';
import 'package:veryfyd/shared/widgets/fullscreen_image_viewer.dart';
import 'package:veryfyd/shared/widgets/fullscreen_video_player.dart';
import 'package:veryfyd/shared/widgets/photo_gallery_viewer.dart';
import 'package:veryfyd/shared/widgets/video_thumbnail.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';

enum ImageShape { rectangle, circle, roundedRect }

class AppImage extends StatefulWidget {
  final String containerName;
  final String fileId;
  final double? width;
  final double? height;
  final BoxFit fit;

  /// Which part of the picture stays in view when [fit] crops it.
  final Alignment alignment;
  final Duration fadeInDuration;
  final Duration fadeOutDuration;
  final ImageShape shape;
  final double borderRadius;
  final Widget? placeholder;
  final Widget? errorWidget;
  final bool enableFullscreenView;
  final String rendition;
  final String? noImageUrl;
  final List<String>? allImageFileIds;
  final int? imageIndex;
  final String? content;
  final String? fullscreenPostId;
  final String? fullscreenInitialReactionId;
  final int fullscreenInitialReactionCount;
  final int fullscreenInitialCommentCount;
  final int fullscreenInitialShareCount;
  final int fullscreenInitialViewCount;
  final bool fullscreenIsVerifiedUser;
  final String? fullscreenAuthorId;
  final String? fullscreenAuthorName;
  final bool fullscreenAuthorUseNickname;
  final String? fullscreenAuthorUsername;
  final String? fullscreenAuthorProfilePicFileId;
  final int? fullscreenAuthorUserLevel;
  final bool useMetadataAspectRatio;
  final bool preserveAspectRatioInFullscreen;
  final ImageRepository? imageRepository;
  final MultimediaRepository? multimediaRepository;

  const AppImage({
    super.key,
    this.containerName = 'user',
    required this.fileId,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.fadeInDuration = const Duration(milliseconds: 200),
    this.fadeOutDuration = const Duration(milliseconds: 50),
    this.shape = ImageShape.rectangle,
    this.borderRadius = 12.0,
    this.placeholder,
    this.errorWidget,
    this.enableFullscreenView = true,
    this.rendition = 'sm',
    this.noImageUrl,
    this.allImageFileIds,
    this.imageIndex,
    this.content,
    this.fullscreenPostId,
    this.fullscreenInitialReactionId,
    this.fullscreenInitialReactionCount = 0,
    this.fullscreenInitialCommentCount = 0,
    this.fullscreenInitialShareCount = 0,
    this.fullscreenInitialViewCount = 0,
    this.fullscreenIsVerifiedUser = false,
    this.fullscreenAuthorId,
    this.fullscreenAuthorName,
    this.fullscreenAuthorUseNickname = false,
    this.fullscreenAuthorUsername,
    this.fullscreenAuthorProfilePicFileId,
    this.fullscreenAuthorUserLevel,
    this.useMetadataAspectRatio = false,
    this.preserveAspectRatioInFullscreen = true,
    this.imageRepository,
    this.multimediaRepository,
  });

  @override
  State<AppImage> createState() => _AppImageState();
}

class _AppImageState extends State<AppImage> {
  ImageRepository? _defaultImageRepository;
  MultimediaRepository? _defaultMultimediaRepository;

  String? _cachedImageUrl;
  ImageModel? _imageModel;
  VideoPlaybackState _videoPlaybackState = VideoPlaybackState.unavailable;
  bool _isLoading = true;
  bool _hasError = false;
  String _mediaId = '';
  String _mediaType = 'image';
  String _videoPlaybackUrl = '';
  List<String> _resolvedAllImageFileIds = const [];
  String? _thumbnailSource;
  Future<File?>? _thumbnailFuture;

  ImageRepository get _imageRepository =>
      widget.imageRepository ?? (_defaultImageRepository ??= ImageRepository());
  MultimediaRepository get _multimediaRepository =>
      widget.multimediaRepository ??
      (_defaultMultimediaRepository ??= MultimediaRepository());

  bool get _isVideoMedia {
    if (_mediaType == 'video') return true;
    return _isVideoLikeMediaReference(_cachedImageUrl ?? '');
  }

  @override
  void initState() {
    super.initState();
    _syncResolvedMediaReference();
    _loadImageUrl();
  }

  @override
  void didUpdateWidget(AppImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sourceChanged =
        oldWidget.fileId != widget.fileId ||
        oldWidget.containerName != widget.containerName;
    final galleryChanged = oldWidget.allImageFileIds != widget.allImageFileIds;
    if (sourceChanged || galleryChanged) {
      _syncResolvedMediaReference();
    }

    if (sourceChanged) {
      setState(() {
        _isLoading = true;
      });
      _loadImageUrl();
    }
  }

  void _syncResolvedMediaReference() {
    _resolvedAllImageFileIds = resolveAllImageFileIds(widget.allImageFileIds);
    if (_resolvedAllImageFileIds.isEmpty) {
      final fallbackId = _resolveId(widget.fileId);
      _resolvedAllImageFileIds =
          fallbackId.isNotEmpty ? [fallbackId] : const [];
    }

    _mediaId = _resolveId(widget.fileId);
    _mediaType = _resolveMediaType(widget.fileId);
  }

  String _resolveMediaType(String value) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map) {
        final typeCandidate =
            decoded['type'] ??
            decoded['content_type'] ??
            decoded['contentType'] ??
            decoded['media_type'] ??
            decoded['mime_type'] ??
            decoded['mediaType'] ??
            decoded['mimeType'];
        final type = typeCandidate?.toString().trim().toLowerCase() ?? '';
        if (type.isNotEmpty && type != 'null') {
          return type.contains('video') ? 'video' : 'image';
        }
      }
    } catch (_) {
      // Not a JSON object payload.
    }

    final lower = value.trim().toLowerCase();
    return _isVideoLikeMediaReference(lower) ? 'video' : 'image';
  }

  bool _isVideoLikeMediaReference(String value) {
    return VideoStreamSupport.isVideoLikeMediaReference(value);
  }

  /// Larger side of the box, or null when a side is unbounded (size unknown).
  double? _variantSizeHint() {
    final sides = [widget.width, widget.height].whereType<double>();
    if (sides.any((side) => !side.isFinite)) return null;
    return sides.fold<double?>(null, (a, b) => a == null || b > a ? b : a);
  }

  Future<void> _loadImageUrl() async {
    final normalizedMediaId = _mediaId.trim();
    if (normalizedMediaId.isEmpty ||
        normalizedMediaId.toLowerCase() == 'null') {
      if (mounted) {
        setState(() {
          _imageModel = null;
          _cachedImageUrl = null;
          _videoPlaybackState = VideoPlaybackState.unavailable;
          _videoPlaybackUrl = '';
          _isLoading = false;
          _hasError = true;
        });
      }
      return;
    }

    try {
      if (_isVideoMedia) {
        final playbackState = await _multimediaRepository.getVideoPlaybackState(
          widget.containerName,
          normalizedMediaId,
        );
        if (!mounted) return;

        final resolvedPlaybackUrl = ImageRepository.sanitizeImageReference(
          playbackState.playbackUrl,
          allowFileId: false,
        );
        final previewCandidate =
            playbackState.previewUrl.trim().isNotEmpty
                ? playbackState.previewUrl
                : resolvedPlaybackUrl;
        final resolvedPreviewUrl = ImageRepository.sanitizeImageReference(
          previewCandidate,
          allowFileId: false,
        );
        final resolvedImageUrl =
            resolvedPreviewUrl.isNotEmpty
                ? resolvedPreviewUrl
                : resolvedPlaybackUrl;

        setState(() {
          _videoPlaybackState = playbackState;
          _imageModel =
              resolvedImageUrl.isEmpty
                  ? null
                  : ImageModel(imageUrl: resolvedImageUrl);
          _cachedImageUrl = resolvedImageUrl;
          _videoPlaybackUrl = resolvedPlaybackUrl;
          _isLoading = false;
          _hasError = resolvedImageUrl.isEmpty && !playbackState.isProcessing;
        });
        return;
      }

      final imageModel = await _imageRepository.getImageFileUrl(
        widget.containerName,
        normalizedMediaId,
        // The variant keeps the aspect ratio and the image is covered into the box, so a box
        // taller than it is wide needs the width of its larger side. An unbounded side
        // (double.infinity, "fill the parent") means the real size is unknown: use the largest variant.
        width: ImageRepository.variantWidthFor(_variantSizeHint()),
        isWanted: () => mounted,
      );
      if (mounted) {
        final resolvedUrl = ImageRepository.sanitizeImageReference(
          imageModel.imageUrl,
          allowFileId: false,
        );
        setState(() {
          _videoPlaybackState = VideoPlaybackState.unavailable;
          _imageModel = imageModel;
          _cachedImageUrl = resolvedUrl;
          _videoPlaybackUrl = '';
          _isLoading = false;
          _hasError = resolvedUrl.isEmpty;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _videoPlaybackState = const VideoPlaybackState(
            status: VideoPlaybackStatus.failed,
            message: 'Unable to determine HLS playback status.',
          );
          _imageModel = null;
          _cachedImageUrl = null;
          _videoPlaybackUrl = '';
          _isLoading = false;
          _hasError = true;
        });
      }
    }
  }

  String _videoPlaybackMessage({bool preferFailureMessage = false}) {
    final explicitMessage = _videoPlaybackState.message.trim();
    if (explicitMessage.isNotEmpty) {
      return explicitMessage;
    }

    if (_videoPlaybackState.isProcessing) {
      return 'Video is still processing for streaming.';
    }
    if (preferFailureMessage || _videoPlaybackState.isFailed) {
      return 'Unable to load the HLS video stream.';
    }
    return 'Video is not available for HLS playback yet.';
  }

  void _showVideoStatusMessage({bool preferFailureMessage = false}) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) {
      return;
    }

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            _videoPlaybackMessage(preferFailureMessage: preferFailureMessage),
          ),
        ),
      );
  }

  Widget _buildVideoStatusBadge() {
    if (!_videoPlaybackState.isProcessing) {
      return Positioned(
        left: 8,
        bottom: 8,
        child: Icon(
          Icons.play_circle_fill,
          size: 30,
          color: Colors.white.withValues(alpha: 0.4),
        ),
      );
    }

    return Positioned(
      left: 8,
      right: 8,
      bottom: 8,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.56),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white24),
        ),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white70,
                ),
              ),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Processing video',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double? get _aspectRatio {
    if (!widget.useMetadataAspectRatio) return null;
    final aspectRatio = _imageModel?.metadata?.dimensions?.aspectRatioAsDouble;
    // Return valid aspect ratio or null to fallback to default behavior
    return (aspectRatio != null && aspectRatio > 0 && aspectRatio.isFinite)
        ? aspectRatio
        : null;
  }

  double? get _circleFrameSize {
    if (widget.shape != ImageShape.circle) return null;

    final width = widget.width;
    final height = widget.height;

    if (width != null && height != null) {
      return width < height ? width : height;
    }

    return width ?? height;
  }

  Widget _applyPresentation(Widget child) {
    Widget result = child;

    if (widget.useMetadataAspectRatio) {
      result = AspectRatio(aspectRatio: _aspectRatio ?? 4 / 3, child: result);
    }

    final circleFrameSize = _circleFrameSize;
    if (circleFrameSize != null) {
      result = SizedBox.square(dimension: circleFrameSize, child: result);
    }

    switch (widget.shape) {
      case ImageShape.circle:
        return ClipOval(child: result);
      case ImageShape.roundedRect:
        return ClipRRect(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          child: result,
        );
      case ImageShape.rectangle:
        return result;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Calculate memory cache dimensions (2x for retina displays)
    // Handle infinity/NaN cases from unconstrained layouts
    final memCacheWidth =
        widget.width != null && widget.width!.isFinite
            ? (widget.width! * 2).round()
            : null;
    final memCacheHeight =
        widget.height != null && widget.height!.isFinite
            ? (widget.height! * 2).round()
            : null;

    // Show placeholder while loading
    if (_isLoading) {
      Widget placeholderWidget =
          widget.placeholder ??
          Container(
            width: widget.width,
            height: widget.height,
            color: Colors.grey[200],
            child: const SizedBox(),
          );
      return _applyPresentation(placeholderWidget);
    }

    // Handle errors or no data
    if (_hasError || _cachedImageUrl == null || _cachedImageUrl!.isEmpty) {
      Widget errorWidgetToShow;
      if (widget.noImageUrl != null && widget.noImageUrl!.isNotEmpty) {
        errorWidgetToShow = Image.asset(
          widget.noImageUrl!,
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          alignment: widget.alignment,
        );
      } else {
        errorWidgetToShow =
            widget.errorWidget ??
            Icon(Icons.broken_image_rounded, size: 40, color: Colors.grey[400]);
      }

      return _applyPresentation(errorWidgetToShow);
    }

    final imageUrl = _cachedImageUrl!;

    Widget image;

    if (_isVideoMedia) {
      if (_thumbnailSource != imageUrl) {
        _thumbnailSource = imageUrl;
        _thumbnailFuture = generateVideoThumbnail(imageUrl);
      }
      image = FutureBuilder<File?>(
        key: ValueKey(_mediaId),
        future: _thumbnailFuture,
        builder: (context, snapshot) {
          Widget thumbnail;

          if (snapshot.connectionState == ConnectionState.done &&
              snapshot.hasData) {
            thumbnail = Image.file(
              snapshot.data!,
              width: double.infinity,
              height: double.infinity,
              fit: widget.fit,
              alignment: widget.alignment,
            );
          } else {
            thumbnail = Container(
              color: Colors.black,
              child: const Icon(
                Icons.videocam,
                color: Colors.white54,
                size: 48,
              ),
            );
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: thumbnail),
              Positioned.fill(
                child: Container(color: Colors.black.withValues(alpha: 0.25)),
              ),
              _buildVideoStatusBadge(),
            ],
          );
        },
      );
    } else {
      image = CachedNetworkImage(
        key: ValueKey('cached_image_${widget.fileId}'),
        imageUrl: imageUrl,
        cacheKey: stableImageCacheKey(imageUrl),
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        alignment: widget.alignment,
        memCacheWidth: memCacheWidth,
        memCacheHeight: memCacheHeight,
        maxWidthDiskCache: 1000,
        maxHeightDiskCache: 1000,
        fadeInDuration: widget.fadeInDuration,
        fadeOutDuration: widget.fadeOutDuration,
        placeholder:
            (context, url) =>
                widget.placeholder ??
                Container(
                  width: widget.width,
                  height: widget.height,
                  color: Colors.grey[200],
                ),
        errorWidget:
            (context, url, error) =>
                widget.errorWidget ??
                const Icon(Icons.broken_image_rounded, size: 40),
      );
    }

    // Add fullscreen tap functionality if enabled
    Widget tappableImage =
        widget.enableFullscreenView
            ? GestureDetector(
              onTap: () async {
                if (_isVideoMedia) {
                  if (_videoPlaybackState.isProcessing) {
                    _showVideoStatusMessage();
                    return;
                  }
                  if (_videoPlaybackState.isFailed) {
                    _showVideoStatusMessage(preferFailureMessage: true);
                    return;
                  }

                  final normalizedMediaId = _mediaId.trim();
                  final resolvedPlaybackUrl =
                      ImageRepository.sanitizeImageReference(
                        _videoPlaybackUrl,
                        allowFileId: false,
                      );
                  final fullscreenVideoUrl =
                      VideoStreamSupport.isHlsReference(resolvedPlaybackUrl)
                          ? resolvedPlaybackUrl
                          : VideoStreamSupport.isHlsReference(imageUrl)
                          ? imageUrl
                          : '';
                  if (fullscreenVideoUrl.isEmpty) {
                    _showVideoStatusMessage();
                    return;
                  }
                  final initialVideoFeedItems = <VideoFeedItem>[
                    VideoFeedItem(
                      fileId:
                          normalizedMediaId.isNotEmpty
                              ? normalizedMediaId
                              : imageUrl,
                      postId:
                          widget.fullscreenPostId?.trim().isNotEmpty == true
                              ? widget.fullscreenPostId!.trim()
                              : null,
                      authorId:
                          widget.fullscreenAuthorId?.trim().isNotEmpty == true
                              ? widget.fullscreenAuthorId!.trim()
                              : null,
                      authorNickname: widget.fullscreenAuthorUsername,
                      authorUseNickname: widget.fullscreenAuthorUseNickname,
                      authorFullName:
                          widget.fullscreenAuthorName?.trim().isNotEmpty == true
                              ? widget.fullscreenAuthorName!.trim()
                              : null,
                      authorProfilePicFileId:
                          widget.fullscreenAuthorProfilePicFileId
                                      ?.trim()
                                      .isNotEmpty ==
                                  true
                              ? widget.fullscreenAuthorProfilePicFileId!.trim()
                              : null,
                      authorUserLevel: widget.fullscreenAuthorUserLevel,
                      postContent:
                          widget.content?.trim().isNotEmpty == true
                              ? widget.content!.trim()
                              : null,
                      commentCount: widget.fullscreenInitialCommentCount,
                      shareCount: widget.fullscreenInitialShareCount,
                      viewCount: widget.fullscreenInitialViewCount,
                    ),
                  ];
                  await prewarmFullscreenVideoFeed(
                    containerName: widget.containerName,
                    videoFeedItems: initialVideoFeedItems,
                    currentVideoFileId:
                        normalizedMediaId.isNotEmpty ? normalizedMediaId : null,
                    currentVideoUrl: fullscreenVideoUrl,
                  );
                  if (!context.mounted) return;
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      settings: const RouteSettings(name: 'fullscreen_video'),
                      builder:
                          (_) => FullScreenVideoPlayer(
                            videoUrl: fullscreenVideoUrl,
                            videoFeedItems: initialVideoFeedItems,
                            currentVideoFileId:
                                normalizedMediaId.isNotEmpty
                                    ? normalizedMediaId
                                    : null,
                            containerName: widget.containerName,
                          ),
                    ),
                  );
                  return;
                }

                // Existing image behavior
                final isAlreadyFullscreen =
                    ModalRoute.of(context)?.settings.name == 'fullscreen_image';

                if (!isAlreadyFullscreen) {
                  if (widget.allImageFileIds != null &&
                      widget.allImageFileIds!.length > 1) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        settings: const RouteSettings(name: 'photo_gallery'),
                        builder:
                            (_) => PhotoGalleryViewer(
                              imageFileIds: _resolvedAllImageFileIds,
                              initialIndex: widget.imageIndex ?? 0,
                              containerName: widget.containerName,
                              content: widget.content,
                              postId: widget.fullscreenPostId,
                              initialReactionId:
                                  widget.fullscreenInitialReactionId,
                              initialReactionCount:
                                  widget.fullscreenInitialReactionCount,
                              initialCommentCount:
                                  widget.fullscreenInitialCommentCount,
                              initialShareCount:
                                  widget.fullscreenInitialShareCount,
                              isVerifiedUser: widget.fullscreenIsVerifiedUser,
                              authorId: widget.fullscreenAuthorId,
                              authorName: widget.fullscreenAuthorName,
                              authorUseNickname:
                                  widget.fullscreenAuthorUseNickname,
                              authorUsername: widget.fullscreenAuthorUsername,
                              authorProfilePicFileId:
                                  widget.fullscreenAuthorProfilePicFileId,
                              authorUserLevel: widget.fullscreenAuthorUserLevel,
                            ),
                      ),
                    );
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        settings: const RouteSettings(name: 'fullscreen_image'),
                        builder:
                            (_) => FullScreenImageViewer(
                              profilePicFileId: _mediaId,
                              imageUrl: imageUrl,
                              content: widget.content,
                              preserveAspectRatio:
                                  widget.preserveAspectRatioInFullscreen,
                              allImageFileIds: _resolvedAllImageFileIds,
                              imageIndex: widget.imageIndex ?? 0,
                              postId: widget.fullscreenPostId,
                              initialReactionId:
                                  widget.fullscreenInitialReactionId,
                              initialReactionCount:
                                  widget.fullscreenInitialReactionCount,
                              initialCommentCount:
                                  widget.fullscreenInitialCommentCount,
                              initialShareCount:
                                  widget.fullscreenInitialShareCount,
                              isVerifiedUser: widget.fullscreenIsVerifiedUser,
                              authorId: widget.fullscreenAuthorId,
                              authorName: widget.fullscreenAuthorName,
                              authorUseNickname:
                                  widget.fullscreenAuthorUseNickname,
                              authorUsername: widget.fullscreenAuthorUsername,
                              authorProfilePicFileId:
                                  widget.fullscreenAuthorProfilePicFileId,
                              authorUserLevel: widget.fullscreenAuthorUserLevel,
                            ),
                      ),
                    );
                  }
                }
              },
              child: image,
            )
            : image;

    return _applyPresentation(tappableImage);
  }
}

String _resolveId(String value) {
  return ImageRepository.normalizeFileId(value);
}

List<String> resolveAllImageFileIds(List<String>? values) {
  if (values == null) return const [];

  return values
      .map(_resolveId)
      .where((value) => value.isNotEmpty && value.toLowerCase() != 'null')
      .toList();
}
