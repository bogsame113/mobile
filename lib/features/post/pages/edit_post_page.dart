import 'dart:async';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:provider/provider.dart';
import 'dart:io';
import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/shared/media/repositories/multimedia_repository.dart';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:video_player/video_player.dart';
import 'package:veryfyd/shared/image-picker/services/custom_media_picker_service.dart';
import 'package:veryfyd/shared/media/video_upload_limits.dart';
import 'package:veryfyd/shared/widgets/local_video_thumbnail.dart';

import '../bloc/post_bloc.dart';
import '../bloc/post_event.dart';
import '../bloc/post_state.dart';
import '../models/post_model.dart';
import '../models/post_privacy.dart';
import '../../../shared/image-picker/repositories/image_picker_repository.dart';
import '../../../shared/image/widgets/app_image.dart';
import '../widgets/media_picker_preview_gallery.dart';
import '../widgets/privacy_selector_modal.dart';
import '../widgets/mention_text_field.dart';
import '../services/video_mp4_remux_service.dart';
import '../services/video_upload_compressor.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';

class EditPostPage extends StatefulWidget {
  final Post post;

  const EditPostPage({super.key, required this.post});

  @override
  State<EditPostPage> createState() => _EditPostPageState();
}

class _EditPostPageState extends State<EditPostPage> {
  final _contentController = MentionHighlightingController();

  PostPrivacy _privacy = PostPrivacy.public;
  String? _userProfilePic;
  String _privacyText = 'Public';
  final List<String> _existingImageFileIds =
      []; // Existing image file IDs from server
  final List<File> _newImageFiles = []; // New images to upload
  final Set<String> _removedImageFileIds =
      {}; // Track removed existing image file IDs
  static const int _maxImages = 5;
  List<String> _mentionedUserIds = [];

  File? _selectedVideo; // New video picked by user
  int _selectedVideoBytes = 0; // Weight of the new video, never its length

  String? _existingVideoFileId; // Only one existing video allowed
  VideoPlayerController?
  _existingVideoController; // Controller for existing video

  double _videoUploadProgress = 0.0;
  bool _isCompressingVideo = false;
  final Map<String, double> _imageUploadProgress = {};

  bool _isSubmittingPost = false;
  bool _isDiscardDialogOpen = false;
  final FocusNode _submitButtonFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();

    // Content & privacy
    _contentController.text = widget.post.content;
    _privacy = widget.post.privacy;
    _privacyText = _getPrivacyText(widget.post.privacy);

    // Clear media state
    _existingImageFileIds.clear();
    _removedImageFileIds.clear();
    _existingVideoFileId = null;

    for (final raw in widget.post.images) {
      if (raw.trim().isEmpty || raw == 'null') continue;

      if (raw.trim().startsWith('{')) {
        try {
          final decoded = jsonDecode(raw);

          if (decoded is Map<String, dynamic>) {
            final id = decoded['id'];
            final type = decoded['type']?.toString().toLowerCase();

            if (id is! String) continue;

            if (type != null &&
                type.contains('video') &&
                _existingVideoFileId == null) {
              _existingVideoFileId = id;
            } else {
              _existingImageFileIds.add(id);
            }
          }
        } catch (e) {
          // Fallback: treat as image ID
          _existingImageFileIds.add(raw);
        }
      } else {
        _existingImageFileIds.add(raw);
      }
    }

    // Init existing video controller
    if (_existingVideoFileId != null) {
      _initExistingVideoController(_existingVideoFileId!);
    }

    // Mentions
    _mentionedUserIds = widget.post.mentionedUsers.map((u) => u.id).toList();
    _contentController.highlightedUsers =
        widget.post.mentionedUsers
            .map(
              (u) => MentionableUser(
                id: u.id,
                firstName: u.firstName,
                lastName: u.lastName,
                profilePic: u.profilePictureUrl,
              ),
            )
            .toList();

