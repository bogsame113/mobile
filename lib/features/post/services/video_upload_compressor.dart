import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:veryfyd/shared/media/video_upload_limits.dart';

import 'stall_watchdog.dart';

/// How a video is re-encoded before upload.
@immutable
class VideoCompressionPlan {
  /// Target video bitrate in bits per second.
  final int videoBitrate;

  /// Audio bitrate in bits per second, or 0 when the source has no audio.
  final int audioBitrate;

  /// Longest side of the output in pixels; larger sources are scaled down.
  final int maxLongSide;

  const VideoCompressionPlan({
    required this.videoBitrate,
    required this.audioBitrate,
    required this.maxLongSide,
  });
}

/// Re-encodes a picked video to roughly 40% of its size (about 60% smaller)
/// before it is uploaded, so large camera videos no longer have to be sent,
/// and later transcoded, at full size.
///
/// [compress] never throws. It returns null when the video is left as is
/// (too small to matter, probing or encoding failed, or the result is not
/// smaller), so the caller uploads the original.
class VideoUploadCompressor {
  /// Output size relative to the source (0.4 = 60% smaller).
  static const double targetSizeRatio = 0.4;

  /// Videos below this size are uploaded untouched.
  static const int minSourceBytes = 3 * 1024 * 1024;

  /// Videos above this size are uploaded untouched: re-encoding them on a
  /// phone takes very long and a lot of memory and battery. The server
  /// prepares them for streaming instead.
  static const int maxSourceBytes = VideoUploadLimits.compressMaxSourceBytes;

  static const int maxLongSide = 1280;
  static const int audioBitrate = 128000;
  static const int minVideoBitrate = 300000;

  /// The output is at most 1280 px on its long side, where a few Mbit/s look
  /// good. Without a cap, 40% of a 4K recording (tens of Mbit/s) would still be
  /// hundreds of MB for one minute and take very long to send.
  static const int maxVideoBitrate = 3500000;

  /// If even the minimum bitrate would keep more than this share of the
  /// source, the video is already small enough that re-encoding is not worth it.
  static const double _worthwhileRatio = 0.8;

  static const Duration _encodeTimeout = Duration(minutes: 10);

  /// The platform decoder is shared with every player on the phone and can
  /// leave an encode waiting without failing, so silence from it is cut short
  /// and the encode is tried again with the software decoder.
  static const Duration hardwareStallTimeout = Duration(seconds: 20);

  /// The software path is slower to give its first sign of life on a big file.
  static const Duration softwareStallTimeout = Duration(seconds: 45);

  /// Returns the encoding plan, or null when the video should be uploaded as is.
  @visibleForTesting
  static VideoCompressionPlan? plan({
    required int sourceBytes,
    required double durationSeconds,
    required bool hasAudio,
  }) {
    if (sourceBytes < minSourceBytes || sourceBytes > maxSourceBytes) {
      return null;
    }
    if (!durationSeconds.isFinite || durationSeconds <= 0) return null;

    final audio = hasAudio ? audioBitrate : 0;
    final targetTotalBitsPerSecond =
        sourceBytes * 8 * targetSizeRatio / durationSeconds;
    final video = (targetTotalBitsPerSecond - audio).round();
    var videoBitrate = video < minVideoBitrate ? minVideoBitrate : video;
    if (videoBitrate > maxVideoBitrate) videoBitrate = maxVideoBitrate;

    final projectedBytes = (videoBitrate + audio) * durationSeconds / 8;
    if (projectedBytes > sourceBytes * _worthwhileRatio) return null;

    return VideoCompressionPlan(
      videoBitrate: videoBitrate,
      audioBitrate: audio,
      maxLongSide: maxLongSide,
    );
  }

  @visibleForTesting
  static List<String> buildArguments({
    required String inputPath,
    required String outputPath,
    required VideoCompressionPlan plan,
    bool hardwareDecode = false,
    bool hardwareEncode = false,
  }) {
    final longSide = plan.maxLongSide;
    // Scale only when the long side is above the limit; -2 keeps the other
    // side even, which H.264 needs.
    final scale =
        "scale=w='if(gt(iw,ih),min($longSide,iw),-2)':"
        "h='if(gt(iw,ih),-2,min($longSide,ih))'";

    return [
      '-y',
      '-hide_banner',
      '-loglevel',
      'error',
      // Decoding a 4K or HEVC source in software is what uses the most memory
      // and time; the platform decoder does it on dedicated hardware.
      if (hardwareDecode) ...['-hwaccel', 'videotoolbox'],
      '-i',
      inputPath,
      '-map',
      '0:v:0',
      '-map',
      '0:a:0?',
      '-vf',
      scale,
      // A 60 fps recording is sent at 30: half the frames to encode and send
      // (a lower frame rate is left as it is).
      '-fpsmax',
      '30',
      if (hardwareEncode) ...[
        // The phone's video encoder: much faster than x264 in software and
        // easy on memory, which matters for a long 4K camera recording.
        '-c:v',
        'h264_videotoolbox',
        '-b:v',
        '${plan.videoBitrate}',
      ] else ...[
        '-c:v',
        'libx264',
        '-preset',
        'veryfast',
        '-b:v',
        '${plan.videoBitrate}',
        '-maxrate',
        '${(plan.videoBitrate * 1.5).round()}',
        '-bufsize',
        '${plan.videoBitrate * 2}',
      ],
      '-pix_fmt',
      'yuv420p',
      if (plan.audioBitrate > 0) ...[
        '-c:a',
        'aac',
        '-b:a',
        '${plan.audioBitrate}',
      ] else
        '-an',
      '-movflags',
      '+faststart',
      // Some inputs interleave badly and make muxing fail on a full buffer.
      '-max_muxing_queue_size',
      '1024',
      '-dn',
      '-sn',
      outputPath,
    ];
  }

