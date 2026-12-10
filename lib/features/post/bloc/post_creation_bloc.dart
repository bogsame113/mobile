import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';

import '../../../shared/image-picker/repositories/image_picker_repository.dart';
import '../../../shared/media/video_pool_release.dart';
import '../../../shared/media/video_upload_limits.dart';
import '../repositories/post_repository.dart';
import '../services/video_mp4_remux_service.dart';
import '../services/video_upload_compressor.dart';
import 'post_creation_event.dart';
import 'post_creation_state.dart';

/// Re-encodes a video to a smaller MP4, or returns null to upload it as is.
typedef VideoCompressor =
    Future<File?> Function(
      File source, {
      void Function(double progress)? onProgress,
    });

class PostCreationBloc extends Bloc<PostCreationEvent, PostCreationState> {
  final PostRepository _postRepository;
  final ImagePickerRepository _imagePickerRepository;
  final VideoCompressor _videoCompressor;

  PostCreationBloc({
    PostRepository? postRepository,
    ImagePickerRepository? imagePickerRepository,
    VideoCompressor? videoCompressor,
  }) : _postRepository = postRepository ?? GetIt.instance<PostRepository>(),
       _imagePickerRepository =
           imagePickerRepository ?? ImagePickerRepository(),
       _videoCompressor = videoCompressor ?? VideoUploadCompressor.compress,
       super(const PostCreationIdle()) {
    on<CreatePostRequested>(_onCreatePostRequested);
    on<ResetPostCreation>((event, emit) => emit(const PostCreationIdle()));
  }

  bool _isNetworkError(Object error) {
    return error is SocketException ||
        error is HttpException ||
        error is TimeoutException ||
        error.toString().contains('SocketException') ||
        error.toString().contains('Connection failed');
  }

  String _friendlyErrorMessage(Object error) {
    if (error is _VideoConversionException) {
      return 'Unable to convert this video to MP4. Please try a different file.';
    }

    if (error is _VideoTooLargeException) {
      return VideoUploadLimits.tooLargeMessage;
    }

    if (error is DioException) {
      if (error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout) {
        return 'Upload failed due to a network issue. Please check your connection and try again.';
      }
    }

    if (_isNetworkError(error)) {
      return 'Upload failed due to a network issue. Please check your connection and try again.';
    }

    return 'Failed to create post. Please try again.';
  }

  bool _isMp4File(File file) {
    final filePath = file.path.trim().toLowerCase();
    return filePath.endsWith('.mp4');
  }

  /// Compresses the video before upload. When it is left as is (small,
  /// already efficient or encoding failed) the original is only remuxed to MP4
  /// if it is not one already.
  Future<File> _prepareVideoForUpload(
    File sourceFile,
    Emitter<PostCreationState> emit,
  ) async {
    emit(
      const PostCreationInProgress(
        stage: PostCreationStage.compressingVideo,
        progress: null,
      ),
    );

    // The platform video decoder is shared by every player on the phone. Let
    // go of the parked ones first so the re-encode is not left waiting for it.
    VideoPoolRelease.releaseAll();

    var reporting = true;
    var lastReported = 0.0;
    final compressed = await _videoCompressor(
      sourceFile,
      onProgress: (progress) {
        if (!reporting) return;
        if (progress < 1.0 && progress - lastReported < 0.02) return;
        lastReported = progress;
        emit(
          PostCreationInProgress(
            stage: PostCreationStage.compressingVideo,
            progress: progress,
          ),
        );
      },
    );
    reporting = false;

    if (compressed != null) return compressed;
    return _convertVideoToMp4(sourceFile, emit);
  }

  Future<File> _convertVideoToMp4(
    File sourceFile,
    Emitter<PostCreationState> emit,
  ) async {
    if (_isMp4File(sourceFile)) return sourceFile;

    emit(
      const PostCreationInProgress(
        stage: PostCreationStage.convertingVideo,
        progress: null,
      ),
    );

    try {
      return await VideoMp4RemuxService.remuxToMp4(sourceFile);
    } on VideoMp4RemuxException {
      throw const _VideoConversionException();
    }
  }

  bool _isSamePath(String left, String right) {
    final leftPath = left.trim();
    final rightPath = right.trim();
    if (leftPath == rightPath) return true;

    try {
      return File(leftPath).absolute.path == File(rightPath).absolute.path;
    } catch (_) {
      return false;
    }
  }

  void _deleteFileIfExists(String path) {
    final normalized = path.trim();
    if (normalized.isEmpty) return;
    final file = File(normalized);
    if (!file.existsSync()) return;
    file.deleteSync();
  }

  void _deleteFileIfDifferent({
    required String pathToDelete,
    required String sourcePath,
  }) {
    if (_isSamePath(pathToDelete, sourcePath)) return;
    _deleteFileIfExists(pathToDelete);
  }

