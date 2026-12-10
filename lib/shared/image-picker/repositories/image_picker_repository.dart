import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:get_it/get_it.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/api/api_client.dart';
import '../../media/video_upload_limits.dart';

class ImagePickerRepository {
  static const Set<String> _videoExtensions = <String>{
    'mp4',
    'mov',
    'm4v',
    'webm',
    'mkv',
    'avi',
  };

  final ApiClient _apiClient;
  final ImagePicker _imagePicker = ImagePicker();

  ImagePickerRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  /// Picks multiple images from the gallery.
  Future<List<File>> pickImages() async {
    final List<XFile> pickedFiles = await _imagePicker.pickMultiImage();
    return pickedFiles.map((file) => File(file.path)).toList();
  }

  /// Generates a presigned URL for uploading an image.
  Future<Map<String, dynamic>> generatePresignedUrl(
    String userId,
    File file,
  ) async {
    final response = await _apiClient.post(
      '/multimedia/generate-presigned-url',
      data: {'container_name': userId, 'blob_name': file.path.split('/').last},
      options: Options(
        receiveTimeout: const Duration(seconds: 60),
        sendTimeout: const Duration(seconds: 30),
      ),
    );
    return response.data;
  }

  /// An upload that has not sent a single byte for this long is stuck (a dead
  /// connection, or a socket the phone no longer serves), not slow: it is cut
  /// and tried once more instead of sitting at 0% until the long send timeout.
  static const Duration uploadStallTimeout = Duration(seconds: 45);
  static const int _uploadAttempts = 2;

  /// Uploads an image file to the presigned URL.
  Future<void> uploadImageFile(
    String url,
    File file, {
    void Function(double progress)? onProgress,
    @visibleForTesting Duration stallTimeout = uploadStallTimeout,
  }) async {
    for (var attempt = 1; ; attempt++) {
      try {
        await _putFile(
          url,
          file,
          onProgress: onProgress,
          stallTimeout: stallTimeout,
        );
        return;
      } on _UploadStalled {
        if (attempt >= _uploadAttempts) {
          throw Exception(
            'Upload stalled. Check your connection and try again.',
          );
        }
        // The same presigned URL can be used again: the blob is replaced.
        onProgress?.call(0);
      }
    }
  }

  Future<void> _putFile(
    String url,
    File file, {
    void Function(double progress)? onProgress,
    required Duration stallTimeout,
  }) async {
    final cancelToken = CancelToken();
    var lastSent = 0;
    var lastMovement = DateTime.now();
    var allSent = false;
    var stalled = false;
    Timer? watcher;

    try {
      final extension = file.path.split('.').last.toLowerCase();
      final mimeType = switch (extension) {
        'mp4' => 'video/mp4',
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        _ => 'application/octet-stream',
      };

      final fileLength = await file.length();

      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 60),
          // Proportional to the file, so a large video on a slow connection is
          // not cut off at a fixed five minutes.
          sendTimeout: VideoUploadLimits.sendTimeoutFor(fileLength),
          receiveTimeout: const Duration(minutes: 5),
        ),
      );

      // Checked often enough to react within a fraction of the timeout.
      final every = Duration(
        milliseconds: math.min(
          5000,
          math.max(100, stallTimeout.inMilliseconds ~/ 4),
        ),
      );
      watcher = Timer.periodic(every, (_) {
        // Once everything is sent, only the server's answer is awaited, and
        // that has its own receive timeout.
        if (allSent || cancelToken.isCancelled) return;
        if (DateTime.now().difference(lastMovement) > stallTimeout) {
          stalled = true;
          cancelToken.cancel('upload stalled');
        }
      });

      await dio.put(
        url,
        data: file.openRead(),
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'Content-Type': mimeType,
            'x-ms-blob-type': 'BlockBlob',
            'Content-Length': fileLength,
          },
          responseType: ResponseType.plain,
        ),
        onSendProgress: (sent, total) {
          if (sent > lastSent) {
            lastSent = sent;
            lastMovement = DateTime.now();
          }
          if (total > 0 && sent >= total) allSent = true;
          if (total > 0 && onProgress != null) {
            onProgress(sent / total);
          }
        },
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 200 || e.response?.statusCode == 201) {
        return;
      }
      if (stalled && CancelToken.isCancel(e)) throw const _UploadStalled();
      rethrow;
    } finally {
      watcher?.cancel();
    }
  }

  Future<void> _queueVideoHlsWarmup(String containerName, String fileId) async {
    try {
      await _apiClient.post(
        '/multimedia/queue-hls-processing',
        data: {'container_name': containerName, 'file_id': fileId},
      );
    } on DioException {
      // Best-effort warmup only.
    } catch (_) {
      // Best-effort warmup only.
    }
  }

  bool _isVideoFile(File file) {
    final path = file.path;
    final dotIndex = path.lastIndexOf('.');
    if (dotIndex < 0 || dotIndex == path.length - 1) {
      return false;
    }

    final extension = path.substring(dotIndex + 1).toLowerCase();
    return _videoExtensions.contains(extension);
  }

  /// Handles the full upload process and returns the file ID.
  Future<String> uploadImage(
    String containerName,
    File file, {
    void Function(double progress)? onProgress,
  }) async {
    if (containerName.isEmpty) {
      throw Exception('Container name is required to upload an image.');
    }

    final presignedData = await generatePresignedUrl(containerName, file);
    final presignedUrl = presignedData['presigned_url'];
    final fileId = presignedData['file_id'];

    await uploadImageFile(presignedUrl, file, onProgress: onProgress);

    if (_isVideoFile(file)) {
      unawaited(_queueVideoHlsWarmup(containerName, fileId));
    }

    return fileId;
  }
}

class _UploadStalled implements Exception {
  const _UploadStalled();
}
