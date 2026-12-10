import 'package:equatable/equatable.dart';

import '../models/post_model.dart';

enum PostCreationStage {
  compressingVideo,
  convertingVideo,
  uploadingMedia,
  creatingPost,
}

abstract class PostCreationState extends Equatable {
  const PostCreationState();

  @override
  List<Object?> get props => [];
}

class PostCreationIdle extends PostCreationState {
  const PostCreationIdle();
}

class PostCreationInProgress extends PostCreationState {
  final PostCreationStage stage;
  final double? progress;

  const PostCreationInProgress({required this.stage, this.progress});

  @override
  List<Object?> get props => [stage, progress];
}

class PostCreationSuccess extends PostCreationState {
  final Post post;

  const PostCreationSuccess({required this.post});

  @override
  List<Object?> get props => [post];
}

class PostCreationFailure extends PostCreationState {
  final String message;

  const PostCreationFailure({required this.message});

  @override
  List<Object?> get props => [message];
}