  Future<void> _cleanupConvertedVideoFile({
    required File? convertedVideoToCleanup,
    required File? originalVideo,
  }) async {
    if (convertedVideoToCleanup == null || originalVideo == null) return;
    _deleteFileIfDifferent(
      pathToDelete: convertedVideoToCleanup.path,
      sourcePath: originalVideo.path,
    );
  }

  Future<void> _onCreatePostRequested(
    CreatePostRequested event,
    Emitter<PostCreationState> emit,
  ) async {
    if (state is PostCreationInProgress) return;

    final uploadedMedia = <Map<String, String>>[];
    File? convertedVideoToCleanup;

    try {
      File? videoForUpload = event.videoFile;
      if (videoForUpload != null) {
        // The weight is judged first, before any copy or re-encode of a file
        // that could never be uploaded.
        if (VideoUploadLimits.isTooLarge(await videoForUpload.length())) {
          throw const _VideoTooLargeException();
        }
        final converted = await _prepareVideoForUpload(videoForUpload, emit);
        if (converted.path != videoForUpload.path) {
          convertedVideoToCleanup = converted;
        }
        videoForUpload = converted;

        // Judged again on what is actually sent.
        if (VideoUploadLimits.isTooLarge(await converted.length())) {
          throw const _VideoTooLargeException();
        }
      }

      final uploadsTotal =
          (videoForUpload != null ? 1 : 0) + event.imageFiles.length;

      DateTime lastEmit = DateTime.fromMillisecondsSinceEpoch(0);
      double lastProgress = -1;

      void emitProgress(double progress) {
        final clamped = progress.clamp(0.0, 1.0);
        final now = DateTime.now();

        final shouldEmit =
            clamped == 0.0 ||
            clamped == 1.0 ||
            (clamped - lastProgress).abs() >= 0.01 ||
            now.difference(lastEmit) > const Duration(milliseconds: 120);

        if (!shouldEmit) return;

        lastEmit = now;
        lastProgress = clamped;
        emit(
          PostCreationInProgress(
            stage: PostCreationStage.uploadingMedia,
            progress: clamped,
          ),
        );
      }

      Future<void> uploadFile({
        required File file,
        required String type,
        required int completedUploads,
      }) async {
        final id = await _imagePickerRepository.uploadImage(
          'user',
          file,
          onProgress: (fileProgress) {
            if (uploadsTotal <= 0) return;
            emitProgress((completedUploads + fileProgress) / uploadsTotal);
          },
        );

        if (id.isEmpty) {
          throw Exception('Upload failed: missing file id');
        }

        uploadedMedia.add({'id': id, 'type': type});
      }

      if (uploadsTotal > 0) {
        emitProgress(0.0);

        int completed = 0;

        if (videoForUpload != null) {
          await uploadFile(
            file: videoForUpload,
            type: 'video',
            completedUploads: completed,
          );
          completed += 1;
          emitProgress(completed / uploadsTotal);
        }

        for (final image in event.imageFiles) {
          await uploadFile(
            file: image,
            type: 'image',
            completedUploads: completed,
          );
          completed += 1;
          emitProgress(completed / uploadsTotal);
        }
      }

      emit(
        const PostCreationInProgress(
          stage: PostCreationStage.creatingPost,
          progress: null,
        ),
      );

      final fileUrls = uploadedMedia.map((media) => jsonEncode(media)).toList();
      final trimmedGroupId = event.groupId?.trim();

      final newPost =
          trimmedGroupId != null && trimmedGroupId.isNotEmpty
              ? await _postRepository.createGroupPost(
                groupId: trimmedGroupId,
                title: event.title,
                content: event.content,
                tags: event.tags,
                privacy: event.privacy.value,
                imageUrls: fileUrls,
                mentionedUserIds: event.mentionedUserIds,
              )
              : await _postRepository.createPost(
                title: event.title,
                content: event.content,
                tags: event.tags,
                privacy: event.privacy.value,
                imageUrls: fileUrls,
                mentionedUserIds: event.mentionedUserIds,
              );

      emit(PostCreationSuccess(post: newPost));
    } catch (error) {
      emit(PostCreationFailure(message: _friendlyErrorMessage(error)));
    } finally {
      try {
        await _cleanupConvertedVideoFile(
          convertedVideoToCleanup: convertedVideoToCleanup,
          originalVideo: event.videoFile,
        );
      } catch (_) {
        // Best-effort cleanup of temporary converted file.
      }
    }
  }
}

class _VideoConversionException implements Exception {
  const _VideoConversionException();
}

class _VideoTooLargeException implements Exception {
  const _VideoTooLargeException();
}
