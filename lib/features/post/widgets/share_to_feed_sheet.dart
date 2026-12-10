import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import 'package:veryfyd/shared/widgets/account_display_name.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/post/widgets/mention_text_field.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';

class ShareToFeedDraft {
  const ShareToFeedDraft({this.caption, this.mentionedUserIds = const []});

  final String? caption;
  final List<String> mentionedUserIds;
}

class ShareToFeedSheet extends StatefulWidget {
  const ShareToFeedSheet({
    super.key,
    required this.authorName,
    required this.authorProfilePicFileId,
    required this.postContent,
    this.authorId,
    this.authorNickname = '',
    this.authorUseNickname = false,
  });

  final String authorName;
  final String? authorId;
  final String authorNickname;
  final bool authorUseNickname;
  final String authorProfilePicFileId;
  final String postContent;

  @override
  State<ShareToFeedSheet> createState() => _ShareToFeedSheetState();
}

class _ShareToFeedSheetState extends State<ShareToFeedSheet> {
  late final MentionHighlightingController _captionController;
  List<String> _mentionedUserIds = const [];

  @override
  void initState() {
    super.initState();
    _captionController = MentionHighlightingController();
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authorName = widget.authorName.trim();
    final authorInitial =
        authorName.isNotEmpty ? authorName[0].toUpperCase() : '?';

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.repeat_rounded,
                    color: AppColors.getTextPrimary(context),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Share to Feed',
                    style: TextStyle(
                      color: AppColors.getTextPrimary(context),
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.getCardSurface(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.getTextSecondary(
                      context,
                    ).withValues(alpha: 0.2),
                  ),
                ),
                child: Row(
                  children: [
                    CircularProfilePicture(
                      imageUrl: widget.authorProfilePicFileId,
                      radius: 16,
                      useAppImage: true,
                      containerName: 'user',
                      backgroundColor: Colors.grey.shade300,
                      fallbackChild: Text(
                        authorInitial,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AccountDisplayName(
                            realName:
                                authorName.isNotEmpty
                                    ? authorName
                                    : 'Unknown user',
                            nickname: widget.authorNickname,
                            useNickname: widget.authorUseNickname,
                            authorId: widget.authorId,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.getTextPrimary(context),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (widget.postContent.trim().isNotEmpty)
                            Text(
                              widget.postContent.trim(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                height: 180,
                decoration: BoxDecoration(
                  color: AppColors.getCardSurface(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.getTextSecondary(
                      context,
                    ).withValues(alpha: 0.3),
                  ),
                ),
                child: MentionTextField(
                  controller: _captionController,
                  hintText: 'Add a caption (optional). Use @ or @everyone',
                  mentionedUserIds: _mentionedUserIds,
                  onMentionedUsersChanged: (ids) {
                    setState(() {
                      _mentionedUserIds = ids;
                    });
                  },
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    final trimmed = _captionController.text.trim();
                    Navigator.of(context).pop(
                      ShareToFeedDraft(
                        caption: trimmed.isNotEmpty ? trimmed : null,
                        mentionedUserIds: _mentionedUserIds,
                      ),
                    );
                  },
                  style: AppButtonStyles.primary(context).merge(
                    ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  child: const Text(
                    'Share',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
