import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/comment/widgets/comment_mention_text_field.dart';
import 'package:veryfyd/features/post/widgets/mention_text_field.dart';
import 'package:veryfyd/shared/image-picker/repositories/image_picker_repository.dart';
import 'package:veryfyd/shared/image-picker/widgets/image_picker_widget.dart';

import '../../../core/constants/colors.dart';
import '../../post/models/post_model.dart';
import '../../profile/repositories/profile_repository.dart';
import '../bloc/comment_bloc.dart';
import '../bloc/comment_event.dart';
import '../models/comment_model.dart';
import '../utils/temp_comment_utility.dart';

class CommentInput extends StatefulWidget {
  final String postId;
  final Function(String, String?, List<String>?) onCommentSubmitted;
  final Comment? editingComment;
  final Comment? replyingToComment;
  final VoidCallback? onCancelEdit;
  final VoidCallback? onCancelReply;
  final bool validationSnackBarAtTop;

  /// Replaces the profile repository (tests).
  @visibleForTesting
  final ProfileRepository? profileRepository;

  const CommentInput({
    super.key,
    required this.postId,
    required this.onCommentSubmitted,
    this.editingComment,
    this.replyingToComment,
    this.onCancelEdit,
    this.onCancelReply,
    this.validationSnackBarAtTop = false,
    this.profileRepository,
  });

  @override
  State<CommentInput> createState() => _CommentInputState();
}

class _CommentInputState extends State<CommentInput> {
  late final MentionHighlightingController _commentController;
  final FocusNode _focusNode = FocusNode();
  String? _userProfilePic;
  String _userFullName = '';
  late final ProfileRepository _profileRepository =
      widget.profileRepository ?? ProfileRepository();
  bool _isSubmitting = false;
  OverlayEntry? _validationOverlay;
  Timer? _validationTimer;

  File? _selectedImage;
  String? _existingImageFileId;
  final GlobalKey<ImagePickerWidgetState> _imagePickerKey =
      GlobalKey<ImagePickerWidgetState>();

  // Track mentioned user IDs
  List<String> _mentionedUserIds = [];

  bool get _isEditMode => widget.editingComment != null;
  bool get _isReplyMode => widget.replyingToComment != null;
  bool get _canAttachImage => !_isReplyMode;

