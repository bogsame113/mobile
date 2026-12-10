import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

/// One still frame of a video file on the phone, with no player behind it.
///
/// Used where a picked video is only shown, never played: a player would have
/// to decode a possibly very large file. The frame comes from the platform's
/// thumbnail generator, which reads only what it needs, and it never throws:
/// on any trouble (or no answer in [timeout]) a plain placeholder is shown.
class LocalVideoThumbnail extends StatefulWidget {
  const LocalVideoThumbnail({
    super.key,
    required this.file,
    this.maxHeight = 480,
    this.timeout = const Duration(seconds: 8),
  });

  final File file;
  final int maxHeight;
  final Duration timeout;

  @override
  State<LocalVideoThumbnail> createState() => _LocalVideoThumbnailState();
}

class _LocalVideoThumbnailState extends State<LocalVideoThumbnail> {
  Uint8List? _bytes;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant LocalVideoThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.path != widget.file.path) {
      _bytes = null;
      _failed = false;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final path = widget.file.path;
    Uint8List? bytes;
    try {
      bytes = await VideoThumbnail.thumbnailData(
        video: path,
        imageFormat: ImageFormat.JPEG,
        maxHeight: widget.maxHeight,
        quality: 70,
      ).timeout(widget.timeout);
    } catch (_) {
      bytes = null;
    }
    if (!mounted || widget.file.path != path) return;
    setState(() {
      _bytes = (bytes != null && bytes.isNotEmpty) ? bytes : null;
      _failed = _bytes == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return ColoredBox(
      color: Colors.black12,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (bytes != null)
            Image.memory(
              bytes,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          if (bytes == null)
            Center(
              child: Icon(
                Icons.videocam,
                size: 32,
                color: _failed ? Colors.black45 : Colors.black26,
              ),
            ),
        ],
      ),
    );
  }
}
