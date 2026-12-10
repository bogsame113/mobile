import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';

import 'package:flutter/material.dart';
import 'package:veryfyd/shared/media/feed_media_diagnostics.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/config/runtime_flags.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/image/models/image_model.dart';
import 'package:veryfyd/shared/media/feed_video_aspect_cache.dart';
import 'package:veryfyd/shared/media/feed_video_controller_cache.dart';
import 'package:veryfyd/shared/media/repositories/multimedia_repository.dart';
import 'package:veryfyd/shared/media/feed_video_focus.dart';
import 'package:veryfyd/shared/media/video_init_gate.dart';
import 'package:veryfyd/shared/media/playback_buffering_gate.dart';
import 'package:veryfyd/shared/media/tree_safe.dart';
import 'package:veryfyd/shared/media/playback_poll_schedule.dart';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:veryfyd/shared/widgets/video_poster.dart';
import 'package:veryfyd/shared/widgets/fullscreen_image_viewer.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';
import 'package:veryfyd/shared/widgets/fullscreen_video_player.dart';
import 'package:veryfyd/shared/widgets/photo_gallery_viewer.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';

class GlobalVideoSettings {
  static bool isMuted = true;

  static void toggleMute() {
    isMuted = !isMuted;
  }
}

/// How the feed reads a picture to measure its shape: the same provider the
/// card shows it with, so the picture is not loaded twice. Tests replace it.
@visibleForTesting
ImageProvider<Object> Function(String url) feedPictureProvider =
    (url) => ResizeImage.resizeIfNeeded(
      1080,
      null,
      CachedNetworkImageProvider(url, cacheKey: stableImageCacheKey(url)),
    );

/// Keeps the entire video visible inside the feed's media block.
/// This also applies before the source aspect ratio is known.
BoxFit feedVideoFitInBlock(double? aspect) => BoxFit.contain;

class FacebookStyleMediaContainer extends StatefulWidget {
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
  final bool preserveVideoAspectRatio;
  final double autoplayVisibilityThreshold;
  final EdgeInsetsGeometry padding;
  final double mediaHeight;

  /// Sizes the frame to the active media so it is shown whole without padding.
  final bool showWholeMedia;

  /// Called with a video's width over height once the player knows it.
  final ValueChanged<double>? onVideoAspect;

  const FacebookStyleMediaContainer({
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
    this.preserveVideoAspectRatio = false,
    this.autoplayVisibilityThreshold = 0.6,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    this.mediaHeight = 400.0,
    this.showWholeMedia = false,
    this.onVideoAspect,
  });

  @override
  State<FacebookStyleMediaContainer> createState() =>
      _FacebookStyleMediaContainerState();
}

