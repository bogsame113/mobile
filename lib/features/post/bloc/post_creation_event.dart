import 'dart:io';

import 'package:equatable/equatable.dart';

import '../models/post_privacy.dart';

abstract class PostCreationEvent extends Equatable {
  const PostCreationEvent();

  @override
  List<Object?> get props => [];
}

class CreatePostRequested extends PostCreationEvent {
  final String title;
  final String content;
  final List<String> tags;
  final PostPrivacy privacy;
  final List<File> imageFiles;
  final File? videoFile;
  final List<String> mentionedUserIds;
  final String? groupId;

  const CreatePostRequested({
    required this.title,
    required this.content,
    this.tags = const [],
    this.privacy = PostPrivacy.public,
    this.imageFiles = const [],
    this.videoFile,
    this.mentionedUserIds = const [],
    this.groupId,
  });

  @override
  List<Object?> get props => [
    title,
    content,
    tags,
    privacy,
    imageFiles,
    videoFile,
    mentionedUserIds,
    groupId,
  ];
}

class ResetPostCreation extends PostCreationEvent {
  const ResetPostCreation();
}