    // Load user profile
    context.read<PostBloc>().add(const LoadUserProfileEvent());
  }

  Future<void> _initExistingVideoController(String fileId) async {
    VideoPlayerController? controller;

    try {
      final playbackState = await MultimediaRepository()
          .getVideoPlaybackState('user', fileId)
          .timeout(const Duration(seconds: 35));
      final videoUrl = playbackState.playbackUrl.trim();
      if (!playbackState.isReady || videoUrl.isEmpty) {
        final message =
            playbackState.message.trim().isNotEmpty
                ? playbackState.message.trim()
                : playbackState.isProcessing
                ? 'Video is still processing for streaming.'
                : 'Unable to load this HLS video stream.';
        throw FormatException(message);
      }

      final videoUri = VideoStreamSupport.tryParsePlayableVideoUri(videoUrl);
      if (videoUri == null) {
        throw const FormatException('Invalid HLS video URL.');
      }
      controller =
          await VideoStreamSupport.createAndInitializeNetworkController(
            videoUri,
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
          );

      await controller.setVolume(0);
      await controller.play();
      await controller.pause();
      await controller.seekTo(Duration.zero);

      if (!mounted) {
        controller.dispose();
        return;
      }

      setState(() {
        _existingVideoController?.dispose();
        _existingVideoController = controller;
      });
    } catch (error) {
      controller?.dispose();
      final message =
          error is FormatException
              ? error.message.toString()
              : 'Unable to load this HLS video stream.';

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showError(message);
      });
    }
  }

  Future<void> _pickVideo({File? preselectedVideo}) async {
    if (_newImageFiles.isNotEmpty) return;

    final file =
        preselectedVideo ??
        await CustomMediaPickerService.pickSingleVideo(context);
    if (file == null) return;

    // The video is judged by its weight only; its length is never read.
    var bytes = 0;
    try {
      bytes = await file.length();
    } catch (_) {
      bytes = 0;
    }

    if (!mounted) return;

    if (VideoUploadLimits.isTooLarge(bytes)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text(VideoUploadLimits.tooLargeMessage),
            backgroundColor: AppColors.errorColor(context),
          ),
        );
      return;
    }

    setState(() {
      _selectedVideo = file;
      _selectedVideoBytes = bytes;
      _existingVideoController?.dispose();
      _existingVideoController = null;
      _existingVideoFileId = null;
    });
  }

  Future<void> _openMediaPickerSheet() async {
    if (_isSubmittingPost) return;

    final totalImages =
        (_existingImageFileIds.length - _removedImageFileIds.length) +
        _newImageFiles.length;
    final hasImages = totalImages > 0;
    final hasVideo =
        _existingVideoFileId != null ||
        _selectedVideo != null ||
        _existingVideoController != null;

    final canPickImages = !hasVideo && totalImages < _maxImages;
    final canPickVideo = !hasImages;

    final selection = await CustomMediaPickerService.pickMediaWithTabs(
      context,
      canPickImages: canPickImages,
      canPickVideo: canPickVideo,
      maxImages: _maxImages - totalImages,
    );

    if (!mounted || selection == null || !selection.hasFiles) return;

    switch (selection.type) {
      case MediaPickerSelectionType.images:
        await _pickImage(preselectedImages: selection.files);
      case MediaPickerSelectionType.video:
        await _pickVideo(preselectedVideo: selection.firstFile);
    }
  }

  void _removeExistingVideo() {
    setState(() {
      _existingVideoController?.dispose();
      _existingVideoController = null;
      _existingVideoFileId = null;
    });
  }

  @override
  void dispose() {
    _contentController.dispose();
    _existingVideoController?.dispose();
    _isSubmittingPost = false;
    _imageUploadProgress.clear();
    _submitButtonFocusNode.dispose();

    super.dispose();
  }

  bool _isNetworkError(Object error) {
    return error is SocketException ||
        error is HttpException ||
        error is TimeoutException ||
        error.toString().contains('SocketException') ||
        error.toString().contains('Connection failed');
  }

  void _showNetworkError() {
    _showError(
      'Upload failed due to a network issue. Please check your connection and try again.',
    );
  }

  void _updatePost() async {
    final content = _contentController.text.trim();
    if (content.isEmpty &&
        ((_existingImageFileIds.length - _removedImageFileIds.length) +
                _newImageFiles.length +
                (_selectedVideo != null || _existingVideoFileId != null
                    ? 1
                    : 0) ==
            0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Please write something to post'),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
      return;
    }
    FocusScope.of(context).unfocus();
    FocusScope.of(context).requestFocus(_submitButtonFocusNode);

    setState(() {
      _isSubmittingPost = true;
    });

    try {
      final finalExistingFileIds =
          _existingImageFileIds
              .where((id) => !_removedImageFileIds.contains(id))
              .toList();

      String? videoFileId = _existingVideoFileId;

      if (_selectedVideo != null) {
        final uploadedVideoId = await _uploadVideo(_selectedVideo!);
        if (uploadedVideoId == null) {
          setState(() => _isSubmittingPost = false);
          return;
        }
        videoFileId = uploadedVideoId;
      }

      if (_newImageFiles.isNotEmpty) {
        _uploadImagesAndUpdate(finalExistingFileIds, null);
      } else {
        _sendUpdatePost(finalExistingFileIds, videoFileId);
      }
    } catch (error) {
      if (!mounted) return;

      setState(() => _isSubmittingPost = false);

      if (error is DioException &&
          error.type == DioExceptionType.connectionError) {
        _showNetworkError();
      } else if (_isNetworkError(error)) {
        _showNetworkError();
      } else {
        _showError('Failed updating post.');
      }
    }
  }

  Future<String?> _uploadVideo(File videoFile) async {
    File? convertedVideo;
    try {
      setState(() => _videoUploadProgress = 0.0);

      final repo = ImagePickerRepository();

      // Shrink the video first. A null result means it is uploaded as is.
      if (mounted) setState(() => _isCompressingVideo = true);
      var reportCompression = true;
      convertedVideo = await VideoUploadCompressor.compress(
        videoFile,
        onProgress: (progress) {
          if (!reportCompression || !mounted) return;
          setState(() => _videoUploadProgress = progress);
        },
      );
      reportCompression = false;
      if (mounted) {
        setState(() {
          _isCompressingVideo = false;
          _videoUploadProgress = 0.0;
        });
      }

      if (convertedVideo == null) {
        final isMp4 = videoFile.path.trim().toLowerCase().endsWith('.mp4');
        convertedVideo =
            isMp4
                ? videoFile
                : await VideoMp4RemuxService.remuxToMp4(videoFile);
      }

      if (VideoUploadLimits.isTooLarge(await convertedVideo.length())) {
        setState(() => _videoUploadProgress = 0.0);
        _showError(VideoUploadLimits.tooLargeMessage);
        return null;
      }

      final fileId = await repo.uploadImage(
        'user',
        convertedVideo,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() {
            _videoUploadProgress = progress;
          });
        },
      );

      setState(() => _videoUploadProgress = 0.0);
      return fileId;
    } on VideoMp4RemuxException {
      setState(() => _videoUploadProgress = 0.0);
      _showError(
        'Unable to convert this video to MP4. Please try a different file.',
      );
      return null;
    } catch (error) {
      setState(() => _videoUploadProgress = 0.0);

      if (error is DioException &&
          error.type == DioExceptionType.connectionError) {
        _showNetworkError();
      } else if (_isNetworkError(error)) {
        _showNetworkError();
      } else {
        _showError('Error uploading video');
      }

      return null;
    } finally {
      if (convertedVideo != null && convertedVideo.path != videoFile.path) {
        try {
          if (convertedVideo.existsSync()) {
            convertedVideo.deleteSync();
          }
        } catch (_) {
          // Best effort cleanup of temporary remuxed file.
        }
      }
    }
  }

  /// Helper to send UpdatePostEvent with both images & video
  void _sendUpdatePost(List<String> imageFileIds, String? videoFileId) {
    final mediaPayload = _buildMediaPayload(
      imageFileIds: imageFileIds,
      videoFileId: videoFileId,
    );

    context.read<PostBloc>().add(
      UpdatePostEvent(
        postId: widget.post.id,
        title: 'Post',
        content: _contentController.text.trim(),
        tags: widget.post.tags,
        privacy: _privacy,
        imageUrls: mediaPayload, // List<String> JSON objects
        mentionedUserIds: _mentionedUserIds,
      ),
    );
  }

  Future<void> _uploadImagesAndUpdate(
    List<String> existingFileIds,
    File? selectedVideo,
  ) async {
    try {
      final imagePickerRepository = ImagePickerRepository();
      final List<String> validNewFileIds = [];

      for (final imageFile in _newImageFiles) {
        final fileId = await imagePickerRepository.uploadImage(
          'user',
          imageFile,
          onProgress: (progress) {
            if (!mounted) return;
            setState(() {
              _imageUploadProgress[imageFile.path] = progress;
            });
          },
        );

        if (fileId.isNotEmpty) {
          validNewFileIds.add(fileId);
        }
      }
      final allImageFileIds = [...existingFileIds, ...validNewFileIds];

      // Upload video if new video is selected
      String? videoFileId = _existingVideoFileId;
      if (selectedVideo != null) {
        final uploadedVideoId = await imagePickerRepository.uploadImage(
          'user',
          selectedVideo,
        );
        if (uploadedVideoId.isNotEmpty) {
          videoFileId = uploadedVideoId;
        }
      }

      // Close the uploading snackbar
      if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();

      // Build media payload
      final mediaPayload = _buildMediaPayload(
        imageFileIds: allImageFileIds,
        videoFileId: videoFileId,
      );

      // Send update post event
      if (mounted) {
        context.read<PostBloc>().add(
          UpdatePostEvent(
            postId: widget.post.id,
            title: 'Post',
            content: _contentController.text.trim(),
            tags: widget.post.tags,
            privacy: _privacy,
            imageUrls: mediaPayload,
            mentionedUserIds: _mentionedUserIds,
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).hideCurrentSnackBar();

      if (error is DioException &&
          error.type == DioExceptionType.connectionError) {
        _showNetworkError();
      } else if (_isNetworkError(error)) {
        _showNetworkError();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed uploading media.'),
            backgroundColor: AppColors.errorColor(context),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  List<String> _buildMediaPayload({
    required List<String> imageFileIds,
    String? videoFileId,
  }) {
    final List<String> media = [];

    // Images
    for (final id in imageFileIds) {
      media.add(jsonEncode({'id': id, 'type': 'image'}));
    }

    // Video (only one allowed)
    if (videoFileId != null && videoFileId.isNotEmpty) {
      media.add(jsonEncode({'id': videoFileId, 'type': 'video'}));
    }
    return media;
  }

  Future<void> _pickImage({List<File>? preselectedImages}) async {
    final totalImages =
        (_existingImageFileIds.length - _removedImageFileIds.length) +
        _newImageFiles.length;
    final availableSlots = _maxImages - totalImages;

    if (availableSlots <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Maximum 5 images allowed'),
            backgroundColor: AppColors.errorColor(context),
          ),
        );
      }
      return;
    }

    try {
      final images =
          preselectedImages ??
          await CustomMediaPickerService.pickImages(
            context,
            maxAssets: availableSlots,
          );

      if (images.isNotEmpty) {
        setState(() {
          _newImageFiles.addAll(images.take(availableSlots));
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed picking image.'),
            backgroundColor: AppColors.errorColor(context),
          ),
        );
      }
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.errorColor(context),
      ),
    );
  }

  void _removeExistingImage(String fileId) {
    setState(() {
      _removedImageFileIds.add(fileId);
    });
  }

  void _removeNewImage(int index) {
    setState(() {
      _newImageFiles.removeAt(index);
    });
  }

  void _removeSelectedVideo() {
    setState(() {
      _selectedVideo = null;
      _selectedVideoBytes = 0;
      _videoUploadProgress = 0.0;
    });
  }

  DateTime _safeFileDate(File file) {
    try {
      return file.lastModifiedSync();
    } catch (_) {
      return DateTime.now();
    }
  }

  Widget _buildVideoPreviewMedia(VideoPlayerController? controller) {
    if (controller == null || !controller.value.isInitialized) {
      return Container(
        color: Colors.black12,
        alignment: Alignment.center,
        child: const Icon(Icons.videocam, size: 32),
      );
    }

    final videoSize = controller.value.size;
    final safeWidth = videoSize.width > 0 ? videoSize.width : 1.0;
    final safeHeight = videoSize.height > 0 ? videoSize.height : 1.0;

    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: safeWidth,
        height: safeHeight,
        child: VideoPlayer(controller),
      ),
    );
  }

  Widget _buildLargeVideoWarning() {
    final megabytes = (_selectedVideoBytes / (1024 * 1024)).round();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.amber.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.amber.shade700),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 20, color: Colors.amber.shade800),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${VideoUploadLimits.largeVideoWarning} ($megabytes MB)',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.getTextPrimary(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<MediaPickerPreviewItem> _buildMediaPreviewItems(
    List<String> visibleExistingFileIds,
  ) {
    final items = <MediaPickerPreviewItem>[];

    for (final fileId in visibleExistingFileIds) {
      items.add(
        MediaPickerPreviewItem(
          id: 'existing_image_$fileId',
          type: MediaPickerPreviewType.image,
          media: AppImage(
            containerName: 'user',
            fileId: fileId,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          ),
          onRemove:
              _isSubmittingPost ? null : () => _removeExistingImage(fileId),
          createdAt: widget.post.publishedAt,
        ),
      );
    }

    for (var i = 0; i < _newImageFiles.length; i++) {
      final file = _newImageFiles[i];
      items.add(
        MediaPickerPreviewItem(
          id: 'new_image_${file.path}_$i',
          type: MediaPickerPreviewType.image,
          media: Image.file(
            file,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          ),
          onRemove: _isSubmittingPost ? null : () => _removeNewImage(i),
          uploadProgress: _imageUploadProgress[file.path],
          createdAt: _safeFileDate(file),
        ),
      );
    }

    if (_existingVideoController != null) {
      items.add(
        MediaPickerPreviewItem(
          id: 'existing_video_${_existingVideoFileId ?? 'current'}',
          type: MediaPickerPreviewType.video,
          media: _buildVideoPreviewMedia(_existingVideoController),
          onRemove: _isSubmittingPost ? null : _removeExistingVideo,
          createdAt: widget.post.publishedAt,
        ),
      );
    }

    if (_selectedVideo != null) {
      items.add(
        MediaPickerPreviewItem(
          id: 'new_video_${_selectedVideo!.path}',
          type: MediaPickerPreviewType.video,
          media: LocalVideoThumbnail(file: _selectedVideo!),
          onRemove: _isSubmittingPost ? null : _removeSelectedVideo,
          createdAt: _safeFileDate(_selectedVideo!),
        ),
      );
    }

    return items;
  }

  String _getPrivacyText(PostPrivacy privacy) {
    switch (privacy) {
      case PostPrivacy.public:
        return 'Public';
      case PostPrivacy.connectionsOnly:
        return 'Connections Only';
      case PostPrivacy.onlyMe:
        return 'Only Me';
    }
  }

  void _showPrivacyOptions() {
    PrivacySelectorModal.show(
      context: context,
      currentPrivacy: _privacy,
      onPrivacyChanged: (privacy, privacyText) {
        setState(() {
          _privacy = privacy;
          _privacyText = privacyText;
        });
      },
    );
  }

  void _closeDiscardDialogIfOpen() {
    if (_isDiscardDialogOpen &&
        Navigator.of(context, rootNavigator: true).canPop()) {
      Navigator.of(context, rootNavigator: true).pop();
      _isDiscardDialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<PostBloc, PostState>(
          listener: (context, state) {
            if (state is PostUpdatedState) {
              _closeDiscardDialogIfOpen();

              if (!mounted) return;

              setState(() {
                _isSubmittingPost = false;
              });

              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: const Text(
                    'Post updated successfully!',
                    style: TextStyle(color: AppColors.snackBarTextOnYellow),
                  ),
                  backgroundColor: AppColors.getPrimary(context),
                  duration: const Duration(seconds: 1),
                ),
              );
              // Close EditPostPage
              Navigator.of(context).pop(state.updatedPost);
            } else if (state is PostUpdateErrorState) {
              // Check if it's an authentication error
              final isAuthError =
                  state.message.contains('authentication') ||
                  state.message.contains('401') ||
                  state.message.contains('Unauthorized');

              final errorMessage =
                  isAuthError
                      ? 'Session expired. Please log in again.'
                      : 'Failed updating post.';

              _closeDiscardDialogIfOpen();

              if (!mounted) return;

              setState(() {
                _isSubmittingPost = false;
              });

              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(errorMessage),
                  backgroundColor: AppColors.errorColor(context),
                  duration: const Duration(seconds: 4),
                  action:
                      isAuthError
                          ? null
                          : SnackBarAction(
                            label: 'Retry',
                            textColor: Colors.white,
                            onPressed: _updatePost,
                          ),
                ),
              );
            }
          },
        ),
        BlocListener<PostBloc, PostState>(
          listener: (context, state) {
            if (state is PostUserProfileLoadedState) {
              setState(() {
                _userProfilePic = state.profilePicture;
              });
            }
          },
        ),
      ],
      child: Consumer<ThemeService>(
        builder:
            (context, themeService, child) => GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () {
                FocusScope.of(
                  context,
                ).unfocus(); // dismiss keyboard on tap outside
              },
              child: Scaffold(
                backgroundColor: AppColors.getBackground(context),
                appBar: AppBar(
                  // backgroundColor removed - let theme handle it automatically
                  centerTitle: true,
                  title: const Text(
                    'Edit Post',
                    style: TextStyle(
                      // color removed - let theme handle it automatically
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  leading: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () async {
                      if (_isSubmittingPost) {
                        _isDiscardDialogOpen = true;

                        final shouldExit = await showDialog<bool>(
                          context: context,
                          builder:
                              (context) => AlertDialog(
                                title: const Text('Discard post?'),
                                content: const Text(
                                  'Your post is currently being submitted. '
                                  'Leaving now will cancel the update.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed:
                                        () => Navigator.pop(context, false),
                                    child: const Text('Stay'),
                                  ),
                                  TextButton(
                                    onPressed:
                                        () => Navigator.pop(context, true),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.errorColor(
                                        context,
                                      ),
                                    ),
                                    child: const Text('Leave'),
                                  ),
                                ],
                              ),
                        );

                        _isDiscardDialogOpen = false;
                        if (!context.mounted) return;

                        if (shouldExit == true) {
                          Navigator.pop(context, false);
                        }
                      } else {
                        Navigator.pop(context, false);
                      }
                    },
                  ),
                ),
                body: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    children: [
                      // User info and privacy selector
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundImage:
                                _userProfilePic != null &&
                                        _userProfilePic!.isNotEmpty
                                    ? CachedNetworkImageProvider(
                                      _userProfilePic!,
                                      cacheKey: stableImageCacheKey(
                                        _userProfilePic!,
                                      ),
                                    )
                                    : null,
                            backgroundColor: AppColors.getSurface(context),
                            child:
                                _userProfilePic == null ||
                                        _userProfilePic!.isEmpty
                                    ? Icon(
                                      Icons.person,
                                      color: AppColors.getTextSecondary(
                                        context,
                                      ),
                                    )
                                    : null,
                          ),
                          const Spacer(),
                          // Privacy selector dropdown
                          InkWell(
                            onTap: _showPrivacyOptions,
                            child: Row(
                              children: [
                                Icon(
                                  _privacy == PostPrivacy.public
                                      ? Icons.public
                                      : _privacy == PostPrivacy.connectionsOnly
                                      ? Icons.people
                                      : Icons.lock,
                                  size: 18,
                                  color: AppColors.getTextPrimary(context),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _privacyText,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.getTextPrimary(context),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.arrow_drop_down,
                                  size: 18,
                                  color: AppColors.getTextPrimary(context),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // Large content input area
                      SizedBox(
                        height: MediaQuery.of(context).size.height * 0.3,
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.getCardSurface(context),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Stack(
                            children: [
                              MentionTextField(
                                controller: _contentController,
                                enabled: !_isSubmittingPost,
                                hintText:
                                    'Share your thoughts ... (use @ to mention)',
                                mentionedUserIds: _mentionedUserIds,
                                onMentionedUsersChanged: (ids) {
                                  if (_isSubmittingPost) return;
                                  setState(() {
                                    _mentionedUserIds = ids;
                                  });
                                },
                              ),
                              // Image attach icon in bottom right
                              Positioned(
                                bottom: 4,
                                right: 4,
                                child: Container(
                                  padding: const EdgeInsets.only(left: 4),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Builder(
                                        builder: (context) {
                                          final totalImages =
                                              (_existingImageFileIds.length -
                                                  _removedImageFileIds.length) +
                                              _newImageFiles.length;
                                          if (totalImages > 0) {
                                            return Padding(
                                              padding: const EdgeInsets.only(
                                                right: 4,
                                                left: 8,
                                              ),
                                              child: Text(
                                                '$totalImages/$_maxImages',
                                                style: TextStyle(
                                                  color:
                                                      AppColors.getTextSecondary(
                                                        context,
                                                      ),
                                                  fontSize: 12,
                                                ),
                                              ),
                                            );
                                          }
                                          return const SizedBox.shrink();
                                        },
                                      ),
                                      BlocBuilder<PostBloc, PostState>(
                                        builder: (context, state) {
                                          return Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              IconButton(
                                                icon: Icon(
                                                  Icons
                                                      .add_photo_alternate_outlined,
                                                  color:
                                                      _isSubmittingPost
                                                          ? AppColors.getTextSecondary(
                                                            context,
                                                          ).withValues(
                                                            alpha: 0.5,
                                                          )
                                                          : AppColors.getTextSecondary(
                                                            context,
                                                          ),
                                                  size: 24,
                                                ),
                                                onPressed:
                                                    _isSubmittingPost
                                                        ? null
                                                        : _openMediaPickerSheet,
                                                tooltip:
                                                    'Attach image or video',
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Show selected images preview in grid
                      BlocBuilder<PostBloc, PostState>(
                        builder: (context, state) {
                          final visibleExistingFileIds =
                              _existingImageFileIds
                                  .where(
                                    (fileId) =>
                                        !_removedImageFileIds.contains(fileId),
                                  )
                                  .toList();

                          final previewItems = _buildMediaPreviewItems(
                            visibleExistingFileIds,
                          );
                          if (previewItems.isEmpty) {
                            return const SizedBox.shrink();
                          }

                          return Column(
                            children: [
                              const SizedBox(height: 16),
                              MediaPickerPreviewGallery(
                                items: previewItems,
                                showMonthHeaders: false,
                              ),
                              if (_selectedVideo != null &&
                                  VideoUploadLimits.shouldWarn(
                                    _selectedVideoBytes,
                                  ))
                                _buildLargeVideoWarning(),
                            ],
                          );
                        },
                      ),
                      const Spacer(),
                      if (_videoUploadProgress > 0 && _videoUploadProgress < 1)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Column(
                            children: [
                              LinearProgressIndicator(
                                value: _videoUploadProgress,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${_isCompressingVideo ? 'Optimizing video' : 'Uploading video'} ${(_videoUploadProgress * 100).toStringAsFixed(0)}%',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.getTextSecondary(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      // Update post button at bottom
                      Padding(
                        padding: const EdgeInsets.only(bottom: 40),
                        child: SizedBox(
                          width: double.infinity,
                          child: BlocBuilder<PostBloc, PostState>(
                            builder: (context, state) {
                              return ElevatedButton(
                                focusNode: _submitButtonFocusNode,
                                onPressed:
                                    _isSubmittingPost ? null : _updatePost,
                                style: AppButtonStyles.primary(context).merge(
                                  ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 16,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                                child: Text(
                                  _isSubmittingPost ? 'Updating...' : 'Update',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ),
    );
  }
}