class _FacebookStyleMediaContainerState
    extends State<FacebookStyleMediaContainer> {
  late final PageController _pageController;
  late int _currentPageIndex;
  final Map<String, double> _mediaAspects = {};

  void _onMediaAspect(String fileId, double aspect) {
    if (!widget.showWholeMedia ||
        !aspect.isFinite ||
        aspect <= 0 ||
        _mediaAspects[fileId] == aspect) {
      return;
    }
    // Images can resolve synchronously while their widget is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !widget.imageFileIds.contains(fileId) ||
          _mediaAspects[fileId] == aspect) {
        return;
      }
      setState(() => _mediaAspects[fileId] = aspect);
    });
  }

  /// Where the page storage keeps the picture this post's carousel is on, so a
  /// card that scrolled out of its list and back (a State of its own) opens on
  /// it again. The controller's own keepPage is off: it saves the pixel offset
  /// under the PageStorageKeys of the ancestors, which every carousel of a list
  /// with one shares, and the dots need the page before the first frame.
  String? get _pageStorageIdentifier =>
      widget.postId == null ? null : 'post-media-${widget.postId}';

  @override
  void initState() {
    super.initState();
    final identifier = _pageStorageIdentifier;
    final saved =
        identifier == null
            ? null
            : PageStorage.maybeOf(
              context,
            )?.readState(context, identifier: identifier);
    final lastPage = widget.imageFileIds.length - 1;
    _currentPageIndex =
        saved is int && lastPage > 0 ? saved.clamp(0, lastPage) : 0;
    _pageController = PageController(
      initialPage: _currentPageIndex,
      keepPage: false,
    );
  }

  void _onPageChanged(int index) {
    setState(() => _currentPageIndex = index);
    final identifier = _pageStorageIdentifier;
    if (identifier == null) return;
    final bucket = PageStorage.maybeOf(context);
    bucket?.writeState(context, index, identifier: identifier);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.imageFileIds.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: widget.padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final activeId =
              widget.imageFileIds[_currentPageIndex.clamp(
                0,
                widget.imageFileIds.length - 1,
              )];
          final aspect =
              _mediaAspects[activeId] ??
              _FacebookStyleSingleMediaState._descriptorAspectRatio(activeId) ??
              FeedVideoAspectCache.get(
                ImageRepository.normalizeFileId(activeId),
              );
          final mediaHeight =
              widget.showWholeMedia &&
                      constraints.hasBoundedWidth &&
                      aspect != null &&
                      aspect.isFinite &&
                      aspect > 0
                  ? constraints.maxWidth / aspect
                  : widget.mediaHeight;
          final media =
              widget.imageFileIds.length == 1
                  ? _FacebookStyleSingleMedia(
                    fileId: widget.imageFileIds.first,
                    feedVideoItems: widget.feedVideoItems,
                    hydrateVideoFeedWithGlobalPosts:
                        widget.hydrateVideoFeedWithGlobalPosts,
                    preferFullscreenImageViewer:
                        widget.preferFullscreenImageViewer,
                    containerName: widget.containerName,
                    content: widget.content,
                    enableFullscreenView: widget.enableFullscreenView,
                    postId: widget.postId,
                    groupId: widget.groupId,
                    initialReactionId: widget.initialReactionId,
                    initialReactionCount: widget.initialReactionCount,
                    initialCommentCount: widget.initialCommentCount,
                    initialShareCount: widget.initialShareCount,
                    initialViewCount: widget.initialViewCount,
                    isVerifiedUser: widget.isVerifiedUser,
                    authorId: widget.authorId,
                    authorName: widget.authorName,
                    authorUsername: widget.authorUsername,
                    authorUseNickname: widget.authorUseNickname,
                    authorProfilePicFileId: widget.authorProfilePicFileId,
                    authorUserLevel: widget.authorUserLevel,
                    hasTopRightOptionsMenu: widget.hasTopRightOptionsMenu,
                    preserveVideoAspectRatio: widget.preserveVideoAspectRatio,
                    autoplayVisibilityThreshold:
                        widget.autoplayVisibilityThreshold,
                    allFileIds: widget.imageFileIds,
                    mediaHeight: mediaHeight,
                    showWholeMedia: widget.showWholeMedia,
                    onImageAspect: (aspect) => _onMediaAspect(activeId, aspect),
                    onVideoAspect: (aspect) {
                      _onMediaAspect(activeId, aspect);
                      widget.onVideoAspect?.call(aspect);
                    },
                  )
                  : SizedBox(
                    height: mediaHeight,
                    child: Stack(
                      children: [
                        PageView.builder(
                          controller: _pageController,
                          itemCount: widget.imageFileIds.length,
                          onPageChanged: _onPageChanged,
                          itemBuilder: (_, index) {
                            final fileId = widget.imageFileIds[index];
                            return Padding(
                              padding: EdgeInsets.only(
                                right:
                                    !widget.showWholeMedia &&
                                            index <
                                                widget.imageFileIds.length - 1
                                        ? 4
                                        : 0,
                              ),
                              child: _FacebookStyleSingleMedia(
                                fileId: fileId,
                                feedVideoItems: widget.feedVideoItems,
                                hydrateVideoFeedWithGlobalPosts:
                                    widget.hydrateVideoFeedWithGlobalPosts,
                                preferFullscreenImageViewer:
                                    widget.preferFullscreenImageViewer,
                                containerName: widget.containerName,
                                content: widget.content,
                                enableFullscreenView:
                                    widget.enableFullscreenView,
                                postId: widget.postId,
                                groupId: widget.groupId,
                                initialReactionId: widget.initialReactionId,
                                initialReactionCount:
                                    widget.initialReactionCount,
                                initialCommentCount: widget.initialCommentCount,
                                initialShareCount: widget.initialShareCount,
                                initialViewCount: widget.initialViewCount,
                                isVerifiedUser: widget.isVerifiedUser,
                                authorId: widget.authorId,
                                authorName: widget.authorName,
                                authorUsername: widget.authorUsername,
                                authorUseNickname: widget.authorUseNickname,
                                authorProfilePicFileId:
                                    widget.authorProfilePicFileId,
                                authorUserLevel: widget.authorUserLevel,
                                hasTopRightOptionsMenu:
                                    widget.hasTopRightOptionsMenu,
                                preserveVideoAspectRatio:
                                    widget.preserveVideoAspectRatio,
                                autoplayVisibilityThreshold:
                                    widget.autoplayVisibilityThreshold,
                                allFileIds: widget.imageFileIds,
                                mediaHeight: mediaHeight,
                                showWholeMedia: widget.showWholeMedia,
                                onImageAspect:
                                    (aspect) => _onMediaAspect(fileId, aspect),
                                onVideoAspect: (aspect) {
                                  _onMediaAspect(fileId, aspect);
                                  widget.onVideoAspect?.call(aspect);
                                },
                              ),
                            );
                          },
                        ),

                        Positioned(
                          top: 12,
                          right: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.photo_library_outlined,
                                  size: 16,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${widget.imageFileIds.length}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        Positioned(
                          bottom: 12,
                          left: 0,
                          right: 0,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(
                              widget.imageFileIds.length,
                              (index) {
                                final active = index == _currentPageIndex;
                                return Container(
                                  width: active ? 8 : 6,
                                  height: active ? 8 : 6,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color:
                                        active
                                            ? Colors.white
                                            : Colors.white.withValues(
                                              alpha: 0.5,
                                            ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
          return widget.showWholeMedia
              ? SizedBox(height: mediaHeight, child: media)
              : media;
        },
      ),
    );
  }
}

class _FacebookStyleSingleMedia extends StatefulWidget {
  final String fileId;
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
  final bool preserveVideoAspectRatio;
  final double autoplayVisibilityThreshold;
  final List<String> allFileIds;
  final double mediaHeight;
  final bool showWholeMedia;
  final ValueChanged<double>? onImageAspect;

  /// Called with a video's width over height once the player knows it.
  final ValueChanged<double>? onVideoAspect;

  const _FacebookStyleSingleMedia({
    required this.fileId,
    required this.feedVideoItems,
    required this.hydrateVideoFeedWithGlobalPosts,
    required this.preferFullscreenImageViewer,
    required this.containerName,
    this.content,
    required this.enableFullscreenView,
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
    this.preserveVideoAspectRatio = false,
    this.autoplayVisibilityThreshold = 0.6,
    required this.allFileIds,
    required this.mediaHeight,
    this.showWholeMedia = false,
    this.onImageAspect,
    this.onVideoAspect,
  });

  @override
  State<_FacebookStyleSingleMedia> createState() =>
      _FacebookStyleSingleMediaState();
}

class _FacebookStyleSingleMediaState extends State<_FacebookStyleSingleMedia>
    with WidgetsBindingObserver {
  static const double borderRadius = 12;
  double get _radius => widget.showWholeMedia ? 0.0 : borderRadius;
  static const Duration _completionThreshold = Duration(milliseconds: 220);

  final MultimediaRepository _multimediaRepository = MultimediaRepository();
  final Key _visibilityKey = UniqueKey();
  ImageModel? _imageModel;
  VideoPlayerController? _videoController;
  bool _loading = true;
  bool _isVideo = false;
  bool _isInitialized = false;
  bool _isInitializing = false;
  bool _isFinished = false;
  bool _isReplaying = false;
  bool _hasVideoInitError = false;
  bool _controllerLeasedToFullscreen = false;
  String _mediaId = '';
  String _mediaType = 'image';
  Timer? _disposeTimer;
  Timer? _initDebounce;
  Timer? _playbackUpgradeTimer;
  final PlaybackPollSchedule _playbackPollSchedule = PlaybackPollSchedule();
  int _videoInitToken = 0;
  int _playbackUpgradeToken = 0;
  bool _isCurrentSourceLikelyHls = false;
  bool _isVisibleForPlayback = false;
  // Only the video in focus plays; see FeedVideoFocus.
  bool _hasFocus = false;
  VideoPlaybackState _videoPlaybackState = VideoPlaybackState.unavailable;

  bool get _isMuted => GlobalVideoSettings.isMuted;
  String get _controllerCacheKey => '${widget.containerName.trim()}/$_mediaId';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FeedVideoFocus.instance.focused.addListener(_onFocusChanged);

    _mediaId = ImageRepository.normalizeFileId(widget.fileId);
    _mediaType = _resolveMediaType(widget.fileId);

    _loadMedia();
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
      // Not a strict JSON media descriptor.
    }

    final lower = value.trim().toLowerCase();
    final isVideoLike = _isVideoLikeMediaReference(lower);
    return isVideoLike ? 'video' : 'image';
  }

  /// Width over height of the media as its descriptor gives it, when it does.
  static double? _descriptorAspectRatio(String value) {
    // Read on every build of a card's media, and a plain file id is not JSON,
    // so parsing it each time throws and catches. The answer depends only on
    // the text.
    if (_descriptorAspects.containsKey(value)) return _descriptorAspects[value];
    final aspect = _parseDescriptorAspectRatio(value);
    if (_descriptorAspects.length >= _descriptorAspectsLimit) {
      _descriptorAspects.clear();
    }
    _descriptorAspects[value] = aspect;
    return aspect;
  }

  static const int _descriptorAspectsLimit = 256;
  static final Map<String, double?> _descriptorAspects = <String, double?>{};

  static double? _parseDescriptorAspectRatio(String value) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map) return null;
      final metadata =
          decoded['metadata'] is Map ? decoded['metadata'] as Map : const {};
      final dimensions =
          decoded['dimensions'] is Map
              ? decoded['dimensions'] as Map
              : metadata['dimensions'] is Map
              ? metadata['dimensions'] as Map
              : const <dynamic, dynamic>{};

      double? ratioOf(dynamic candidate) {
        if (candidate is num) {
          return candidate > 0 && candidate.isFinite
              ? candidate.toDouble()
              : null;
        }
        final text = candidate?.toString().trim() ?? '';
        final parts = text.split(RegExp(r'[:/]'));
        final numbers = parts.map(double.tryParse).toList();
        if (numbers.length == 2 && numbers[0] != null && numbers[1] != null) {
          final ratio = numbers[0]! / numbers[1]!;
          return ratio.isFinite && ratio > 0 ? ratio : null;
        }
        final single = double.tryParse(text);
        return single != null && single > 0 && single.isFinite ? single : null;
      }

      for (final candidate in [
        decoded['aspect_ratio'],
        decoded['aspectRatio'],
        decoded['videoAspectRatio'],
        decoded['video_aspect_ratio'],
        dimensions['aspect_ratio'],
        dimensions['aspectRatio'],
      ]) {
        final ratio = ratioOf(candidate);
        if (ratio != null) return ratio;
      }

      final width = ratioOf(
        dimensions['width'] ?? decoded['width'] ?? decoded['videoWidth'],
      );
      final height = ratioOf(
        dimensions['height'] ?? decoded['height'] ?? decoded['videoHeight'],
      );
      if (width != null && height != null) {
        final ratio = width / height;
        return ratio.isFinite && ratio > 0 ? ratio : null;
      }
    } catch (_) {
      // Not a strict JSON media descriptor.
    }
    return null;
  }

  bool _isVideoLikeMediaReference(String value) {
    return VideoStreamSupport.isVideoLikeMediaReference(value);
  }

  /// Whether the controller playing in the feed can be handed to fullscreen
  /// as it is. HLS or the direct preview used while HLS is still being
  /// prepared both qualify, so opening fullscreen keeps the video playing
  /// instead of loading it again.
  bool _canHandOffToFullscreen(VideoPlayerController? controller) {
    if (controller == null) return false;
    return controller.value.isInitialized &&
        controller.dataSource.trim().isNotEmpty;
  }

  Uri? _tryParsePlayableVideoUri(String value) {
    return VideoStreamSupport.tryParsePlayableVideoUri(value);
  }

  String _sanitizePlayableVideoUrl(String value) {
    final sanitized = ImageRepository.sanitizeImageReference(
      value,
      allowFileId: false,
    );
    if (sanitized.isEmpty) {
      return '';
    }
    final videoUri = _tryParsePlayableVideoUri(sanitized);
    return videoUri?.toString() ?? '';
  }

  String _resolveProcessingFallbackVideoUrl(VideoPlaybackState playbackState) {
    if (!playbackState.isProcessing) {
      return '';
    }
    return _resolveDirectFallbackVideoUrl(playbackState);
  }

  String _resolveDirectFallbackVideoUrl(
    VideoPlaybackState playbackState, {
    String excludeUrl = '',
  }) {
    final normalizedExcludedUrl = _sanitizePlayableVideoUrl(excludeUrl);
    final candidates = <String>[
      playbackState.previewUrl,
      playbackState.playbackUrl,
    ];
    for (final candidate in candidates) {
      final normalizedCandidate = _sanitizePlayableVideoUrl(candidate);
      if (normalizedCandidate.isEmpty ||
          normalizedCandidate == normalizedExcludedUrl ||
          VideoStreamSupport.isHlsReference(normalizedCandidate)) {
        continue;
      }
      return normalizedCandidate;
    }
    return '';
  }

  VideoPlaybackState _playbackStateForControllerDataSource(String dataSource) {
    final normalizedDataSource = _sanitizePlayableVideoUrl(dataSource);
    if (normalizedDataSource.isEmpty) {
      return VideoPlaybackState.unavailable;
    }

    if (VideoStreamSupport.isHlsReference(normalizedDataSource)) {
      return _videoPlaybackState.copyWith(
        status: VideoPlaybackStatus.ready,
        playbackUrl: normalizedDataSource,
        streamMode: 'hls',
        shouldPoll: false,
        pollInterval: Duration.zero,
      );
    }

    if (_videoPlaybackState.isProcessing) {
      return _videoPlaybackState.copyWith(
        previewUrl: normalizedDataSource,
        streamMode: 'direct-preview',
      );
    }

    return _videoPlaybackState.copyWith(
      status: VideoPlaybackStatus.ready,
      playbackUrl: normalizedDataSource,
      previewUrl: normalizedDataSource,
      streamMode: 'direct-preview',
      shouldPoll: false,
      pollInterval: Duration.zero,
    );
  }

  bool get _hasProcessingPlaybackFallback =>
      _videoPlaybackState.isProcessing &&
      ((_imageModel?.imageUrl.trim().isNotEmpty) ?? false);

  bool get _shouldAutoUpgradeToHls =>
      _videoPlaybackState.isProcessing &&
      _videoPlaybackState.shouldPoll &&
      _resolveProcessingFallbackVideoUrl(_videoPlaybackState).isNotEmpty;

  void _setSourceDiagnostics(String rawSource) {
    _isCurrentSourceLikelyHls = VideoStreamSupport.isHlsReference(rawSource);
  }

  void _disposeControllerSafely(VideoPlayerController? controller) {
    if (controller == null) return;

    try {
      controller.pause();
    } catch (_) {
      // Controller may already be detached or disposed.
    }

    try {
      controller.dispose();
    } catch (_) {
      // Best effort cleanup only.
    }
  }

  void _disposeControllerAfterFrame(VideoPlayerController? controller) {
    if (controller == null) return;

    if (!mounted) {
      _disposeControllerSafely(controller);
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _disposeControllerSafely(controller);
    });
  }

  /// Tells the container the media's shape (width over height), so its frame
  /// can take it. Remembered too, so the frame is already that shape when the
  /// card is built again.
  void _reportAspect(double aspect) {
    if (!aspect.isFinite || aspect <= 0) return;
    FeedVideoAspectCache.put(_mediaId, aspect);
    (_isVideo ? widget.onVideoAspect : widget.onImageAspect)?.call(aspect);
  }

  void _reportVideoAspect(VideoPlayerController controller) {
    final size = controller.value.size;
    if (size.width <= 0 || size.height <= 0) return;
    _reportAspect(size.width / size.height);
  }

  void _adoptInitializedController(
    VideoPlayerController controller, {
    bool autoPlay = true,
  }) {
    _setSourceDiagnostics(controller.dataSource);
    final previousController = _videoController;
    if (!identical(previousController, controller)) {
      previousController?.removeListener(_onVideoControllerTick);
      if (!_controllerLeasedToFullscreen) {
        _disposeControllerAfterFrame(previousController);
      }
    }

    _videoController = controller;
    _reportVideoAspect(controller);

    _videoController!
      ..setLooping(false)
      ..setVolume(_isMuted ? 0 : 1);
    if (autoPlay &&
        _isVisibleForPlayback &&
        ModalRoute.of(context)?.isCurrent != false) {
      _videoController!.play();
    } else {
      _videoController!.pause();
    }

    _videoController!.addListener(_onVideoControllerTick);

    _isInitialized = true;
    _isFinished = false;
    _isReplaying = false;
    _hasVideoInitError = false;
    final controllerUrl = _sanitizePlayableVideoUrl(controller.dataSource);
    _imageModel =
        controllerUrl.isEmpty ? null : ImageModel(imageUrl: controllerUrl);
    _videoPlaybackState = _playbackStateForControllerDataSource(
      controller.dataSource,
    );

    if (_isCurrentSourceLikelyHls) {
      _cancelPlaybackUpgradePoll();
    } else if (_shouldAutoUpgradeToHls) {
      _schedulePlaybackUpgradePollIfNeeded();
    }
  }

  bool _isPlaybackAtEnd(VideoPlayerValue value) {
    if (!value.isInitialized || _isReplaying) return false;
    final duration = value.duration;
    if (duration <= Duration.zero) return false;
    if (value.isCompleted) return true;
    return value.position >= duration - _completionThreshold &&
        !value.isPlaying;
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

  @override
  void dispose() {
    _cancelPlaybackUpgradePoll();
    _disposeVideo(rebuild: false);
    _disposeTimer?.cancel();
    _initDebounce?.cancel();
    FeedVideoFocus.instance.focused.removeListener(_onFocusChanged);
    FeedVideoFocus.instance.remove(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_videoController == null) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _videoController!.pause();
    }
  }

  void _applyResolvedVideoPlaybackState(
    VideoPlaybackState playbackState, {
    bool rebuild = true,
  }) {
    _videoPlaybackState = playbackState;
    final normalizedPlaybackUrl = _sanitizePlayableVideoUrl(
      playbackState.playbackUrl,
    );
    final processingFallbackUrl = _resolveProcessingFallbackVideoUrl(
      playbackState,
    );
    final directFallbackUrl = _resolveDirectFallbackVideoUrl(playbackState);
    final normalizedVideoUrl =
        normalizedPlaybackUrl.isNotEmpty
            ? normalizedPlaybackUrl
            : (processingFallbackUrl.isNotEmpty
                ? processingFallbackUrl
                : directFallbackUrl);
    _imageModel =
        normalizedVideoUrl.isEmpty
            ? null
            : ImageModel(imageUrl: normalizedVideoUrl);
    _hasVideoInitError =
        (playbackState.isFailed && normalizedVideoUrl.isEmpty) ||
        (normalizedVideoUrl.isEmpty && !playbackState.isProcessing);
    _loading = false;

    if (_shouldAutoUpgradeToHls) {
      _schedulePlaybackUpgradePollIfNeeded();
    } else {
      _cancelPlaybackUpgradePoll();
    }

    if (rebuild && mounted) {
      setState(() {});
    }
  }

  void _cancelPlaybackUpgradePoll() {
    _playbackUpgradeTimer?.cancel();
    _playbackUpgradeTimer = null;
    _playbackUpgradeToken++;
    _playbackPollSchedule.reset();
  }

  void _schedulePlaybackUpgradePollIfNeeded() {
    if (!_isVisibleForPlayback ||
        !RuntimeFlags.isEnabled(RuntimeFlags.playbackPoll) ||
        !_shouldAutoUpgradeToHls ||
        _controllerLeasedToFullscreen ||
        _mediaId.trim().isEmpty) {
      return;
    }

    // A poll already waiting for its turn is left alone: this is called on
    // every visibility change, and each call would restart the wait and move
    // the backoff on without anything having been asked.
    if (_playbackUpgradeTimer?.isActive ?? false) return;
    _playbackUpgradeTimer?.cancel();
    _playbackUpgradeToken++;
    final token = _playbackUpgradeToken;
    final delay = _playbackPollSchedule.next(_videoPlaybackState.pollInterval);
    // Prepared for too long: it is looked at again the next time it is shown.
    if (delay == null) return;
    _playbackUpgradeTimer = Timer(delay, () {
      unawaited(_pollForHlsUpgrade(token));
    });
  }

  Future<void> _pollForHlsUpgrade(int token) async {
    if (!mounted ||
        token != _playbackUpgradeToken ||
        !_isVisibleForPlayback ||
        !_isVideo ||
        _controllerLeasedToFullscreen) {
      return;
    }

    VideoPlaybackState latestState;
    try {
      latestState = await _multimediaRepository
          .getVideoPlaybackState(widget.containerName, _mediaId)
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      if (mounted &&
          token == _playbackUpgradeToken &&
          _shouldAutoUpgradeToHls) {
        _schedulePlaybackUpgradePollIfNeeded();
      }
      return;
    }

    if (!mounted || token != _playbackUpgradeToken) {
      return;
    }

    if (!latestState.isReady) {
      _applyResolvedVideoPlaybackState(latestState);
      return;
    }

    final resolvedHlsUrl = _sanitizePlayableVideoUrl(latestState.playbackUrl);
    if (resolvedHlsUrl.isEmpty ||
        !VideoStreamSupport.isHlsReference(resolvedHlsUrl)) {
      _applyResolvedVideoPlaybackState(latestState);
      return;
    }

    final activeController = _videoController;
    if (activeController != null &&
        activeController.value.isInitialized &&
        _sanitizePlayableVideoUrl(activeController.dataSource) ==
            resolvedHlsUrl) {
      _applyResolvedVideoPlaybackState(latestState);
      return;
    }

    final hlsUri = _tryParsePlayableVideoUri(resolvedHlsUrl);
    if (hlsUri == null) {
      _applyResolvedVideoPlaybackState(latestState);
      return;
    }

    try {
      final candidateController =
          await VideoStreamSupport.createAndInitializeNetworkController(
            hlsUri,
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
          );
      if (!mounted || token != _playbackUpgradeToken) {
        candidateController.dispose();
        return;
      }

      final previousController = _videoController;
      final shouldResumePlayback =
          previousController?.value.isPlaying ?? _isVisibleForPlayback;
      final previousPosition =
          previousController?.value.position ?? Duration.zero;
      final candidateDuration = candidateController.value.duration;
      if (previousPosition > Duration.zero &&
          candidateDuration > Duration.zero) {
        final maxSeek =
            candidateDuration > const Duration(milliseconds: 250)
                ? candidateDuration - const Duration(milliseconds: 250)
                : candidateDuration;
        final safeTarget =
            previousPosition < maxSeek ? previousPosition : maxSeek;
        if (safeTarget > Duration.zero) {
          await candidateController.seekTo(safeTarget);
        }
      }

      _applyResolvedVideoPlaybackState(latestState, rebuild: false);
      _adoptInitializedController(
        candidateController,
        autoPlay: shouldResumePlayback,
      );
      if (!shouldResumePlayback) {
        await candidateController.pause();
      }
      if (mounted) {
        setState(() {});
      }
    } catch (_) {
      if (mounted &&
          token == _playbackUpgradeToken &&
          _shouldAutoUpgradeToHls) {
        _schedulePlaybackUpgradePollIfNeeded();
      }
    }
  }

  Future<void> _loadMedia() async {
    _isVideo = _mediaType == 'video';

    try {
      if (_isVideo) {
        final took = Stopwatch()..start();
        final playbackState = await _multimediaRepository
            .getVideoPlaybackState(widget.containerName, _mediaId)
            .timeout(const Duration(seconds: 35));
        FeedMediaDiagnostics.log(
          'card.playbackState',
          'id=${FeedMediaDiagnostics.shortId(_mediaId)} status=${playbackState.status.name} ready=${playbackState.isReady} ${took.elapsedMilliseconds}ms',
        );
        if (!mounted) return;

        _applyResolvedVideoPlaybackState(playbackState);
        return;
      }

      final model = await ImageRepository().getImageFileUrl(
        widget.containerName,
        _mediaId,
        width: ImageRepository.feedImageWidth,
      );
      if (!mounted) return;

      _imageModel = model;
      final dimensions = model.metadata?.dimensions;
      if (dimensions != null && dimensions.width > 0 && dimensions.height > 0) {
        widget.onImageAspect?.call(dimensions.width / dimensions.height);
      }
      if (!_isVideo) {
        _isVideo = _isVideoLikeMediaReference(model.imageUrl.toLowerCase());
      }
      if (!_isVideo &&
          dimensions != null &&
          dimensions.width > 0 &&
          dimensions.height > 0) {
        _reportAspect(dimensions.width / dimensions.height);
      }
      setState(() {
        _loading = false;
      });
      if (!_isVideo) _measureImageAspect(model.imageUrl);
    } catch (error) {
      FeedMediaDiagnostics.log(
        'card.playbackState.failed',
        'id=${FeedMediaDiagnostics.shortId(_mediaId)} error=${error.runtimeType}',
      );
      if (!mounted) return;
      _videoPlaybackState = const VideoPlaybackState(
        status: VideoPlaybackStatus.failed,
        message: 'Unable to load video playback state.',
      );
      setState(() {
        _imageModel = null;
        _hasVideoInitError = _isVideo;
        _loading = false;
      });
    }
  }

  Future<void> _retryVideoLoad() async {
    if (!_isVideo || _isInitializing || _videoPlaybackState.isProcessing) {
      return;
    }

    _cancelPlaybackUpgradePoll();
    _disposeVideo(rebuild: false);
    if (mounted) {
      setState(() {
        _loading = true;
        _hasVideoInitError = false;
      });
    } else {
      _loading = true;
      _hasVideoInitError = false;
    }
    _videoPlaybackState = VideoPlaybackState.unavailable;

    await _loadMedia();
    if (!mounted) return;

    if (_imageModel?.imageUrl.trim().isNotEmpty == true) {
      _resumeVideoIfReady();
      return;
    }

    setState(() {});
  }

  Future<void> _initVideo() async {
    if (_isInitialized || _isInitializing || !_isVideo || _hasVideoInitError) {
      return;
    }
    final resolvedVideoUrl = ImageRepository.sanitizeImageReference(
      _imageModel?.imageUrl,
      allowFileId: false,
    );
    _setSourceDiagnostics(resolvedVideoUrl);

    final videoUri = _tryParsePlayableVideoUri(resolvedVideoUrl);
    final hasValidVideoUrl =
        resolvedVideoUrl.isNotEmpty &&
        videoUri != null &&
        (videoUri.scheme == 'http' || videoUri.scheme == 'https') &&
        videoUri.host.isNotEmpty;
    if (!hasValidVideoUrl) {
      if (mounted) {
        setState(() {
          _hasVideoInitError = true;
        });
      }
      return;
    }

    _isInitializing = true;

    final int initToken = ++_videoInitToken;
    final initTook = Stopwatch()..start();
    final diagId = FeedMediaDiagnostics.shortId(_mediaId);

    try {
      final cachedController = FeedVideoControllerCache.take(
        _controllerCacheKey,
      );
      FeedMediaDiagnostics.log(
        'card.init.begin',
        'id=$diagId fromCache=${cachedController != null}',
      );
      if (cachedController != null) {
        if (!mounted || initToken != _videoInitToken) {
          _disposeControllerSafely(cachedController);
          return;
        }
        _adoptInitializedController(cachedController);
        return;
      }

      // Waits for a free slot; null means this card scrolled away meanwhile
      // and no player was created for it.
      final controller = await VideoInitGate.run(
        () => VideoStreamSupport.createAndInitializeNetworkController(
          videoUri,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        ),
        shouldRun: () => mounted && initToken == _videoInitToken,
      );
      if (controller == null) {
        FeedMediaDiagnostics.log(
          'card.init.skipped',
          'id=$diagId card scrolled away before its turn ${initTook.elapsedMilliseconds}ms',
        );
        return;
      }

      if (!mounted || initToken != _videoInitToken) {
        FeedMediaDiagnostics.log(
          'card.init.stale',
          'id=$diagId player ready after the card left ${initTook.elapsedMilliseconds}ms',
        );
        controller.dispose();
        return;
      }
      FeedMediaDiagnostics.log(
        'card.init.ready',
        'id=$diagId ${initTook.elapsedMilliseconds}ms',
      );
      _adoptInitializedController(controller);
    } catch (error) {
      FeedMediaDiagnostics.log(
        'card.init.error',
        'id=$diagId ${initTook.elapsedMilliseconds}ms error=${error.runtimeType}',
      );
      final recoveredWithFallback =
          await _tryInitializeDirectFallbackController(
            initToken,
            failedSource: resolvedVideoUrl,
          );
      if (recoveredWithFallback) {
        return;
      }
      if (mounted && initToken == _videoInitToken) {
        _videoPlaybackState = const VideoPlaybackState(
          status: VideoPlaybackStatus.failed,
          message: 'Unable to start HLS playback.',
        );
        _hasVideoInitError = true;
      }
    } finally {
      // A newer init (after a dispose) owns the flag; do not clear it.
      if (initToken == _videoInitToken) _isInitializing = false;
      if (mounted) setState(() {});
    }
  }

  Future<bool> _tryInitializeDirectFallbackController(
    int initToken, {
    required String failedSource,
  }) async {
    final fallbackUrl = _resolveDirectFallbackVideoUrl(
      _videoPlaybackState,
      excludeUrl: failedSource,
    );
    if (fallbackUrl.isEmpty) {
      return false;
    }

    final fallbackUri = _tryParsePlayableVideoUri(fallbackUrl);
    if (fallbackUri == null) {
      return false;
    }

    try {
      final fallbackController = await VideoInitGate.run(
        () => VideoStreamSupport.createAndInitializeNetworkController(
          fallbackUri,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        ),
        shouldRun: () => mounted && initToken == _videoInitToken,
      );
      if (fallbackController == null) return true;
      if (!mounted || initToken != _videoInitToken) {
        fallbackController.dispose();
        return true;
      }
      _adoptInitializedController(fallbackController);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _onVideoControllerTick() {
    if (isWidgetTreeBusy) {
      runAfterFrame(() {
        if (mounted) _onVideoControllerTick();
      });
      return;
    }
    final controller = _videoController;
    if (controller == null || !controller.value.isInitialized) return;
    final value = controller.value;
    PlaybackBufferingGate.report(this, value.isPlaying && value.isBuffering);

    final isPlaybackAtEnd = _isPlaybackAtEnd(value);
    if (isPlaybackAtEnd != _isFinished && mounted) {
      setState(() => _isFinished = isPlaybackAtEnd);
    }
  }

  void _disposeVideo({bool rebuild = true}) {
    PlaybackBufferingGate.release(this);
    _cancelPlaybackUpgradePoll();
    _videoInitToken++;
    _disposeTimer?.cancel();
    _disposeTimer = null;
    _initDebounce?.cancel();
    _initDebounce = null;
    final controller = _videoController;
    FeedMediaDiagnostics.log(
      'card.dispose',
      'id=${FeedMediaDiagnostics.shortId(_mediaId)} hadPlayer=${controller != null} initialized=${controller != null && _canCacheController(controller)}',
    );
    controller?.removeListener(_onVideoControllerTick);
    final shouldDisposeController = !_controllerLeasedToFullscreen;
    _videoController = null;
    _isInitialized = false;
    _isInitializing = false;
    _isFinished = false;
    _isReplaying = false;
    _hasVideoInitError = false;
    _isCurrentSourceLikelyHls = false;

    if (rebuild && mounted) {
      setState(() {});
    }

    if (!shouldDisposeController) return;

    if (_canCacheController(controller)) {
      _storeControllerInCache(controller);
      return;
    }

    if (rebuild && mounted) {
      _disposeControllerAfterFrame(controller);
      return;
    }

    _disposeControllerSafely(controller);
  }

  bool _canCacheController(VideoPlayerController? controller) {
    if (controller == null) return false;
    try {
      return controller.value.isInitialized;
    } catch (_) {
      return false;
    }
  }

  void _storeControllerInCache(VideoPlayerController? controller) {
    if (controller == null) return;
    final key = _controllerCacheKey;
    if (isWidgetTreeBusy) {
      // Pausing notifies every listener of the controller at once; while the
      // tree is torn down a listener that calls setState would throw.
      runAfterFrame(() => _parkController(controller, key));
      return;
    }
    _parkController(controller, key);
  }

  void _parkController(VideoPlayerController controller, String key) {
    try {
      controller.pause();
    } catch (_) {
      _disposeControllerSafely(controller);
      return;
    }

    FeedVideoControllerCache.store(key, controller);
  }

  void _onFocusChanged() {
    // Focus moves on when a card is disposed, which happens while the tree is
    // locked: starting or resuming a video then would call setState too early.
    if (isWidgetTreeBusy) {
      runAfterFrame(() {
        if (mounted) _onFocusChanged();
      });
      return;
    }
    final focused = identical(FeedVideoFocus.instance.focused.value, this);
    if (focused == _hasFocus) return;
    _hasFocus = focused;
    if (!mounted) return;
    // The loader on the poster follows focus (see _showVideoLoader).
    if (!_isInitialized) setState(() {});
    if (focused) {
      _resumeVideoIfReady();
    } else {
      _initDebounce?.cancel();
      _initDebounce = null;
      _videoController?.pause();
    }
  }

  /// Starts the player only after the card has stayed visible for a moment, so
  /// cards flung past during a fast scroll never create one.
  void _scheduleVideoInit() {
    if (_isInitialized || _isInitializing) return;
    // A parked controller is adopted at once: nothing is created, so there is
    // nothing to hold back.
    if (FeedVideoControllerCache.contains(_controllerCacheKey)) {
      _initDebounce?.cancel();
      _initDebounce = null;
      _initVideo();
      return;
    }
    if (_initDebounce?.isActive == true) return;
    _initDebounce = Timer(const Duration(milliseconds: 180), () {
      _initDebounce = null;
      if (!mounted || !_isVisibleForPlayback) return;
      _initVideo();
    });
  }

  void _resumeVideoIfReady() {
    if (_hasVideoInitError ||
        !_isVisibleForPlayback ||
        !_hasFocus ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final controller = _videoController;
    if (controller == null || !controller.value.isInitialized) {
      _scheduleVideoInit();
      return;
    }

    if (_isFinished && mounted) {
      setState(() {
        _isFinished = false;
      });
    } else {
      _isFinished = false;
    }

    controller
      ..setVolume(_isMuted ? 0 : 1)
      ..play();
  }

  @override
  Widget build(BuildContext context) {
    // A video shows its poster from the first frame, in the same block it will
    // play in, so nothing changes when the playback state arrives. No animated
    // loader here: every card of a long list passes through this, and the
    // lookup is short.
    if (_loading) {
      return _isVideo
          ? _videoFrame(_videoLoadingPlaceholder(showLoader: false))
          : _placeholder();
    }

    if (_isVideo) {
      if (_videoPlaybackState.isProcessing && !_hasProcessingPlaybackFallback) {
        return _videoProcessingPlaceholder();
      }
      if (_imageModel == null || _imageModel!.imageUrl.trim().isEmpty) {
        return _videoErrorPlaceholder();
      }
      return VisibilityDetector(
        key: _visibilityKey,
        onVisibilityChanged: (info) {
          if (!mounted || _controllerLeasedToFullscreen) return;
          final viewportHeight =
              Scrollable.maybeOf(
                context,
                axis: Axis.vertical,
              )?.position.viewportDimension ??
              MediaQuery.sizeOf(context).height;
          // A natural-height video can be taller than the viewport. Measure
          // visibility against the area the user can actually see at once.
          final visibleFraction =
              widget.showWholeMedia &&
                      viewportHeight.isFinite &&
                      viewportHeight > 0 &&
                      info.size.height > viewportHeight
                  ? (info.visibleFraction * info.size.height / viewportHeight)
                      .clamp(0.0, 1.0)
                      .toDouble()
                  : info.visibleFraction;
          FeedMediaDiagnostics.log(
            'card.visibility',
            'id=${FeedMediaDiagnostics.shortId(_mediaId)} frac=${info.visibleFraction.toStringAsFixed(2)} init=$_isInitialized initializing=$_isInitializing',
          );
          final playThreshold =
              widget.autoplayVisibilityThreshold.clamp(0.05, 1.0).toDouble();
          final pauseThreshold = math.max(0.05, playThreshold - 0.18);
          // Focus first: it decides whether this card may play at all, and
          // pauses the card that loses it.
          FeedVideoFocus.instance.report(
            this,
            visibleFraction,
            playFraction: playThreshold,
            keepFraction: pauseThreshold,
          );
          if (visibleFraction >= playThreshold) {
            _isVisibleForPlayback = true;
            _disposeTimer?.cancel();
            _resumeVideoIfReady();
            _schedulePlaybackUpgradePollIfNeeded();
          } else if (visibleFraction <= pauseThreshold &&
              visibleFraction > 0.0) {
            _isVisibleForPlayback = false;
            _initDebounce?.cancel();
            _disposeTimer?.cancel();
            _cancelPlaybackUpgradePoll();
            _videoController?.pause();
          } else if (visibleFraction == 0.0) {
            _isVisibleForPlayback = false;
            _initDebounce?.cancel();
            _videoController?.pause();
            _disposeTimer?.cancel();
            _cancelPlaybackUpgradePoll();
            _disposeTimer = Timer(const Duration(milliseconds: 300), () {
              if (!mounted) return;
              // A fullscreen route hides the feed temporarily. Keep its
              // initialized controller so returning does not load it again.
              if (ModalRoute.of(context)?.isCurrent == false) {
                _videoController?.pause();
                return;
              }
              _disposeVideo();
            });
          }
        },
        child: _buildVideo(),
      );
    }

    if (_imageModel == null || _imageModel!.imageUrl.trim().isEmpty) {
      return _placeholder();
    }

    return _buildImage();
  }

  Widget _buildVideo() {
    return GestureDetector(
      onTap: () {
        final resolvedVideoUrl = _imageModel?.imageUrl.trim() ?? '';
        if (resolvedVideoUrl.isEmpty) return;
        final fullscreenVideoUrl =
            _tryParsePlayableVideoUri(resolvedVideoUrl)?.toString() ?? '';

        if (_isFinished && _videoController != null) {
          // Hide the replay overlay immediately
          setState(() {
            _isFinished = false;
            _isReplaying = true;
          });

          _videoController!
            ..seekTo(Duration.zero)
            ..play().then((_) {
              if (mounted) {
                setState(() {
                  _isReplaying = false;
                });
              }
            });

          return;
        }

        final transferredController =
            _canHandOffToFullscreen(_videoController) ? _videoController : null;
        if (transferredController != null) {
          _disposeTimer?.cancel();
          if (mounted) {
            setState(() {
              _controllerLeasedToFullscreen = true;
            });
          } else {
            _controllerLeasedToFullscreen = true;
          }
        } else {
          _videoController?.pause();
        }
        final normalizedMediaId = _mediaId.trim();
        final effectiveVideoFeedItems =
            widget.feedVideoItems.isNotEmpty
                ? widget.feedVideoItems
                : <VideoFeedItem>[
                  VideoFeedItem(
                    fileId:
                        normalizedMediaId.isNotEmpty
                            ? normalizedMediaId
                            : resolvedVideoUrl,
                    postId:
                        widget.postId?.trim().isNotEmpty == true
                            ? widget.postId!.trim()
                            : null,
                    groupId:
                        widget.groupId?.trim().isNotEmpty == true
                            ? widget.groupId!.trim()
                            : null,
                    authorId:
                        widget.authorId?.trim().isNotEmpty == true
                            ? widget.authorId!.trim()
                            : null,
                    authorNickname: widget.authorUsername,
                    authorUseNickname: widget.authorUseNickname,
                    authorFullName:
                        widget.authorName?.trim().isNotEmpty == true
                            ? widget.authorName!.trim()
                            : null,
                    authorProfilePicFileId:
                        widget.authorProfilePicFileId?.trim().isNotEmpty == true
                            ? widget.authorProfilePicFileId!.trim()
                            : null,
                    authorUserLevel: widget.authorUserLevel,
                    postContent:
                        widget.content?.trim().isNotEmpty == true
                            ? widget.content!.trim()
                            : null,
                    commentCount: widget.initialCommentCount,
                    shareCount: widget.initialShareCount,
                    viewCount: widget.initialViewCount,
                  ),
                ];
        unawaited(
          prewarmFullscreenVideoFeed(
            containerName: widget.containerName,
            videoFeedItems: effectiveVideoFeedItems,
            currentVideoFileId:
                normalizedMediaId.isNotEmpty ? normalizedMediaId : null,
            currentVideoUrl: fullscreenVideoUrl,
          ),
        );
        Navigator.push(
          context,
          MaterialPageRoute(
            builder:
                (_) => FullScreenVideoPlayer(
                  videoUrl: fullscreenVideoUrl,
                  videoFeedItems: effectiveVideoFeedItems,
                  hydrateWithGlobalFeed: widget.hydrateVideoFeedWithGlobalPosts,
                  initialVideoController: transferredController,
                  currentVideoFileId: _mediaId,
                  containerName: widget.containerName,
                ),
          ),
        ).then((_) {
          if (mounted) {
            setState(() {
              _controllerLeasedToFullscreen = false;
              _isFinished = false;
            });
          } else {
            _controllerLeasedToFullscreen = false;
            _isFinished = false;
          }
          final returnedController = _videoController;
          if (mounted && returnedController != null) {
            try {
              returnedController
                ..setVolume(_isMuted ? 0 : 1)
                ..play();
            } catch (_) {
              _videoController = null;
              setState(() {});
              if (_isVideo) {
                _initVideo();
              }
            }
          } else if (mounted && _isVideo) {
            _initVideo();
          }
        });
      },
      child: _videoFrame(_buildVideoSurface()),
    );
  }

  /// The block a video sits in: always the same size, on black.
  Widget _videoFrame(Widget child) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(_radius),
      child: ColoredBox(
        color: Colors.black,
        child: SizedBox(
          height: widget.mediaHeight,
          width: double.infinity,
          child: child,
        ),
      ),
    );
  }

  Widget _buildVideoSurface() {
    if (_controllerLeasedToFullscreen) {
      return Container(
        color: Colors.black,
        alignment: Alignment.center,
        child: const Icon(
          Icons.open_in_full_rounded,
          color: Colors.white54,
          size: 28,
        ),
      );
    }

    final controller = _videoController;
    if (controller?.value.isInitialized == true) {
      // Keyed by the controller itself. A key built from the controller's
      // text would carry its whole value (position, buffering), so it changed
      // with every tick and the player view was torn down and rebuilt each
      // time, which shows as black flashes.
      return ValueListenableBuilder<VideoPlayerValue>(
        key: ObjectKey(controller),
        valueListenable: controller!,
        builder: (context, value, _) {
          final size = value.size;
          final safeWidth = size.width > 0 ? size.width : 1.0;
          final safeHeight = size.height > 0 ? size.height : 1.0;
          final videoFit =
              widget.showWholeMedia
                  ? feedVideoFitInBlock(safeWidth / safeHeight)
                  : VideoStreamSupport.preferredFeedBoxFitForDimensions(
                    safeWidth,
                    safeHeight,
                    preserveAspectRatio: widget.preserveVideoAspectRatio,
                  );
          return Stack(
            fit: StackFit.expand,
            children: [
              FittedBox(
                fit: videoFit,
                alignment: Alignment.center,
                child: SizedBox(
                  width: safeWidth,
                  height: safeHeight,
                  child: VideoPlayer(
                    controller,
                    key: ObjectKey(controller),
                  ),
                ),
              ),
              // Keeps the poster up until the first frame is on screen, so the
              // texture's initial black frame is never visible.
              // Removed (not just faded) once playing, so the decoded poster
              // is not held in memory for every card in a long feed.
              if (value.position == Duration.zero && !_isFinished)
                Positioned.fill(
                  child: IgnorePointer(
                    child: VideoPoster(
                      containerName: widget.containerName,
                      fileId: _mediaId,
                      videoUrl: _posterSourceUrl,
                      fit: videoFit,
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                ),
              if (value.isBuffering && !_isFinished)
                const Center(
                  child: _VeryfydVideoLoader(
                    size: 46,
                    logoSize: 20,
                    strokeWidth: 2.4,
                  ),
                ),
              _muteButton(),
              if (_isFinished)
                Center(
                  child: GestureDetector(
                    onTap: () {
                      setState(() {
                        _isFinished = false;
                        _isReplaying = true;
                      });
                      controller
                        ..seekTo(Duration.zero)
                        ..play().then((_) {
                          if (mounted) {
                            setState(() => _isReplaying = false);
                          }
                        });
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.4),
                        shape: BoxShape.circle,
                      ),
                      padding: const EdgeInsets.all(12),
                      child: const Icon(
                        Icons.replay,
                        color: Colors.white,
                        size: 48,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      );
    }

    return _hasVideoInitError ? _videoErrorPlaceholder() : _videoPlaceholder();
  }

  Widget _muteButton() {
    // Place mute control at the top-right. If options (3 dots) exist, place it right below.
    final topOffset = widget.hasTopRightOptionsMenu ? 56.0 : 12.0;

    return Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: EdgeInsets.only(top: topOffset, right: 12),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            setState(() {
              GlobalVideoSettings.toggleMute();
              _videoController?.setVolume(_isMuted ? 0 : 1);
            });
          },
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.3),
              shape: BoxShape.circle,
            ),
            child: Icon(
              _isMuted ? Icons.volume_off : Icons.volume_up,
              color: Colors.white,
              size: 24,
            ),
          ),
        ),
      ),
    );
  }

  Widget _videoPlaceholder() {
    return _videoLoadingPlaceholder(showLoader: _showVideoLoader);
  }

  /// Whether the poster carries a loader: only while something is being
  /// waited for. Focus means the card is visible enough to play, so the card
  /// in focus waits for its player; every other card just shows its poster,
  /// so a loader never spins over a video nothing is loading.
  bool get _showVideoLoader =>
      !_isInitialized && !_hasVideoInitError && (_isInitializing || _hasFocus);

  /// Source for the poster frame: the direct file when the API gave one, else
  /// the playback URL.
  String get _posterSourceUrl {
    final preview = _sanitizePlayableVideoUrl(_videoPlaybackState.previewUrl);
    if (preview.isNotEmpty) return preview;
    return _imageModel?.imageUrl.trim() ?? '';
  }

  /// Poster frame with a small loader on top, like Facebook and TikTok show
  /// before a video starts, instead of a bare black box.
  Widget _videoLoadingPlaceholder({required bool showLoader}) {
    return Stack(
      fit: StackFit.expand,
      children: [
        VideoPoster(
          containerName: widget.containerName,
          fileId: _mediaId,
          videoUrl: _posterSourceUrl,
          // Same fit as the playing video, so the picture does not change size
          // (zoomed in, then out) when playback starts.
          fit:
              widget.showWholeMedia
                  ? feedVideoFitInBlock(
                    _descriptorAspectRatio(widget.fileId) ??
                        FeedVideoAspectCache.get(_mediaId),
                  )
                  : BoxFit.cover,
          // The poster frame tells the block the video's shape before the
          // player is up, so the block is not resized when playback starts.
          onAspect: _reportAspect,
        ),
        if (showLoader) const Center(child: _VeryfydVideoLoader()),
      ],
    );
  }

  Widget _videoProcessingPlaceholder() {
    return _videoLoadingPlaceholder(showLoader: true);
  }

  Widget _videoErrorPlaceholder() {
    return Container(
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white70, size: 30),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                _videoPlaybackMessage(preferFailureMessage: true),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                ),
              ),
            ),
            if (!_videoPlaybackState.isProcessing) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () {
                  unawaited(_retryVideoLoad());
                },
                icon: const Icon(Icons.refresh, color: Colors.white),
                label: const Text(
                  'Refresh stream',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// A picture whose shape the post, the cache and the server did not give
  /// (an older picture, or a reply without its size) is measured from the
  /// picture itself once it is read for display. Best effort: if it cannot be
  /// read the card stays on its standard block.
  void _measureImageAspect(String url) {
    if (_imageAspect != null || url.trim().isEmpty) return;
    try {
      final stream = feedPictureProvider(url).resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, _) {
          stream.removeListener(listener);
          final image = info.image;
          if (!mounted || image.width <= 0 || image.height <= 0) return;
          _reportAspect(image.width / image.height);
          // The picture's fit depends on its shape, now remembered.
          void refresh() {
            if (mounted) setState(() {});
          }

          if (isWidgetTreeBusy) {
            runAfterFrame(refresh);
          } else {
            refresh();
          }
        },
        onError: (_, _) => stream.removeListener(listener),
      );
      stream.addListener(listener);
    } catch (_) {}
  }

  /// Shape of the picture, from what the post or the server said about it.
  double? get _imageAspect {
    final dimensions = _imageModel?.metadata?.dimensions;
    if (dimensions != null && dimensions.width > 0 && dimensions.height > 0) {
      return dimensions.width / dimensions.height;
    }
    return _descriptorAspectRatio(widget.fileId) ??
        FeedVideoAspectCache.get(_mediaId);
  }

  Widget _buildImage() {
    final currentImageIndex = widget.allFileIds.indexOf(widget.fileId);
    final safeImageIndex = currentImageIndex >= 0 ? currentImageIndex : 0;

    return GestureDetector(
      onTap:
          widget.enableFullscreenView
              ? () {
                if (widget.preferFullscreenImageViewer) {
                  final resolvedImageUrl = _imageModel?.imageUrl.trim() ?? '';
                  if (resolvedImageUrl.isEmpty) return;

                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      settings: const RouteSettings(name: 'fullscreen_image'),
                      builder:
                          (_) => FullScreenImageViewer(
                            profilePicFileId: _mediaId,
                            imageUrl: resolvedImageUrl,
                            content: widget.content,
                            preserveAspectRatio: true,
                            allImageFileIds: widget.allFileIds,
                            imageIndex: safeImageIndex,
                            postId: widget.postId,
                            initialReactionId: widget.initialReactionId,
                            initialReactionCount: widget.initialReactionCount,
                            initialCommentCount: widget.initialCommentCount,
                            initialShareCount: widget.initialShareCount,
                            initialViewCount: widget.initialViewCount,
                            isVerifiedUser: widget.isVerifiedUser,
                            authorId: widget.authorId,
                            authorName: widget.authorName,
                            authorUsername: widget.authorUsername,
                            authorUseNickname: widget.authorUseNickname,
                            authorProfilePicFileId:
                                widget.authorProfilePicFileId,
                            authorUserLevel: widget.authorUserLevel,
                          ),
                    ),
                  );
                  return;
                }

                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder:
                        (_) => PhotoGalleryViewer(
                          imageFileIds: widget.allFileIds,
                          initialIndex: safeImageIndex,
                          containerName: widget.containerName,
                          content: widget.content,
                          postId: widget.postId,
                          initialReactionId: widget.initialReactionId,
                          initialReactionCount: widget.initialReactionCount,
                          initialCommentCount: widget.initialCommentCount,
                          initialShareCount: widget.initialShareCount,
                          initialViewCount: widget.initialViewCount,
                          isVerifiedUser: widget.isVerifiedUser,
                          authorId: widget.authorId,
                          authorName: widget.authorName,
                          authorUsername: widget.authorUsername,
                          authorUseNickname: widget.authorUseNickname,
                          authorProfilePicFileId: widget.authorProfilePicFileId,
                          authorUserLevel: widget.authorUserLevel,
                        ),
                  ),
                );
              }
              : null,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_radius),
        child: CachedNetworkImage(
          imageUrl: _imageModel!.imageUrl,
          cacheKey: stableImageCacheKey(_imageModel!.imageUrl),
          fit: widget.showWholeMedia ? BoxFit.contain : BoxFit.cover,
          imageBuilder:
              widget.showWholeMedia
                  ? (context, provider) => _FeedAspectImage(
                    image: provider,
                    onAspect: widget.onImageAspect,
                  )
                  : null,
          memCacheWidth: 1080,
          filterQuality: FilterQuality.low,
          // A picture that arrives after its placeholder fades in; one already
          // in memory shows at once.
          fadeInDuration: const Duration(milliseconds: 180),
          fadeOutDuration: const Duration(milliseconds: 120),
          placeholder: (context, url) {
            return Container(
              color: Colors.black,
              alignment: Alignment.center,
              // Its own layer: the spinner repaints every frame, and
              // would otherwise repaint the whole card.
              child: const RepaintBoundary(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                ),
              ),
            );
          },
          errorWidget:
              (_, _, _) => Container(
                color: Colors.black,
                alignment: Alignment.center,
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white54,
                      size: 36,
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Media unavailable',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
        ),
      ),
    );
  }

  /// Black with the same small loader as the picture's own placeholder, so the
  /// two look alike and the block does not flash white, then black.
  Widget _placeholder() {
    return Container(
      height: widget.mediaHeight,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(_radius),
      ),
      alignment: Alignment.center,
      child: const RepaintBoundary(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

/// Reads dimensions from the same cached image used for painting. Resolving the
/// provider shares Flutter's image cache; it does not request media metadata.
class _FeedAspectImage extends StatefulWidget {
  const _FeedAspectImage({required this.image, this.onAspect});

  final ImageProvider image;
  final ValueChanged<double>? onAspect;

  @override
  State<_FeedAspectImage> createState() => _FeedAspectImageState();
}

class _FeedAspectImageState extends State<_FeedAspectImage> {
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener((info, _) {
    widget.onAspect?.call(info.image.width / info.image.height);
    info.dispose();
  }, onError: (Object error, StackTrace? stack) {});

  void _resolve() {
    final next = widget.image.resolve(createLocalImageConfiguration(context));
    if (_stream?.key == next.key) return;
    _stream?.removeListener(_listener);
    _stream = next;
    next.addListener(_listener);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _FeedAspectImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _resolve();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Image(
    image: widget.image,
    fit: BoxFit.contain,
    filterQuality: FilterQuality.low,
  );
}

class _VeryfydVideoLoader extends StatefulWidget {
  const _VeryfydVideoLoader({
    this.size = 54,
    this.logoSize = 26,
    this.strokeWidth = 2.6,
  });

  final double size;
  final double logoSize;
  final double strokeWidth;

  @override
  State<_VeryfydVideoLoader> createState() => _VeryfydVideoLoaderState();
}

class _VeryfydVideoLoaderState extends State<_VeryfydVideoLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotationController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat();

  @override
  void dispose() {
    _rotationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final surfaceSize = math.max(
      widget.size - (widget.strokeWidth * 5.5),
      widget.logoSize + 14,
    );
    // The spinner repaints every frame; without its own layer that repaint
    // takes the whole card (header, poster, caption, actions) with it.
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Center(
          child: Container(
            width: surfaceSize,
            height: surfaceSize,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.88),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: AnimatedBuilder(
              animation: _rotationController,
              child: Image.asset(
                AppColors.logoPath,
                width: widget.logoSize,
                height: widget.logoSize,
                fit: BoxFit.contain,
              ),
              builder: (context, child) {
                final angle = _rotationController.value * 2 * math.pi;
                return Transform(
                  alignment: Alignment.center,
                  transform:
                      Matrix4.identity()
                        ..setEntry(3, 2, 0.0012)
                        ..rotateY(angle),
                  child: child,
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
