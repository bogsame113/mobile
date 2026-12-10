import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';
import 'package:veryfyd/shared/media/feed_media_diagnostics.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/widgets/video_thumbnail.dart';

/// The still frame shown while a video is loading, like the cover Facebook and
/// TikTok show before playback. It sits on [backgroundColor] and fades in once
/// the frame is ready, so a video that has no thumbnail looks as it did before.
///
/// The frame is taken from the video's original file (read through the same
/// signed URL as any uploaded file), which the platform thumbnailers can open
/// over HTTP. An HLS playlist usually cannot be, so [videoUrl] is only the
/// fallback.
class VideoPoster extends StatefulWidget {
  const VideoPoster({
    super.key,
    this.containerName,
    this.fileId,
    this.videoUrl,
    this.fit = BoxFit.cover,
    this.backgroundColor = Colors.black,
    this.onAspect,
  });

  /// Called with the frame's width over height once it is ready, so a card can
  /// take the video's shape before its player exists.
  final ValueChanged<double>? onAspect;

  /// Container and file id of the uploaded video; the preferred source.
  final String? containerName;
  final String? fileId;

  /// Playable URL of the video, tried when the original file gave no frame.
  final String? videoUrl;
  final BoxFit fit;

  /// Shown until the frame is ready. Use [Colors.transparent] when the poster
  /// is laid over a video, so a missing poster does not hide the video itself.
  final Color backgroundColor;

  /// Height asked of the thumbnail generator and decoded in memory. A poster
  /// sits under a loader for a moment, so a small one is enough, and every
  /// card in a long feed holds its own.
  static const int posterHeight = 480;

  static const int _maxRemembered = 48;
  static final LinkedHashMap<String, File> _remembered =
      LinkedHashMap<String, File>();
  static final Map<String, Future<File?>> _inFlight = <String, Future<File?>>{};

  static File? _recall(String key) {
    final file = _remembered.remove(key);
    if (file == null) return null;
    if (!file.existsSync()) return null;
    _remembered[key] = file;
    return file;
  }

  static void _remember(String key, File file) {
    _remembered.remove(key);
    _remembered[key] = file;
    while (_remembered.length > _maxRemembered) {
      _remembered.remove(_remembered.keys.first);
    }
  }

  @override
  State<VideoPoster> createState() => _VideoPosterState();
}

class _VideoPosterState extends State<VideoPoster> {
  File? _file;
  String _loadedKey = '';

  /// Same key for the same video however it is signed.
  static String _keyFor(VideoPoster poster) {
    final fileId = (poster.fileId ?? '').trim();
    if (fileId.isNotEmpty) {
      return 'file:${(poster.containerName ?? '').trim()}/$fileId';
    }
    final url = (poster.videoUrl ?? '').trim();
    return url.isEmpty ? '' : 'url:${stableImageCacheKey(url)}';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(VideoPoster oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_keyFor(widget) != _keyFor(oldWidget)) _load();
  }

  Future<void> _load() async {
    final key = _keyFor(widget);
    _loadedKey = key;
    if (key.isEmpty) {
      if (_file != null) setState(() => _file = null);
      return;
    }

    final remembered = VideoPoster._recall(key);
    if (remembered != null) {
      if (_file?.path != remembered.path) setState(() => _file = remembered);
      _announceAspect(remembered);
      return;
    }

    final file = await (VideoPoster._inFlight[key] ??= _resolve(
      key,
      containerName: (widget.containerName ?? '').trim(),
      fileId: (widget.fileId ?? '').trim(),
      videoUrl: (widget.videoUrl ?? '').trim(),
    ).whenComplete(() {
      // Block body: returning the removed future would make it await itself.
      VideoPoster._inFlight.remove(key);
    }));

    if (!mounted || file == null || _loadedKey != key) return;
    setState(() => _file = file);
    _announceAspect(file);
  }

  /// Reads the frame's size and passes its shape on. Best effort: a frame that
  /// cannot be read just leaves the card on its standard block.
  void _announceAspect(File file) {
    if (widget.onAspect == null) return;
    try {
      // Read the way the frame is shown (same height), so the picture decoded
      // once is the one on screen and this adds no second copy.
      final stream = ResizeImage.resizeIfNeeded(
        null,
        VideoPoster.posterHeight,
        FileImage(file),
      ).resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, _) {
          stream.removeListener(listener);
          final image = info.image;
          if (mounted && image.width > 0 && image.height > 0) {
            widget.onAspect?.call(image.width / image.height);
          }
        },
        onError: (_, _) => stream.removeListener(listener),
      );
      stream.addListener(listener);
    } catch (_) {}
  }

  static Future<File?> _resolve(
    String key, {
    required String containerName,
    required String fileId,
    required String videoUrl,
  }) async {
    final candidates = <String>[];
    final took = Stopwatch()..start();
    final id = FeedMediaDiagnostics.shortId(fileId);
    FeedMediaDiagnostics.log('poster.begin', 'id=$id');

    if (containerName.isNotEmpty && fileId.isNotEmpty) {
      try {
        final model = await ImageRepository().getImageFileUrl(
          containerName,
          fileId,
          includeMetadata: false,
        );
        final original = model.imageUrl.trim();
        if (original.isNotEmpty) candidates.add(original);
      } catch (_) {
        // Fall back to the playback URL below.
      }
    }
    if (videoUrl.isNotEmpty && !candidates.contains(videoUrl)) {
      candidates.add(videoUrl);
    }

    FeedMediaDiagnostics.log('poster.lookup', 'id=$id candidates=${candidates.length} ${took.elapsedMilliseconds}ms');
    for (final candidate in candidates) {
      final file = await generateVideoThumbnail(
        candidate,
        maxHeight: VideoPoster.posterHeight,
        quality: 70,
      );
      if (file != null) {
        FeedMediaDiagnostics.log('poster.ready', 'id=$id total=${took.elapsedMilliseconds}ms');
        VideoPoster._remember(key, file);
        return file;
      }
    }
    FeedMediaDiagnostics.log('poster.none', 'id=$id total=${took.elapsedMilliseconds}ms (no frame)');
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    return ColoredBox(
      color: widget.backgroundColor,
      child: SizedBox.expand(
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 180),
          opacity: file == null ? 0 : 1,
          child:
              file == null
                  ? const SizedBox.shrink()
                  : Image.file(
                    file,
                    fit: widget.fit,
                    alignment: Alignment.center,
                    cacheHeight: VideoPoster.posterHeight,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
        ),
      ),
    );
  }
}
