import 'dart:io';
import 'package:equatable/equatable.dart';

import '../models/post_privacy.dart';
import '../models/post_model.dart';

abstract class PostEvent extends Equatable {
  const PostEvent();

  @override
  List<Object?> get props => [];
}

class LoadPostsEvent extends PostEvent {
  final bool showLoading;
  final bool reset; // If true, resets page number
  final bool isVerified;
  final int? page; // Specific page to load, null for next page
  final int pageSize;
  final String? hashtag;

  const LoadPostsEvent({
    this.showLoading = false,
    this.reset = false,
    this.isVerified = true,
    this.page,
    this.pageSize = 5,
    this.hashtag,
  });

  @override
  List<Object?> get props => [
    showLoading,
    reset,
    isVerified,
    page,
    pageSize,
    hashtag,
  ];
}

class CreatePostEvent extends PostEvent {
  final String title;
  final String content;
  final List<String> tags;
  final PostPrivacy privacy;
  final List<String> imageUrls;

  const CreatePostEvent({
    required this.title,
    required this.content,
    this.tags = const [],
    this.privacy = PostPrivacy.public,
    this.imageUrls = const [],
  });

  @override
  List<Object?> get props => [title, content, tags, privacy, imageUrls];
}

class CreatePostWithMediaEvent extends PostEvent {
  final String title;
  final String content;
  final List<String> tags;
  final PostPrivacy privacy;
  final List<File> imageFiles;
  final File? videoFile;
  final List<String> mentionedUserIds;

  const CreatePostWithMediaEvent({
    required this.title,
    required this.content,
    this.tags = const [],
    this.privacy = PostPrivacy.public,
    this.imageFiles = const [],
    this.videoFile,
    this.mentionedUserIds = const [],
  });

  @override
  List<Object?> get props => [
    title,
    content,
    tags,
    privacy,
    imageFiles,
    mentionedUserIds,
  ];
}

class LoadUserProfileEvent extends PostEvent {
  const LoadUserProfileEvent();
}

class ReactToPostEvent extends PostEvent {
  final String postId;
  final String reactionType;

  const ReactToPostEvent({required this.postId, required this.reactionType});

  @override
  List<Object?> get props => [postId, reactionType];
}

class LoadAvailableReactionsEvent extends PostEvent {
  const LoadAvailableReactionsEvent();
}

class CommentOnPostEvent extends PostEvent {
  final String postId;
  final String content;

  const CommentOnPostEvent({required this.postId, required this.content});

  @override
  List<Object?> get props => [postId, content];
}

class DeletePostEvent extends PostEvent {
  final String postId;

  const DeletePostEvent({required this.postId});

  @override
  List<Object?> get props => [postId];
}

class LoadPopularPostsEvent extends PostEvent {
  final bool showLoading;
  final bool reset; // If true, resets page number
  final String? hashtag;

  const LoadPopularPostsEvent({
    this.showLoading = false,
    this.reset = false,
    this.hashtag,
  });

  @override
  List<Object?> get props => [showLoading, reset, hashtag];
}

class FetchPostStatsEvent extends PostEvent {
  final String userId;
  const FetchPostStatsEvent(this.userId);

  @override
  List<Object?> get props => [userId];
}

class FetchPostsByAuthor extends PostEvent {
  final String userId;
  final bool reset;

  const FetchPostsByAuthor(this.userId, {this.reset = false});

  @override
  List<Object?> get props => [userId, reset];
}

class PostUserProfileLoadedEvent extends PostEvent {
  final String profilePicture;
  final String fullName;

  const PostUserProfileLoadedEvent({
    required this.profilePicture,
    required this.fullName,
  });

  @override
  List<Object?> get props => [profilePicture, fullName];
}

class UpdatePostEvent extends PostEvent {
  final String postId;
  final String title;
  final String content;
  final List<String>? tags;
  final PostPrivacy? privacy;
  final List<String>? imageUrls;
  final File? videoFile;
  final List<String>? mentionedUserIds;

  const UpdatePostEvent({
    required this.postId,
    required this.title,
    required this.content,
    this.tags,
    this.privacy,
    this.imageUrls,
    this.videoFile,
    this.mentionedUserIds,
  });

  @override
  List<Object?> get props => [
    postId,
    title,
    content,
    tags,
    privacy,
    imageUrls,
    videoFile,
    mentionedUserIds,
  ];
}

class UpdatePostWithImagesEvent extends PostEvent {
  final String postId;
  final String title;
  final String content;
  final List<String>? tags;
  final PostPrivacy? privacy;
  final List<File>? imageFiles;
  final List<String>? mentionedUserIds;

  const UpdatePostWithImagesEvent({
    required this.postId,
    required this.title,
    required this.content,
    this.tags,
    this.privacy,
    this.imageFiles,
    this.mentionedUserIds,
  });

  @override
  List<Object?> get props => [
    postId,
    title,
    content,
    tags,
    privacy,
    imageFiles,
    mentionedUserIds,
  ];
}

class ClearPostsEvent extends PostEvent {
  const ClearPostsEvent();
}

class InsertCreatedPostEvent extends PostEvent {
  final Post post;

  /// Level of the signed-in author, applied to [post] (see
  /// `PostAuthorUserLevel.withAuthorUserLevel`).
  final int? authorUserLevel;

  const InsertCreatedPostEvent({required this.post, this.authorUserLevel});

  @override
  List<Object?> get props => [post, authorUserLevel];
}

class RefreshSinglePostEvent extends PostEvent {
  final String postId;

  const RefreshSinglePostEvent({required this.postId});

  @override
  List<Object?> get props => [postId];
}

class LoadCommunityPostsEvent extends PostEvent {
  final bool showLoading;
  final bool reset;
  final String? hashtag;

  const LoadCommunityPostsEvent({
    this.showLoading = false,
    this.reset = false,
    this.hashtag,
  });

  @override
  List<Object?> get props => [showLoading, reset, hashtag];
}

class SharePostToFeedEvent extends PostEvent {
  final String postId;
  final String? title;
  final String? content;
  final List<String> mentionedUserIds;

  /// Level of the signed-in user, applied to the shared post's author.
  final int? authorUserLevel;

  const SharePostToFeedEvent({
    required this.postId,
    this.title,
    this.content,
    this.mentionedUserIds = const [],
    this.authorUserLevel,
  });

  @override
  List<Object?> get props => [
    postId,
    title,
    content,
    mentionedUserIds,
    authorUserLevel,
  ];
}

/// A post deleted outside this bloc, through the repository directly (the
/// group page's moderator delete). The bloc records it so the home feed
/// drops the post and later pages leave it out; no request is made.
class PostDeletedExternallyEvent extends PostEvent {
  final String postId;

  const PostDeletedExternallyEvent({required this.postId});

  @override
  List<Object?> get props => [postId];
}
