import 'dart:io';
import 'package:veryfyd/core/constants/app_button_styles.dart';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/shared/image-picker/services/custom_media_picker_service.dart';
import 'package:veryfyd/shared/media/video_upload_limits.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';
import 'package:veryfyd/shared/widgets/local_video_thumbnail.dart';

import '../bloc/post_creation_bloc.dart';
import '../bloc/post_creation_event.dart';
import '../bloc/post_creation_progress.dart';
import '../bloc/post_creation_state.dart';
import '../widgets/spinning_gear.dart';
import '../models/post_privacy.dart';
import '../widgets/media_picker_preview_gallery.dart';
import '../../../shared/image/widgets/app_image.dart';
import '../widgets/mention_text_field.dart';
import '../widgets/privacy_selector_modal.dart';

class CreatePostPage extends StatefulWidget {
  const CreatePostPage({
    super.key,
    this.groupId,
    this.groupName,
    this.groupCoverPhotoFileId,
    this.titleText,
    this.submitLabel,
  });

  static const String startedResult = 'post_creation_started';

  final String? groupId;
  final String? groupName;
  final String? groupCoverPhotoFileId;
  final String? titleText;
  final String? submitLabel;

  @override
  State<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends State<CreatePostPage> {
  final _contentController = MentionHighlightingController();

  PostPrivacy _privacy = PostPrivacy.public;
  String _privacyText = 'Public';
  final List<File> _selectedImages = [];
  static const int _maxImages = 5;
  List<String> _mentionedUserIds = [];

  File? _selectedVideo;
  int _selectedVideoBytes = 0;
  bool _isSubmittingPost = false;
  bool get _hasImages => _selectedImages.isNotEmpty;
  bool get _hasVideo => _selectedVideo != null;
  bool get _isGroupPost => widget.groupId?.trim().isNotEmpty ?? false;

  String get _pageTitle {
    return widget.titleText ??
        (_isGroupPost ? 'Create Group Post' : 'Create Post');
  }

  String get _effectiveSubmitLabel {
    if (_isGroupPost) return 'Create';
    return widget.submitLabel ?? 'Create';
  }

  bool get _hasDraftContent {
    return _contentController.text.trim().isNotEmpty ||
        _selectedImages.isNotEmpty ||
        _selectedVideo != null;
  }

  Future<bool> _confirmDiscardIfNeeded() async {
    if (_isSubmittingPost || !_hasDraftContent || !mounted) {
      return true;
    }

    final shouldDiscard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Discard post?'),
          content: const Text(
            'You have a draft in progress. Closing this page will remove it.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep Editing'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Discard'),
            ),
          ],
        );
      },
    );

    return shouldDiscard ?? false;
  }

  Future<void> _closePage() async {
    if (!await _confirmDiscardIfNeeded() || !mounted) {
      return;
    }

    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }

    final rootNavigator = Navigator.of(context, rootNavigator: true);
    if (rootNavigator.canPop()) {
      rootNavigator.pop();
    }
  }

  Future<void> _pickImage({List<File>? preselectedImages}) async {
    if (_hasVideo) return;

    final availableSlots = _maxImages - _selectedImages.length;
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
          _selectedImages.addAll(images.take(availableSlots));
        });
      }
    } catch (_) {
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

  Future<void> _pickVideo({File? preselectedVideo}) async {
    if (_hasImages) return;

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
    });
  }

  Future<void> _openMediaPickerSheet() async {
    if (_isSubmittingPost) return;

    final availableSlots = _maxImages - _selectedImages.length;
    final canPickImages = !_hasVideo && availableSlots > 0;
    final canPickVideo = !_hasImages;

    final selection = await CustomMediaPickerService.pickMediaWithTabs(
      context,
      canPickImages: canPickImages,
      canPickVideo: canPickVideo,
      maxImages: availableSlots,
    );

    if (!mounted || selection == null || !selection.hasFiles) return;

    switch (selection.type) {
      case MediaPickerSelectionType.images:
        await _pickImage(preselectedImages: selection.files);
      case MediaPickerSelectionType.video:
        await _pickVideo(preselectedVideo: selection.firstFile);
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

  void _removeImage(int index) {
    setState(() {
      _selectedImages.removeAt(index);
    });
  }

  void _removeVideo() {
    setState(() {
      _selectedVideo = null;
      _selectedVideoBytes = 0;
    });
  }

  /// A picked video is only shown as a still frame: no player is created for
  /// it, so even a very large file costs nothing to decode while composing.
  Widget _buildVideoPreviewMedia(File video) {
    return LocalVideoThumbnail(file: video);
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

  List<MediaPickerPreviewItem> _buildSelectedMediaPreviewItems() {
    final items = <MediaPickerPreviewItem>[];

    for (var i = 0; i < _selectedImages.length; i++) {
      final file = _selectedImages[i];
      items.add(
        MediaPickerPreviewItem(
          id: 'image_${file.path}_$i',
          type: MediaPickerPreviewType.image,
          media: Image.file(
            file,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          ),
          onRemove: _isSubmittingPost ? null : () => _removeImage(i),
        ),
      );
    }

    if (_selectedVideo != null) {
      items.add(
        MediaPickerPreviewItem(
          id: 'video_${_selectedVideo!.path}',
          type: MediaPickerPreviewType.video,
          media: _buildVideoPreviewMedia(_selectedVideo!),
          onRemove: _isSubmittingPost ? null : _removeVideo,
        ),
      );
    }

    return items;
  }

  @override
  void dispose() {
    _contentController.dispose();
    _isSubmittingPost = false;
    super.dispose();
  }

  void _submitPost() {
    if (!mounted) return;

    FocusScope.of(context).unfocus();

    final content = _contentController.text.trim();
    if (content.isEmpty &&
        _selectedImages.isEmpty &&
        _selectedVideo == null) {
      _showError('Please write something or add media');
      return;
    }

    setState(() {
      _isSubmittingPost = true;
    });

    final creationBloc = context.read<PostCreationBloc>();
    if (creationBloc.state is PostCreationInProgress) {
      if (mounted) {
        setState(() {
          _isSubmittingPost = false;
        });
      }
      _showError('A post upload is already in progress. Please wait.');
      return;
    }

    final request = CreatePostRequested(
      title: 'Post',
      content: content,
      tags: const [],
      privacy: _privacy,
      imageFiles: _selectedImages,
      videoFile: _selectedVideo,
      mentionedUserIds: _mentionedUserIds,
      groupId: widget.groupId,
    );

    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(CreatePostPage.startedResult);
    }

    creationBloc.add(request);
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

  Widget _buildExistingUploadProgress() {
    return BlocBuilder<PostCreationBloc, PostCreationState>(
      buildWhen: (previous, current) {
        final previousInProgress = previous is PostCreationInProgress;
        final currentInProgress = current is PostCreationInProgress;

        if (previousInProgress != currentInProgress) return true;
        if (previous is PostCreationInProgress &&
            current is PostCreationInProgress) {
          return previous.progress != current.progress ||
              previous.stage != current.stage;
        }
        return false;
      },
      builder: (context, state) {
        if (state is! PostCreationInProgress) return const SizedBox.shrink();

        final view = describePostCreationProgress(
          state,
          hasVideo: _selectedVideo != null,
        );
        final message = '${view.label}...';
        // null keeps the bar moving while a step has no measure yet.
        final progress = view.value;
        final progressText = view.percentText;
        final optimizing =
            state.stage == PostCreationStage.compressingVideo ||
            state.stage == PostCreationStage.convertingVideo;

        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.getCardSurface(context),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppColors.getTextSecondary(
                  context,
                ).withValues(alpha: 0.15),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (optimizing) ...[
                      SpinningGear(
                        size: 16,
                        color: AppColors.getPrimary(context),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      message,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.getTextPrimary(context),
                      ),
                    ),
                    const Spacer(),
                    if (progressText.isNotEmpty)
                      Text(
                        progressText,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.getTextSecondary(context),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: SizedBox(
                    height: 6,
                    child: LinearProgressIndicator(
                      value: progress,
                      backgroundColor: AppColors.getPrimary(
                        context,
                      ).withValues(alpha: 0.15),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        AppColors.getPrimary(context),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  view.hint,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.getTextSecondary(context),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'You can create another post once this finishes.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.getTextSecondary(context),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCommunityBanner(BuildContext context) {
    final hasCover = widget.groupCoverPhotoFileId?.trim().isNotEmpty ?? false;
    final primaryColor = AppColors.getPrimary(context);

    return SizedBox(
      width: double.infinity,
      height: 110,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Background: cover photo or solid tint
          if (hasCover)
            AppImage(
              containerName: 'user',
              fileId: widget.groupCoverPhotoFileId!,
              width: double.infinity,
              height: 110,
              fit: BoxFit.cover,
              enableFullscreenView: false,
            )
          else
            Container(color: primaryColor.withValues(alpha: 0.08)),

          // Gradient overlay (darkens photo for readability, invisible on tint)
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: hasCover ? 0.30 : 0.0),
                  Colors.black.withValues(alpha: hasCover ? 0.55 : 0.0),
                ],
              ),
            ),
          ),

          // Content
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                widget.groupName!,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color:
                      hasCover
                          ? Colors.white
                          : AppColors.getTextPrimary(context),
                  height: 1.15,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),

          // Bottom divider
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Divider(
              height: 1,
              thickness: 1,
              color: AppColors.getDivider(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAudienceSection(BuildContext context) {
    if (_isGroupPost) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.getCardSurface(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppColors.getDivider(context).withValues(alpha: 0.8),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.groups_2_outlined,
              color: AppColors.getPrimary(context),
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              'Group post',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.getTextPrimary(context),
              ),
            ),
          ],
        ),
      );
    }

    return InkWell(
      onTap: _isSubmittingPost ? null : _showPrivacyOptions,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final profilePicId = context.watch<UserProvider>().user.profile?.profilePic;

    return Consumer<ThemeService>(
      builder: (context, themeService, child) {
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, result) async {
              if (didPop) return;
              await _closePage();
            },
            child: Scaffold(
              backgroundColor: AppColors.getBackground(context),
              appBar: AppBar(
                centerTitle: true,
                title: Text(
                  _pageTitle,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: _closePage,
                ),
              ),
              body: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // ── Community banner ──────────────────────────────
                          if (_isGroupPost && widget.groupName != null)
                            _buildCommunityBanner(context),

                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildExistingUploadProgress(),

                                // ── Profile + posting-as row ──────────────
                                Row(
                                  children: [
                                    CircularProfilePicture(
                                      imageUrl: profilePicId,
                                      radius: 22,
                                      useAppImage: true,
                                      containerName: 'user',
                                      backgroundColor: AppColors.getSurface(
                                        context,
                                      ),
                                      iconColor: AppColors.getTextSecondary(
                                        context,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        [
                                              context
                                                  .watch<UserProvider>()
                                                  .user
                                                  .firstName,
                                              context
                                                  .watch<UserProvider>()
                                                  .user
                                                  .lastName,
                                            ]
                                            .where(
                                              (s) =>
                                                  s?.trim().isNotEmpty ?? false,
                                            )
                                            .join(' '),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15,
                                          color: AppColors.getTextPrimary(
                                            context,
                                          ),
                                        ),
                                      ),
                                    ),
                                    _buildAudienceSection(context),
                                  ],
                                ),

                                const SizedBox(height: 16),

                                // ── Text area ─────────────────────────────
                                Container(
                                  constraints: BoxConstraints(
                                    minHeight:
                                        MediaQuery.of(context).size.height *
                                        0.25,
                                    maxHeight:
                                        MediaQuery.of(context).size.height *
                                        0.40,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.getCardSurface(context),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: AppColors.getDivider(context),
                                    ),
                                  ),
                                  child: Stack(
                                    children: [
                                      MentionTextField(
                                        controller: _contentController,
                                        enabled: !_isSubmittingPost,
                                        hintText:
                                            _isGroupPost &&
                                                    widget.groupName != null
                                                ? 'Share something with ${widget.groupName}… (use @ to mention)'
                                                : 'Share your thoughts… (use @ to mention)',
                                        mentionedUserIds: _mentionedUserIds,
                                        onMentionedUsersChanged: (ids) {
                                          if (_isSubmittingPost) return;
                                          setState(
                                            () => _mentionedUserIds = ids,
                                          );
                                        },
                                      ),
                                      Positioned(
                                        bottom: 4,
                                        right: 4,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Builder(
                                              builder: (context) {
                                                final total =
                                                    _selectedImages.length;
                                                if (total > 0) {
                                                  return Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                          right: 4,
                                                          left: 8,
                                                        ),
                                                    child: Text(
                                                      '$total/$_maxImages',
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
                                            IconButton(
                                              icon: Icon(
                                                Icons
                                                    .add_photo_alternate_outlined,
                                                color:
                                                    _isSubmittingPost
                                                        ? AppColors.getTextSecondary(
                                                          context,
                                                        ).withValues(alpha: 0.5)
                                                        : AppColors.getTextSecondary(
                                                          context,
                                                        ),
                                                size: 24,
                                              ),
                                              onPressed:
                                                  _isSubmittingPost
                                                      ? null
                                                      : _openMediaPickerSheet,
                                              tooltip: 'Attach image or video',
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                // ── Media preview ─────────────────────────
                                Builder(
                                  builder: (context) {
                                    final previewItems =
                                        _buildSelectedMediaPreviewItems();
                                    if (previewItems.isEmpty)
                                      return const SizedBox.shrink();
                                    return Column(
                                      children: [
                                        const SizedBox(height: 16),
                                        MediaPickerPreviewGallery(
                                          items: previewItems,
                                          showMonthHeaders: false,
                                        ),
                                        if (_hasVideo &&
                                            VideoUploadLimits.shouldWarn(
                                              _selectedVideoBytes,
                                            ))
                                          _buildLargeVideoWarning(),
                                      ],
                                    );
                                  },
                                ),

                                const SizedBox(height: 24),

                                // ── Submit button ─────────────────────────
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 40),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: BlocBuilder<
                                      PostCreationBloc,
                                      PostCreationState
                                    >(
                                      buildWhen:
                                          (previous, current) =>
                                              (previous
                                                  is PostCreationInProgress) !=
                                              (current
                                                  is PostCreationInProgress),
                                      builder: (context, creationState) {
                                        final backgroundInProgress =
                                            creationState
                                                is PostCreationInProgress;
                                        return ElevatedButton.icon(
                                          onPressed:
                                              (_isSubmittingPost ||
                                                      backgroundInProgress)
                                                  ? null
                                                  : _submitPost,
                                          style: AppButtonStyles.primary(
                                            context,
                                          ).merge(
                                            ElevatedButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 16,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.send_rounded,
                                            size: 20,
                                          ),
                                          label: Text(
                                            backgroundInProgress
                                                ? 'Upload in progress'
                                                : _isSubmittingPost
                                                ? 'Creating...'
                                                : _effectiveSubmitLabel,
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
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