  /// Compresses [source] into a temporary MP4 and returns it, or returns null
  /// when the original should be uploaded. The caller owns (and deletes) the
  /// returned file.
  static Future<File?> compress(
    File source, {
    void Function(double progress)? onProgress,
  }) async {
    File? output;
    try {
      final sourceBytes = await source.length();
      if (sourceBytes < minSourceBytes) return null;

      final probe = await _probe(source.path);
      if (probe == null) return null;

      final compressionPlan = plan(
        sourceBytes: sourceBytes,
        durationSeconds: probe.durationSeconds,
        hasAudio: probe.hasAudio,
      );
      if (compressionPlan == null) return null;

      final tempDir = await getTemporaryDirectory();
      final outputPath = p.join(
        tempDir.path,
        'veryfyd_compressed_${DateTime.now().microsecondsSinceEpoch}.mp4',
      );
      output = File(outputPath);

      final durationMs = (probe.durationSeconds * 1000).round();
      var succeeded = false;
      if (Platform.isIOS) {
        // First the phone's own encoder (fast, light on memory). If it cannot
        // do this video, the software encoder below does what it always did.
        succeeded = await _encode(
          arguments: buildArguments(
            inputPath: source.path,
            outputPath: outputPath,
            plan: compressionPlan,
            hardwareDecode: true,
            hardwareEncode: true,
          ),
          durationMs: durationMs,
          stallTimeout: hardwareStallTimeout,
          onProgress: onProgress,
        );
        if (!succeeded) _deleteQuietly(output);
      }
      if (!succeeded && Platform.isIOS) {
        succeeded = await _encode(
          arguments: buildArguments(
            inputPath: source.path,
            outputPath: outputPath,
            plan: compressionPlan,
            hardwareDecode: true,
          ),
          durationMs: durationMs,
          stallTimeout: hardwareStallTimeout,
          onProgress: onProgress,
        );
        if (!succeeded) _deleteQuietly(output);
      }
      if (!succeeded) {
        _deleteQuietly(output);
        succeeded = await _encode(
          arguments: buildArguments(
            inputPath: source.path,
            outputPath: outputPath,
            plan: compressionPlan,
          ),
          durationMs: durationMs,
          stallTimeout: softwareStallTimeout,
          onProgress: onProgress,
        );
      }

      if (!succeeded || !output.existsSync()) {
        _deleteQuietly(output);
        return null;
      }

      final outputBytes = output.lengthSync();
      if (outputBytes <= 0 || outputBytes >= sourceBytes) {
        _deleteQuietly(output);
        return null;
      }

      return output;
    } catch (_) {
      _deleteQuietly(output);
      return null;
    }
  }

  static Future<_VideoProbe?> _probe(String path) async {
    final session = await FFprobeKit.getMediaInformation(path);
    final information = session.getMediaInformation();
    if (information == null) return null;

    final duration = double.tryParse(information.getDuration() ?? '');
    if (duration == null) return null;

    final streams = information.getStreams();
    final hasVideo = streams.any((stream) => stream.getType() == 'video');
    if (!hasVideo) return null;

    return _VideoProbe(
      durationSeconds: duration,
      hasAudio: streams.any((stream) => stream.getType() == 'audio'),
    );
  }

  static Future<bool> _encode({
    required List<String> arguments,
    required int durationMs,
    required Duration stallTimeout,
    void Function(double progress)? onProgress,
  }) async {
    final completer = Completer<bool>();
    final finished = Completer<void>();
    final watchdog = StallWatchdog(stallTimeout: stallTimeout);
    Timer? watcher;
    int? sessionId;

    Future<void> stopSession() async {
      final id = sessionId;
      if (id == null) return;
      try {
        await FFmpegKit.cancel(id);
      } catch (_) {}
      // Give the cancelled session a moment to let go of the output file
      // before another attempt writes to it.
      try {
        await finished.future.timeout(const Duration(seconds: 3));
      } catch (_) {}
    }

    try {
      final session = await FFmpegKit.executeWithArgumentsAsync(
        arguments,
        (session) async {
          final returnCode = await session.getReturnCode();
          if (!completer.isCompleted) {
            completer.complete(ReturnCode.isSuccess(returnCode));
          }
          if (!finished.isCompleted) finished.complete();
        },
        (log) => watchdog.touch(),
        (statistics) {
          watchdog.touch();
          if (onProgress == null || durationMs <= 0) return;
          onProgress((statistics.getTime() / durationMs).clamp(0.0, 1.0));
        },
      );
      sessionId = session.getSessionId();

      watcher = Timer.periodic(const Duration(seconds: 2), (_) {
        if (completer.isCompleted || !watchdog.isStalled) return;
        completer.complete(false);
      });

      final succeeded = await completer.future.timeout(
        _encodeTimeout,
        onTimeout: () => false,
      );
      if (!succeeded && !finished.isCompleted) await stopSession();
      return succeeded;
    } catch (_) {
      return false;
    } finally {
      watcher?.cancel();
    }
  }

  static void _deleteQuietly(File? file) {
    if (file == null) return;
    try {
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }
}

class _VideoProbe {
  final double durationSeconds;
  final bool hasAudio;

  const _VideoProbe({required this.durationSeconds, required this.hasAudio});
}