  @override
  void initState() {
    super.initState();
    _commentController = MentionHighlightingController();
    _loadUserData();
    // Initialize edit mode after the first frame to allow setState
    if (widget.editingComment != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _initializeEditMode();
      });
    }
  }

  void _initializeEditMode() {
    if (widget.editingComment != null) {
      final comment = widget.editingComment!;
      final highlightedUsers = _buildInitialHighlightedUsers(comment);

      setState(() {
        _commentController.text = comment.content;
        _existingImageFileId = comment.imageFileId;

        // Pre-populate mentioned user IDs
        _mentionedUserIds = comment.mentionedUsers.map((u) => u.id).toList();

        // Set up highlighted users for mention display
        _commentController.highlightedUsers = highlightedUsers;
      });

      // Focus the text field in edit mode
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted) {
          FocusScope.of(context).requestFocus(_focusNode);
        }
      });
    }
  }

  List<MentionableUser> _buildInitialHighlightedUsers(Comment comment) {
    final users =
        comment.mentionedUsers
            .map(
              (user) => MentionableUser(
                id: user.id,
                firstName: user.firstName,
                lastName: user.lastName,
                profilePic: user.profilePictureUrl,
              ),
            )
            .toList();

    if (RegExp(
      r'(^|\s)@everyone\b',
      caseSensitive: false,
    ).hasMatch(comment.content)) {
      users.insert(
        0,
        MentionableUser(
          id: MentionableUser.everyoneId,
          firstName: 'everyone',
          lastName: '',
          isEveryone: true,
          memberIds: comment.mentionedUsers.map((user) => user.id).toList(),
        ),
      );
    }

    return users;
  }

  @override
  void didUpdateWidget(CommentInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Handle when editingComment changes
    if (widget.editingComment != oldWidget.editingComment) {
      if (widget.editingComment != null) {
        _initializeEditMode();
      } else {
        // Clear edit mode
        setState(() {
          _commentController.clear();
          _commentController.highlightedUsers = [];
          _mentionedUserIds = [];
          _existingImageFileId = null;
          _selectedImage = null;
        });
        _imagePickerKey.currentState?.clearSelectedImages();
      }
    }

    final oldReplyingId = oldWidget.replyingToComment?.id;
    final newReplyingId = widget.replyingToComment?.id;
    if (oldReplyingId != newReplyingId) {
      // Reset attachment state when switching reply targets or leaving reply mode.
      setState(() {
        _selectedImage = null;
        _existingImageFileId = null;
      });
      _imagePickerKey.currentState?.clearSelectedImages();

      final target = widget.replyingToComment;
      if (target != null && target.parentCommentId != null) {
        _startWithMention(target);
      } else {
        _dropMentionOf(oldWidget.replyingToComment);
      }

      if (newReplyingId != null) {
        Future.delayed(const Duration(milliseconds: 100), () {
          if (mounted) {
            FocusScope.of(context).requestFocus(_focusNode);
          }
        });
      }
    }
  }

  MentionableUser _mentionUserOf(Comment reply) {
    final author = reply.author;
    return MentionableUser(
      id: author.id,
      firstName: author.firstName,
      lastName: author.lastName,
      profilePic: author.profile.profilePic,
    );
  }

  /// A reply to a reply starts with the @mention of the person answered.
  void _startWithMention(Comment reply) {
    final mention = _mentionUserOf(reply);
    final start = '${mention.mentionText} ';
    setState(() {
      _commentController.text = start;
      _commentController.highlightedUsers = [mention];
      _commentController.selection = TextSelection.collapsed(
        offset: start.length,
      );
      _mentionedUserIds = [mention.id];
    });
  }

  /// Leaving a reply-to-reply: the untouched @mention goes away with it.
  void _dropMentionOf(Comment? reply) {
    if (reply == null || reply.parentCommentId == null) return;
    final start = '${_mentionUserOf(reply).mentionText} ';
    if (_commentController.text != start) return;
    setState(() {
      _commentController.clear();
      _commentController.highlightedUsers = [];
      _mentionedUserIds = [];
    });
  }

  /// The signed-in user's name and picture from [UserProvider], when it
  /// already holds them: no profile request is needed then. The picture is the
  /// stored file id, which the comment avatar resolves like any other author's.
  /// False when there is no provider or it has not loaded the user yet.
  bool _applyUserFromProvider() {
    try {
      final user = Provider.of<UserProvider>(context, listen: false).user;
      final name = '${user.firstName ?? ''} ${user.lastName ?? ''}'.trim();
      if (name.isEmpty) return false;
      _userFullName = name;
      _userProfilePic = user.profile?.profilePic;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _loadUserData() async {
    if (_applyUserFromProvider()) return;
    try {
      final profilePic = await _profileRepository.getUserProfilePicture();
      final fullName = await _profileRepository.getUserFullName();
      if (mounted) {
        setState(() {
          _userProfilePic = profilePic;
          _userFullName = fullName;
        });
      }
    } catch (e) {
      // Ignore errors - comment operation can fail gracefully
    }
  }

  @override
  void dispose() {
    _validationTimer?.cancel();
    _validationOverlay?.remove();
    _commentController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onMentionedUsersChanged(List<String> mentionedUserIds) {
    setState(() {
      _mentionedUserIds = mentionedUserIds;
    });
  }

  void _showValidationError(String message) {
    if (widget.validationSnackBarAtTop) {
      _validationTimer?.cancel();
      _validationOverlay?.remove();
      final overlay = Overlay.of(context, rootOverlay: true);
      final theme = Theme.of(context);
      _validationOverlay = OverlayEntry(
        builder:
            (overlayContext) => Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: SafeArea(
                bottom: false,
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  label: message,
                  child: ExcludeSemantics(
                    child: Material(
                      color:
                          theme.snackBarTheme.backgroundColor ??
                          const Color(0xFF323232),
                      elevation: 6,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Text(
                          message,
                          style:
                              theme.snackBarTheme.contentTextStyle ??
                              const TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
      );
      overlay.insert(_validationOverlay!);
      _validationTimer = Timer(const Duration(seconds: 2), () {
        _validationOverlay?.remove();
        _validationOverlay = null;
      });
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  void _submitComment() async {
    final content = _commentController.text.trim();
    final hasImage =
        _canAttachImage &&
        (_selectedImage != null || _existingImageFileId != null);

    // Validation: require content for replies, or content/image for comments.
    if (content.isEmpty && !hasImage) {
      _showValidationError(
        _isReplyMode ? 'Please write a reply' : 'Please add some text or an image',
      );
      return;
    }

    // Validation: 1600 character limit
    if (content.length > 1600) {
      _showValidationError('Comment exceeds 1600 character limit');
      return;
    }

    // Capture mentioned user IDs before clearing
    final mentionedUserIds = List<String>.from(_mentionedUserIds);

    // Set submitting state
    setState(() {
      _isSubmitting = true;
    });

    try {
      String? imageFileId = _canAttachImage ? _existingImageFileId : null;

      // Upload new image if selected
      if (_canAttachImage && _selectedImage != null) {
        imageFileId = await ImagePickerRepository().uploadImage(
          'user',
          _selectedImage!,
        );
      }

      if (_isEditMode) {
        // For edit mode, just call the callback - no temporary comment needed
        widget.onCommentSubmitted(
          content,
          imageFileId,
          mentionedUserIds.isNotEmpty ? mentionedUserIds : null,
        );
      } else if (!_isReplyMode) {
        // Create author for temporary comment (new comment mode only)
        final author = Author(
          id: 'current-user',
          firstName: _userFullName.split(' ').first,
          lastName:
              _userFullName.contains(' ') ? _userFullName.split(' ').last : '',
          email: '',
          profile: Profile(
            id: 'current-profile',
            userName: '',
            profilePic: _userProfilePic ?? '',
            aboutMe: '',
            gender: '',
            birthdate: DateTime.now(),
          ),
          educationalBackground: const [],
          contactInformation: const [],
          workplace: const [],
        );

        // Create a temporary comment using the renamed extension method
        final tempComment = TempCommentUtility.createTemporary(
          content: content,
          postId: widget.postId,
          author: author,
          imageFileId: imageFileId,
        );

        // Add the temporary comment to the UI immediately
        if (mounted) {
          context.read<CommentBloc>().add(
            AddTemporaryCommentEvent(comment: tempComment),
          );
        }

        // Pass the comment content to the parent widget for actual submission
        widget.onCommentSubmitted(
          content,
          imageFileId,
          mentionedUserIds.isNotEmpty ? mentionedUserIds : null,
        );
      } else {
        // Reply mode uses the same input, but no temporary inline reply widget.
        widget.onCommentSubmitted(
          content,
          null,
          mentionedUserIds.isNotEmpty ? mentionedUserIds : null,
        );
      }

      // Clear the text field immediately after submission
      _commentController.clear();
      _commentController.highlightedUsers = [];
      _mentionedUserIds = [];
      _existingImageFileId = null;

      // Unfocus the text field
      _focusNode.unfocus();

      // Clear selected image after submission
      setState(() {
        _selectedImage = null;
      });
      if (_canAttachImage) {
        _imagePickerKey.currentState?.clearSelectedImages();
      }
    } catch (e) {
      // Ignore errors - comment operation can fail gracefully
    } finally {
      // Reset submitting state if still mounted
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  void _onImageSelected(List<File> images) {
    if (images.isNotEmpty) {
      setState(() {
        _selectedImage = images.first; // Accept only the first image
        _existingImageFileId =
            null; // Clear existing image when new one is selected
      });
    }
  }

  void _removeExistingImage() {
    setState(() {
      _existingImageFileId = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Show existing image preview in edit mode
        if (_canAttachImage &&
            _isEditMode &&
            _existingImageFileId != null &&
            _selectedImage == null)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
            padding: const EdgeInsets.all(8.0),
            decoration: BoxDecoration(
              color: AppColors.getSurface(context),
              borderRadius: BorderRadius.circular(8.0),
              border: Border.all(color: AppColors.getDivider(context)),
            ),
            child: Row(
              children: [
                const Icon(Icons.image, size: 24),
                const SizedBox(width: 8),
                const Expanded(child: Text('Existing image attached')),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: _removeExistingImage,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
        if (_canAttachImage)
          ImagePickerWidget(
            key: _imagePickerKey,
            onImagesSelected: _onImageSelected,
            maxImages: 1,
            maxHeight: 100.0,
          ),
        // Edit mode indicator
        if (_isEditMode)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 8.0,
            ),
            color: AppColors.getPrimary(context).withValues(alpha: 0.1),
            child: Row(
              children: [
                Icon(
                  Icons.edit,
                  size: 16,
                  color: AppColors.getPrimary(context),
                ),
                const SizedBox(width: 8),
                Text(
                  'Editing comment',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.getPrimary(context),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: widget.onCancelEdit,
                  child: Text(
                    'Cancel',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.getPrimary(context),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (_isReplyMode && !_isEditMode)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 8.0,
            ),
            color: AppColors.getPrimary(context).withValues(alpha: 0.1),
            child: Row(
              children: [
                Icon(
                  Icons.reply,
                  size: 16,
                  color: AppColors.getPrimary(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Replying to ${widget.replyingToComment?.author.fullName ?? 'comment'}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.getPrimary(context),
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                GestureDetector(
                  onTap: widget.onCancelReply,
                  child: Text(
                    'Cancel',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.getPrimary(context),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 16.0), // Add bottom margin
          child: Row(
            children: [
              if (_canAttachImage)
                IconButton(
                  icon: const Icon(Icons.photo_outlined),
                  onPressed: () {
                    if (!_isSubmitting) {
                      _imagePickerKey.currentState?.pickImages();
                    }
                  },
                ),
              if (!_canAttachImage) const SizedBox(width: 8),
              Expanded(
                child: CommentMentionTextField(
                  controller: _commentController,
                  focusNode: _focusNode,
                  hintText:
                      _isEditMode
                          ? 'Edit your comment...'
                          : _isReplyMode
                          ? 'Write a reply...'
                          : 'Write a comment...',
                  mentionedUserIds: _mentionedUserIds,
                  onMentionedUsersChanged: _onMentionedUsersChanged,
                  onSubmitted: _submitComment,
                  enabled: !_isSubmitting,
                ),
              ),
              IconButton(
                icon:
                    _isSubmitting
                        ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : Icon(_isEditMode ? Icons.check : Icons.send),
                onPressed: _isSubmitting ? null : _submitComment,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
