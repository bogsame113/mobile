import 'package:equatable/equatable.dart';

/// Feed-level metadata for fullscreen vertical video playback.
class VideoFeedItem extends Equatable {
  final String fileId;
  final String? postId;
  final String? groupId;
  final String? authorId;
  final String? authorFullName;
  final String? authorNickname;
  final bool authorUseNickname;
  final String? authorProfilePicFileId;

  /// Author level, selects the star border around the avatar.
  final int? authorUserLevel;
  final String? postContent;
  final int? commentCount;
  final int? shareCount;
  final int? viewCount;

  const VideoFeedItem({
    required this.fileId,
    this.postId,
    this.groupId,
    this.authorId,
    this.authorFullName,
    this.authorNickname,
    this.authorUseNickname = false,
    this.authorProfilePicFileId,
    this.authorUserLevel,
    this.postContent,
    this.commentCount,
    this.shareCount,
    this.viewCount,
  });

  @override
  List<Object?> get props => [
    fileId,
    postId,
    groupId,
    authorId,
    authorFullName,
    authorNickname,
    authorUseNickname,
    authorProfilePicFileId,
    authorUserLevel,
    postContent,
    commentCount,
    shareCount,
    viewCount,
  ];
}
