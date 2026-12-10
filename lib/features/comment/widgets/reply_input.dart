import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/colors.dart';
import '../../../data/provider/user_provider.dart';
import '../../post/models/post_model.dart';
import '../../post/widgets/mention_text_field.dart';
import '../../profile/repositories/profile_repository.dart';
import '../bloc/comment_bloc.dart';
import '../bloc/comment_event.dart';
import '../utils/temp_comment_utility.dart';
import 'comment_mention_text_field.dart';

class ReplyInput extends StatefulWidget {
  final String postId;
  final String parentCommentId;
  final Function(String, List<String>?) onReplySubmitted;
  final VoidCallback onCancel;

  /// When replying to a reply: the author of that reply, mentioned at the start.
  final MentionableUser? mentionUser;

  /// Replaces the profile repository (tests).
  @visibleForTesting
  final ProfileRepository? profileRepository;

  const ReplyInput({
    super.key,
    required this.postId,
    required this.parentCommentId,
    required this.onReplySubmitted,
    required this.onCancel,
    this.mentionUser,
    this.profileRepository,
  });

  @override
  State<ReplyInput> createState() => _ReplyInputState();
}

class _ReplyInputState extends State<ReplyInput> {
  late final MentionHighlightingController _replyController;
  final FocusNode _focusNode = FocusNode();
  bool _isSubmitting = false;
  late final ProfileRepository _profileRepository =
      widget.profileRepository ?? ProfileRepository();
  String? _userProfilePic;
  String _userFullName = '';
  bool _hasText = false;

  // Track mentioned user IDs
  List<String> _mentionedUserIds = [];

  @override
  void initState() {
    super.initState();
    _replyController = MentionHighlightingController();
    _loadUserData();

    // Listen to text changes to update button state
    _replyController.addListener(() {
      final hasText = _replyController.text.trim().isNotEmpty;
      if (_hasText != hasText) {
        setState(() {
          _hasText = hasText;
        });
      }
    });

    final mention = widget.mentionUser;
    if (mention != null) {
      final start = '${mention.mentionText} ';
      _replyController.text = start;
      _replyController.highlightedUsers = [mention];
      _replyController.selection = TextSelection.collapsed(
        offset: start.length,
      );
      _mentionedUserIds = [mention.id];
      _hasText = true;
    }

    // Auto-focus when the reply input appears
    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted) {
        FocusScope.of(context).requestFocus(_focusNode);
      }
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
    _replyController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onMentionedUsersChanged(List<String> mentionedUserIds) {
    setState(() {
      _mentionedUserIds = mentionedUserIds;
    });
  }

  void _submitReply() async {
    final content = _replyController.text.trim();
    if (content.isEmpty) return;

    // Capture mentioned user IDs before clearing
    final mentionedUserIds = List<String>.from(_mentionedUserIds);

    setState(() {
      _isSubmitting = true;
    });

    try {
      // Create author for temporary reply
      final author = Author(
        id: 'current-user',
        firstName: _userFullName.split(' ').first,
        lastName: _userFullName.contains(' ') ? _userFullName.split(' ').last : '',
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

      // Create a temporary reply
      final tempReply = TempCommentUtility.createTemporary(
        content: content,
        postId: widget.postId,
        parentCommentId: widget.parentCommentId,
        author: author,
      );

      // Add the temporary reply to the UI immediately
      context.read<CommentBloc>().add(
        AddTemporaryReplyEvent(reply: tempReply, parentCommentId: widget.parentCommentId),
      );

      // Clear the text field after submission
      _replyController.clear();
      _replyController.highlightedUsers = [];
      _mentionedUserIds = [];

      // Submit the actual reply
      widget.onReplySubmitted(content, mentionedUserIds.isNotEmpty ? mentionedUserIds : null);
    } catch (e) {
      // Ignore errors - comment operation can fail gracefully
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.getSurface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.getPrimary(context), width: 2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: CommentMentionTextField(
              controller: _replyController,
              focusNode: _focusNode,
              hintText: 'Write a reply...',
              mentionedUserIds: _mentionedUserIds,
              onMentionedUsersChanged: _onMentionedUsersChanged,
              onSubmitted: _submitReply,
              enabled: !_isSubmitting,
              decoration: InputDecoration(
                hintText: 'Write a reply...',
                hintStyle: TextStyle(color: AppColors.getTextHint(context), fontSize: 14),
                isDense: true,
                contentPadding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                border: InputBorder.none,
                fillColor: Colors.transparent,
              ),
            ),
          ),
          // Cancel button
          IconButton(
            icon: const Icon(Icons.close),
            padding: const EdgeInsets.all(8),
            constraints: const BoxConstraints(),
            iconSize: 20,
            color: AppColors.getTextSecondary(context),
            onPressed: _isSubmitting ? null : widget.onCancel,
          ),
          // Send button or "Replying..." text
          _isSubmitting
              ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8.0),
                child: Text(
                  'Replying...',
                  style: TextStyle(
                    color: AppColors.getPrimary(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              )
              : IconButton(
                icon: Icon(
                  Icons.send,
                  color: !_hasText ? AppColors.getTextHint(context) : AppColors.getPrimary(context),
                ),
                padding: const EdgeInsets.all(8),
                constraints: const BoxConstraints(),
                iconSize: 20,
                onPressed: !_hasText || _isSubmitting ? null : _submitReply,
              ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}
