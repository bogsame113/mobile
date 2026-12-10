import 'package:equatable/equatable.dart';
import '../models/post_model.dart';
import '../models/reaction_model.dart';
import '../../../core/network/network_error_analyzer.dart';

abstract class PostState extends Equatable {
  const PostState();

  @override
  List<Object?> get props => [];
}

class PostInitialState extends PostState {}

class PostLoadingState extends PostState {}

class PostLoadedState extends PostState {
  final List<Post> posts;
  final List<Reaction>? availableReactions;
  // A buffered page can finish without changing posts. Rebuild pagination
  // controls even then, so an exhausted feed cannot retain a loading footer.
  final int paginationRevision;

  const PostLoadedState({
    required this.posts,
    this.availableReactions,
    this.paginationRevision = 0,
  });

  @override
  List<Object?> get props => [posts, availableReactions, paginationRevision];
}

class PostErrorState extends PostState {
  final String message;

  const PostErrorState({required this.message});

  @override
  List<Object?> get props => [message];
}

class PostSubmittingState extends PostState {}

class PostSubmittedState extends PostState {
  final Post post;

  const PostSubmittedState({required this.post});

  @override
  List<Object?> get props => [post];
}

class PostRefreshingState extends PostState {
  final List<Post> posts; // Keep existing posts visible during refresh

  const PostRefreshingState({required this.posts});

  @override
  List<Object?> get props => [posts];
}

class ReactionsLoadedState extends PostState {
  final List<Reaction> reactions;

  const ReactionsLoadedState({required this.reactions});

  @override
  List<Object?> get props => [reactions];
}

class ReactionsLoadingState extends PostState {}

class ReactionsErrorState extends PostState {
  final String message;

  const ReactionsErrorState({required this.message});

  @override
  List<Object?> get props => [message];
}

class PostStatsLoadedState extends PostState {
  final int total;
  final int publicCount;
  final int privateCount;

  const PostStatsLoadedState({
    required this.total,
    required this.publicCount,
    required this.privateCount,
  });

  @override
  List<Object?> get props => [total, publicCount, privateCount];
}

class PostByAuthorInitial extends PostState {}

class PostByAuthorLoading extends PostState {}

class PostByAuthorLoaded extends PostState {
  final List<Post> posts;

  const PostByAuthorLoaded(this.posts);

  @override
  List<Object?> get props => [posts];
}

class PostByAuthorError extends PostState {
  final String message;

  const PostByAuthorError(this.message);

  @override
  List<Object?> get props => [message];
}

class PostUserProfileLoadingState extends PostState {}

class PostUserProfileLoadedState extends PostState {
  final String profilePicture;
  final String fullName;

  const PostUserProfileLoadedState({
    required this.profilePicture,
    required this.fullName,
  });

  @override
  List<Object?> get props => [profilePicture, fullName];
}

class PostUserProfileErrorState extends PostState {
  final String message;

  const PostUserProfileErrorState({required this.message});

  @override
  List<Object?> get props => [message];
}

// Network-specific error states
class PostNetworkErrorState extends PostState {
  final NetworkErrorInfo errorInfo;
  final List<Post> cachedPosts; // Show cached posts if available

  const PostNetworkErrorState({
    required this.errorInfo,
    this.cachedPosts = const [],
  });

  @override
  List<Object?> get props => [errorInfo, cachedPosts];

  // Convenience getters for common error types
  bool get isNoInternet => errorInfo.type == NetworkErrorType.noInternet;
  bool get isTimeout => errorInfo.type == NetworkErrorType.timeout;
  bool get isServerError => errorInfo.type == NetworkErrorType.serverError;
  bool get isRetryable => errorInfo.isRetryable;
}

class PostRetryingState extends PostState {
  final NetworkErrorInfo previousError;
  final List<Post> cachedPosts;
  final int retryAttempt;

  const PostRetryingState({
    required this.previousError,
    this.cachedPosts = const [],
    this.retryAttempt = 1,
  });

  @override
  List<Object?> get props => [previousError, cachedPosts, retryAttempt];
}

class PostUpdatingState extends PostState {
  final Post originalPost;

  const PostUpdatingState({required this.originalPost});

  @override
  List<Object?> get props => [originalPost];
}

class PostUpdatedState extends PostState {
  final Post updatedPost;

  const PostUpdatedState({required this.updatedPost});

  @override
  List<Object?> get props => [updatedPost];
}

class PostUpdateErrorState extends PostState {
  final String message;
  final Post originalPost;

  const PostUpdateErrorState({
    required this.message,
    required this.originalPost,
  });

  @override
  List<Object?> get props => [message, originalPost];
}

class PostDeletedState extends PostLoadedState {
  final String deletedPostId;
  final List<Post> updatedPosts;

  const PostDeletedState({
    required this.deletedPostId,
    required this.updatedPosts,
  }) : super(posts: updatedPosts);

  @override
  List<Object?> get props => [deletedPostId, updatedPosts];
}

class PostDeleteErrorState extends PostLoadedState {
  final String postId;
  final String message;

  const PostDeleteErrorState({
    required this.postId,
    required this.message,
    required List<Post> posts,
  }) : super(posts: posts);

  @override
  List<Object?> get props => [postId, message, posts];
}

class PostVideoUploadingState extends PostState {
  final double progress;

  const PostVideoUploadingState(this.progress);
}

class PostSharingState extends PostState {}

class PostSharedState extends PostState {
  final Post sharedPost;
  final String postId;

  const PostSharedState({required this.sharedPost, required this.postId});

  @override
  List<Object?> get props => [sharedPost, postId];
}

class PostShareErrorState extends PostState {
  final String message;
  final String postId;

  const PostShareErrorState({required this.message, required this.postId});

  @override
  List<Object?> get props => [message, postId];
}
