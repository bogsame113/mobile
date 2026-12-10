import 'package:flutter_bloc/flutter_bloc.dart';
import 'dart:async';
import 'package:dio/dio.dart';
import '../repositories/post_repository.dart';
import '../models/post_model.dart';
import '../models/post_privacy.dart';
import '../utils/hashtag_utils.dart';
import '../../../core/api/session_cleanup.dart';
import '../../../core/network/network_error_analyzer.dart';
import '../../../shared/image-picker/repositories/image_picker_repository.dart';
import '../../group/repositories/group_repository.dart';
import 'post_event.dart';
import 'post_state.dart';

class PostBloc extends Bloc<PostEvent, PostState> {
  final PostRepository _postRepository;
  final GroupRepository? _groupRepository;
  int currentPage = 1;
  bool hasMore = true;
  bool _isFetching = false;
  final int _pageSize = 5;

  /// The Community tab reads through [GroupRepository.getMyCommunityPosts],
  /// which keeps the community list and per-community paging. A load that
  /// started before a refresh is dropped through [_communityLoadGeneration].
  static const int _communityPageSize = 10;
  late final GroupRepository _communityRepository =
      _groupRepository ?? GroupRepository();
  int _communityLoadGeneration = 0;
  // Bumped only by a community reset. A page that went stale through
  // resetPagination() alone has already been taken out of the repository's
  // buffer, so it is held in [_communityStash] for the next load instead of
  // being lost; a community reset starts a new feed and drops it. When the
  // stale load was itself a reset (pull-to-refresh), [_communityStashReplaces]
  // makes the load that takes the stash replace the shown list, as the
  // refresh would have.
  int _communityResetGeneration = 0;
  final List<Post> _communityStash = <Post>[];
  bool _communityStashReplaces = false;
  final Map<String, Post> _recentPendingPosts = <String, Post>{};
  Post? _recentRegularFrontier;
  int _recentLoadGeneration = 0;
  // A Popular load that a newer Popular reset or resetPagination() has
  // superseded leaves the list and paging alone.
  int _popularLoadGeneration = 0;
  int _recentPaginationRevision = 0;
  final Map<String, _RecentlyCreatedPost> _recentlyCreatedPosts =
      <String, _RecentlyCreatedPost>{};
  final Set<String> _successfullyDeletedPostIds = <String>{};
  static const Duration _recentlyCreatedPostRetention = Duration(minutes: 5);
  // The hashtag the Recent list was last loaded with (null: no filter). A
  // just-created post is shown in that list only if it carries the hashtag.
  String? _recentHashtag;

  // Public getter for fetching state
  bool get isFetching => _isFetching;

  // Method to reset pagination state (useful when switching tabs)
  void resetPagination() {
    _resetRecentMerge();
    _popularLoadGeneration++;
    _communityLoadGeneration++;
    currentPage = 1;
    hasMore = true;
    _isFetching = false;
  }

  void _resetRecentMerge() {
    _recentLoadGeneration++;
    _recentPendingPosts.clear();
    _recentRegularFrontier = null;
  }

  List<Post> _mergeRecentPage({
    required List<Post> existing,
    required List<Post> regular,
    required List<Post> community,
    required bool regularHasMore,
  }) {
    final visibleIds = existing.map((post) => post.id).toSet();
    for (final post in regular) {
      if (_recentRegularFrontier == null ||
          PostRepository.compareRecentPosts(post, _recentRegularFrontier!) > 0) {
        _recentRegularFrontier = post;
      }
    }
    for (final post in [...regular, ...community]) {
      if (!visibleIds.contains(post.id) && !_isSuccessfullyDeleted(post)) {
        _recentPendingPosts.putIfAbsent(post.id, () => post);
      }
    }
    _recentPendingPosts.removeWhere((id, post) =>
        visibleIds.contains(id) || _isSuccessfullyDeleted(post));
    final tail = existing.isEmpty ? null : existing.last;
    final ready = _recentPendingPosts.values.where((post) {
      // A newly discovered newer post belongs to the next refresh, not in
      // the middle of a feed the user is already reading.
      if (tail != null && PostRepository.compareRecentPosts(post, tail) < 0) {
        return false;
      }
      // Do not expose an old community post before newer regular pages.
      return !regularHasMore ||
          (_recentRegularFrontier != null &&
              PostRepository.compareRecentPosts(post, _recentRegularFrontier!) <= 0);
    });
    final next = PostRepository.sortRecentPosts(ready);
    for (final post in next) {
      _recentPendingPosts.remove(post.id);
    }
    return [...existing, ...next];
  }

  /// Returns true if the post belongs to any group.
  bool _isGroupPost(Post post) {
    final gid = post.groupId?.trim() ?? '';
    return gid.isNotEmpty && gid != '00000000-0000-0000-0000-000000000000';
  }

  /// Efficiently removes duplicates using Set-based lookup (O(n) instead of O(n²))
  List<Post> _deduplicatePosts(List<Post> existing, List<Post> incoming) {
    final existingIds = existing.map((p) => p.id).toSet();
    return incoming.where((post) => !existingIds.contains(post.id)).toList();
  }

  // Bumped when a session ends. A handler that started before the bump can no
  // longer change the state (see [_on]).
  int _session = 0;

  /// Drops what belongs to the account whose session just ended. Registered
  /// with [SessionCleanup], so it runs on logout and on an expired session.
  void endSession() {
    if (isClosed) return;
    _session++;
    _recentlyCreatedPosts.clear();
    add(const ClearPostsEvent());
  }

  /// Registers [handler] so that nothing it emits after the session it started
  /// in has ended reaches the state: a request that answers late must not put
  /// the previous account's posts back.
  void _on<E extends PostEvent>(EventHandler<E, PostState> handler) {
    on<E>((event, emit) {
      final session = _session;
      return handler(event, _SessionEmitter(emit, () => session == _session));
    });
  }

  PostBloc({
    required PostRepository postRepository,
    GroupRepository? groupRepository,
  }) : _postRepository = postRepository,
       _groupRepository = groupRepository,
       super(PostInitialState()) {
    _on<LoadPostsEvent>(_onLoadPosts);
    _on<CreatePostEvent>(_onCreatePost);
    _on<CreatePostWithMediaEvent>(_onCreatePostWithMedia);
    _on<UpdatePostEvent>(_onUpdatePost);
    _on<UpdatePostWithImagesEvent>(_onUpdatePostWithImages);
    _on<LoadUserProfileEvent>(_onLoadUserProfile);
    _on<ReactToPostEvent>(_onReactToPost);
    _on<LoadAvailableReactionsEvent>(_onLoadAvailableReactions);
    _on<CommentOnPostEvent>(_onCommentOnPost);
    _on<LoadPopularPostsEvent>(_onLoadPopularPosts);
    _on<DeletePostEvent>(_onDeletePost);
    _on<PostDeletedExternallyEvent>(_onPostDeletedExternally);
    _on<FetchPostStatsEvent>(_onFetchPostStats);
    _on<FetchPostsByAuthor>(_onFetchPostsByAuthor);
    _on<ClearPostsEvent>(_onClearPosts);
    _on<InsertCreatedPostEvent>(_onInsertCreatedPost);
    _on<RefreshSinglePostEvent>(_onRefreshSinglePost);
    _on<SharePostToFeedEvent>(_onSharePostToFeed);
    _on<LoadCommunityPostsEvent>(_onLoadCommunityPosts);
    SessionCleanup.register(endSession);
  }

  Future<void> _onLoadPosts(
    LoadPostsEvent event,
    Emitter<PostState> emit,
  ) async {
    if (state is PostLoadedState) {
      final posts = (state as PostLoadedState).posts;

      if (posts.isNotEmpty) {}
    }

    // Prevent duplicate requests
    if (_isFetching && !event.reset) {
      return;
    }

    if (event.reset) {
      _resetRecentMerge();
      currentPage = 1;
      hasMore = true;
      _isFetching = false; // Reset fetching state on reset
    }

    // Don't load more if we've reached the end
    if (!hasMore && !event.reset) {
      return;
    }

    final generation = _recentLoadGeneration;
    _isFetching = true;

    // Show different loading states based on context
    if (event.showLoading) {
      // Explicit loading request - always show skeleton loading state

      emit(PostLoadingState());
    } else if (state is PostLoadedState && event.reset) {
      // We have posts and are refreshing without showing loading - show refreshing state

      emit(PostRefreshingState(posts: (state as PostLoadedState).posts));
    } else if (state is! PostLoadedState) {
      // Initial load - show loading state

      emit(PostLoadingState());
    }

    try {
      int pageSize = event.pageSize;
      int pageToLoad = event.page ?? currentPage;

      // For loading states, ensure minimum display time for better UX
      final startTime = DateTime.now();
      final hashtagToUse =
          (event.hashtag != null && event.hashtag!.trim().isNotEmpty)
              ? event.hashtag!.trim()
              : null;
      // A next page extends the list it was loaded into; only a reset starts
      // a list with a (possibly different) filter.
      if (event.reset) _recentHashtag = hashtagToUse;

      final paginatedResponse = await _postRepository.getPostsPaginated(
        pageToLoad,
        pageSize,
        hashtag: hashtagToUse,
      );

      if (generation != _recentLoadGeneration) return;

      // If response was very fast (likely cached) and we're showing loading, add small delay
      if (event.showLoading) {
        final elapsed = DateTime.now().difference(startTime);
        if (elapsed < const Duration(milliseconds: 500)) {
          await Future.delayed(
            Duration(milliseconds: 500 - elapsed.inMilliseconds),
          );
        }
      }

      if (generation != _recentLoadGeneration) return;
      final communityPage = await _groupRepository?.getRecentCommunityPosts(
        pageNumber: pageToLoad,
        pageSize: pageSize,
        hashtag: hashtagToUse,
        reset: event.reset,
      );

      if (generation != _recentLoadGeneration) return;
      final existing = state is PostLoadedState && !event.reset
          ? (state as PostLoadedState).posts
          : <Post>[];
      final merged = _mergeRecentPage(
        existing: existing,
        regular: paginatedResponse.items,
        community: communityPage?.posts ?? <Post>[],
        regularHasMore: paginatedResponse.hasNextPage,
      );
      hasMore = paginatedResponse.hasNextPage || (communityPage?.hasNextPage ?? false);
      emit(PostLoadedState(
        posts: event.reset ? _mergeRecentlyCreatedPosts(merged) : merged,
        paginationRevision: ++_recentPaginationRevision,
      ));

      // Only increment page if we're loading the next page (not a specific page)
      if (event.page == null && communityPage?.incomplete != true) {
        currentPage++;
      }
    } catch (e) {
      if (generation != _recentLoadGeneration) return;
      if (e is NetworkException && e.cause is DioException) {
        // Handle network-specific errors
        final dioError = e.cause as DioException;
        final errorInfo = NetworkErrorAnalyzer.analyzeError(dioError);

        // Get cached posts if available
        final cachedPosts =
            state is PostLoadedState
                ? (state as PostLoadedState).posts
                : <Post>[];

        emit(
          PostNetworkErrorState(errorInfo: errorInfo, cachedPosts: cachedPosts),
        );
      } else {
        // Handle other errors with generic error state
        emit(PostErrorState(message: e.toString()));
      }
    } finally {
      if (generation == _recentLoadGeneration) _isFetching = false;
    }
  }

  Future<void> _onLoadPopularPosts(
    LoadPopularPostsEvent event,
    Emitter<PostState> emit,
  ) async {
    // Prevent duplicate requests
    if (_isFetching && !event.reset) return;

    if (event.reset) {
      _popularLoadGeneration++;
      currentPage = 1;
      hasMore = true;
      _isFetching = false; // Reset fetching state on reset
    }

    // Don't load more if we've reached the end
    if (!hasMore && !event.reset) return;

    final hashtagToUse =
        (event.hashtag != null && event.hashtag!.trim().isNotEmpty)
            ? event.hashtag!.trim()
            : null;

    final generation = _popularLoadGeneration;
    _isFetching = true;

    if (state is! PostLoadedState || event.showLoading) {
      emit(PostLoadingState());
    }

    try {
      int pageToLoad = currentPage;

      final paginatedResponse = await _postRepository.getPopularPostsPaginated(
        pageToLoad,
        _pageSize,
        hashtag: hashtagToUse,
      );

      if (generation != _popularLoadGeneration) return;

      final blockedFiltered = paginatedResponse.items;
      final filteredPosts =
          blockedFiltered
              .where((p) => !_isGroupPost(p) && !_isSuccessfullyDeleted(p))
              .toList();
      final sortedPosts = PostRepository.sortPopularPosts(filteredPosts);

      hasMore = paginatedResponse.hasNextPage;

      if (state is PostLoadedState && !event.reset) {
        final currentPosts = (state as PostLoadedState).posts;
        final newPosts = _deduplicatePosts(currentPosts, sortedPosts);
        // The next page goes after the posts already shown, in the order it
        // came. Sorting everything again by view count would slide posts of
        // the new page in above the ones being looked at, and the list would
        // seem to jump back up.
        emit(PostLoadedState(posts: [...currentPosts, ...newPosts]));
      } else {
        emit(PostLoadedState(posts: sortedPosts));
      }

      currentPage++;
    } catch (e) {
      if (generation != _popularLoadGeneration) return;
      if (e is NetworkException && e.cause is DioException) {
        // Handle network-specific errors
        final dioError = e.cause as DioException;
        final errorInfo = NetworkErrorAnalyzer.analyzeError(dioError);

        // Get cached posts if available
        final cachedPosts =
            state is PostLoadedState
                ? (state as PostLoadedState).posts
                : <Post>[];

        emit(
          PostNetworkErrorState(errorInfo: errorInfo, cachedPosts: cachedPosts),
        );
      } else {
        // Handle other errors with generic error state
        emit(PostErrorState(message: e.toString()));
      }
    } finally {
      if (generation == _popularLoadGeneration) _isFetching = false;
    }
  }

  void _rememberRecentlyCreatedPost(Post post) {
    if (post.id.trim().isEmpty) return;
    if (_isGroupPost(post)) return;
    _pruneRecentlyCreatedPosts();
    _recentlyCreatedPosts[post.id] = _RecentlyCreatedPost(
      post: post,
      insertedAt: DateTime.now(),
    );
  }

  /// Keeps a just-created post's remembered copy in step with an edit, so a
  /// reload does not merge the pre-edit text back in.
  void _refreshRecentlyCreatedPost(Post post) {
    final entry = _recentlyCreatedPosts[post.id];
    if (entry == null) return;
    // The edit response has no real author level (it parses as 6); keep the
    // one applied on insert, where 0 restores "no level" for a minor.
    _recentlyCreatedPosts[post.id] = _RecentlyCreatedPost(
      post: post.copyWith(
        author: post.author.withUserLevel(entry.post.author.userLevel ?? 0),
      ),
      insertedAt: entry.insertedAt,
    );
  }

  List<Post> _mergeRecentlyCreatedPosts(List<Post> posts) {
    _pruneRecentlyCreatedPosts();
    if (_recentlyCreatedPosts.isEmpty) return posts;

    final existingIds = posts.map((post) => post.id).toSet();
    final recentPosts =
        _recentlyCreatedPosts.values
            .map((entry) => entry.post)
            .where((post) => !existingIds.contains(post.id))
            .where(_matchesRecentHashtag)
            .toList()
          ..sort(PostRepository.compareRecentPosts);

    if (recentPosts.isEmpty) return posts;
    return PostRepository.sortRecentPosts(<Post>[...recentPosts, ...posts]);
  }

  /// Whether [post] belongs in the Recent list under [_recentHashtag], judged
  /// the way the reload would: post-service's rule for regular posts, the
  /// community rule for group posts. A hashtag post-service rejects (it
  /// answers 400) matches nothing.
  bool _matchesRecentHashtag(Post post) {
    final hashtag = _recentHashtag;
    if (hashtag == null) return true;
    final needle = HashtagUtils.normalize(hashtag);
    if (needle == null) return false;
    return _isGroupPost(post)
        ? HashtagUtils.matchesCommunityFilter(
          tags: post.tags,
          content: post.content,
          tag: needle.substring(1),
        )
        : HashtagUtils.matchesServerFilter(
          tags: post.tags,
          content: post.content,
          needle: needle,
        );
  }

  void _pruneRecentlyCreatedPosts() {
    final now = DateTime.now();
    _recentlyCreatedPosts.removeWhere(
      (_, entry) =>
          now.difference(entry.insertedAt) > _recentlyCreatedPostRetention,
    );
  }

  Future<void> _onCreatePost(
    CreatePostEvent event,
    Emitter<PostState> emit,
  ) async {
    try {
      emit(PostSubmittingState());

      final session = _session;
      final newPost = await _postRepository.createPost(
        title: event.title,
        content: event.content,
        tags: event.tags,
        privacy: event.privacy.value,
        imageUrls: event.imageUrls,
      );
      // The account that created it has left: keep nothing of it.
      if (session != _session) return;
      _rememberRecentlyCreatedPost(newPost);

      // Immediately add the new post to the UI state (optimistic update)
      if (state is PostLoadedState) {
        final currentPosts = (state as PostLoadedState).posts;

        // Check if post already exists to avoid duplicates
        final postExists = currentPosts.any((post) => post.id == newPost.id);
        if (!postExists) {
          final updatedPosts = [newPost, ...currentPosts];
          emit(PostLoadedState(posts: updatedPosts));
        }
      } else {
        // If no current posts loaded, create new state with the single post
        emit(PostLoadedState(posts: [newPost]));
      }

      // Short delay then emit submitted state for navigation
      await Future.delayed(const Duration(milliseconds: 200));

      emit(PostSubmittedState(post: newPost));
    } catch (e) {
      emit(PostErrorState(message: e.toString().replaceAll('Exception: ', '')));
    }
  }

  Future<void> _onLoadAvailableReactions(
    LoadAvailableReactionsEvent event,
    Emitter<PostState> emit,
  ) async {
    // This event is handled by ReactionBloc, so PostBloc doesn't need to do anything here.
  }

  Future<void> _onReactToPost(
    ReactToPostEvent event,
    Emitter<PostState> emit,
  ) async {
    if (state is PostLoadedState) {
      final posts = (state as PostLoadedState).posts;
      final postIndex = posts.indexWhere((p) => p.id == event.postId);

      if (postIndex != -1) {
        final originalPost = posts[postIndex];

        // Optimistically update the post
        final updatedPost = originalPost.copyWith(
          totalPostReactions:
              originalPost.totalPostReactions + 1, // Increment total reactions
          // Note: This is a simplified optimistic update.
          // A real implementation would need to know if the user is changing their reaction or reacting for the first time.
          // For now, we just increment the specific reaction.
          like:
              event.reactionType == 'like'
                  ? originalPost.like + 1
                  : originalPost.like,
          love:
              event.reactionType == 'love'
                  ? originalPost.love + 1
                  : originalPost.love,
          funny:
              event.reactionType == 'funny'
                  ? originalPost.funny + 1
                  : originalPost.funny,
          sad:
              event.reactionType == 'sad'
                  ? originalPost.sad + 1
                  : originalPost.sad,
        );

        final updatedPosts = List<Post>.from(posts);
        updatedPosts[postIndex] = updatedPost;

        emit(PostLoadedState(posts: updatedPosts));

        try {
          // Perform the actual API call
          await _postRepository.reactToPost(event.postId, event.reactionType);
          // Optional: you could refresh the single post from the server here to get the absolute latest state,
          // but for reactions, the optimistic update is usually sufficient.
        } catch (e) {
          // If the API call fails, revert the change in the UI

          final revertedPosts = List<Post>.from(posts);
          revertedPosts[postIndex] = originalPost; // Put the original post back
          emit(PostLoadedState(posts: revertedPosts));
        }
      }
    }
  }

  Future<void> _onDeletePost(
    DeletePostEvent event,
    Emitter<PostState> emit,
  ) async {
    final postsBeforeDelete =
        state is PostLoadedState
            ? List<Post>.from((state as PostLoadedState).posts)
            : const <Post>[];
    try {
      await _postRepository.deletePost(event.postId);

      final currentPosts =
          state is PostLoadedState
              ? (state as PostLoadedState).posts
              : postsBeforeDelete;
      _applyPostDeleted(event.postId, currentPosts, emit);
    } catch (e) {
      final message = e.toString().replaceAll('Exception: ', '');
      final currentPosts =
          state is PostLoadedState
              ? (state as PostLoadedState).posts
              : postsBeforeDelete;
      emit(
        PostDeleteErrorState(
          postId: event.postId,
          message: message,
          posts: currentPosts,
        ),
      );
    }
  }

  /// Bookkeeping for a post that is gone on the server: keep it out of later
  /// pages, forget it as a just-created post, and drop it from the visible
  /// list.
  void _applyPostDeleted(
    String postId,
    List<Post> currentPosts,
    Emitter<PostState> emit,
  ) {
    _successfullyDeletedPostIds.add(postId);
    _recentlyCreatedPosts.remove(postId);
    emit(
      PostDeletedState(
        deletedPostId: postId,
        updatedPosts: currentPosts.where((post) => post.id != postId).toList(),
      ),
    );
  }

  void _onPostDeletedExternally(
    PostDeletedExternallyEvent event,
    Emitter<PostState> emit,
  ) {
    final current = state;
    if (current is PostLoadedState) {
      _applyPostDeleted(event.postId, current.posts, emit);
      return;
    }
    _successfullyDeletedPostIds.add(event.postId);
    _recentlyCreatedPosts.remove(event.postId);
    // The network error state still shows its cached posts.
    if (current is PostNetworkErrorState) {
      emit(PostNetworkErrorState(
        errorInfo: current.errorInfo,
        cachedPosts:
            current.cachedPosts
                .where((post) => post.id != event.postId)
                .toList(),
      ));
    }
    // Other states have no list to edit here; the next load replaces whatever
    // Home still shows with a filtered one.
  }

  bool _isSuccessfullyDeleted(Post post) =>
      _successfullyDeletedPostIds.contains(post.id);

  Future<void> _onCommentOnPost(
    CommentOnPostEvent event,
    Emitter<PostState> emit,
  ) async {
    // This event is handled by CommentBloc, so PostBloc doesn't need to do anything here.
  }

  Future<void> _onFetchPostStats(
    FetchPostStatsEvent event,
    Emitter<PostState> emit,
  ) async {
    emit(PostLoadingState());
    try {
      final stats = await _postRepository.getPostStats(event.userId);

      emit(
        PostStatsLoadedState(
          total: stats.total,
          publicCount: stats.publicCount,
          privateCount: stats.privateCount,
        ),
      );
    } catch (e) {
      emit(PostErrorState(message: e.toString()));
    }
  }

  Future<void> _onFetchPostsByAuthor(
    FetchPostsByAuthor event,
    Emitter<PostState> emit,
  ) async {
    // DEPRECATED: This event should NEVER be used
    // UserPostPage now uses local state management with direct API calls
    // Global PostBloc state must remain untouched for HomePage

    // Do absolutely nothing - let UserPostPage handle its own state
    return;
  }

  Future<void> _onInsertCreatedPost(
    InsertCreatedPostEvent event,
    Emitter<PostState> emit,
  ) async {
    try {
      final createdPost = event.post.withAuthorUserLevel(
        event.authorUserLevel,
      );
      if (_isSuccessfullyDeleted(createdPost)) return;
      _rememberRecentlyCreatedPost(createdPost);
      if (!_matchesRecentHashtag(createdPost)) return;

      final currentPosts = switch (state) {
        PostLoadedState s => s.posts,
        PostRefreshingState s => s.posts,
        PostNetworkErrorState s => s.cachedPosts,
        PostRetryingState s => s.cachedPosts,
        _ => <Post>[],
      };

      final availableReactions =
          state is PostLoadedState
              ? (state as PostLoadedState).availableReactions
              : null;

      final updatedPosts = <Post>[
        createdPost,
        ...currentPosts.where((post) => post.id != createdPost.id),
      ];

      emit(
        PostLoadedState(
          posts: updatedPosts,
          availableReactions: availableReactions,
        ),
      );
    } catch (e) {
      // If insertion fails, do not disrupt the feed.
    }
  }

  Future<void> _onCreatePostWithMedia(
    CreatePostWithMediaEvent event,
    Emitter<PostState> emit,
  ) async {
    try {
      emit(PostSubmittingState());

      final newPost = await _postRepository.createPostWithImages(
        title: event.title,
        content: event.content,
        tags: event.tags,
        privacy: event.privacy.value,
        imageFiles: event.imageFiles,
        videoFile: event.videoFile,
        mentionedUserIds: event.mentionedUserIds,
      );

      // Immediately add the new post to the UI state (optimistic update)
      if (state is PostLoadedState) {
        final currentPosts = (state as PostLoadedState).posts;

        // Check if post already exists to avoid duplicates
        final postExists = currentPosts.any((post) => post.id == newPost.id);
        if (!postExists) {
          final updatedPosts = [newPost, ...currentPosts];
          emit(PostLoadedState(posts: updatedPosts));
        }
      } else {
        // If no current posts loaded, create new state with the single post
        emit(PostLoadedState(posts: [newPost]));
      }

      // Short delay then emit submitted state for navigation
      await Future.delayed(const Duration(milliseconds: 200));

      emit(PostSubmittedState(post: newPost));
    } catch (e) {
      emit(PostErrorState(message: e.toString().replaceAll('Exception: ', '')));
    }
  }

  Future<void> _onLoadUserProfile(
    LoadUserProfileEvent event,
    Emitter<PostState> emit,
  ) async {
    try {
      emit(PostUserProfileLoadingState());

      final profileData = await _postRepository.getUserProfileData();

      emit(
        PostUserProfileLoadedState(
          profilePicture: profileData['profilePicture']!,
          fullName: profileData['fullName']!,
        ),
      );
    } catch (e) {
      emit(
        PostUserProfileErrorState(
          message: e.toString().replaceAll('Exception: ', ''),
        ),
      );
    }
  }

  Future<void> _onUpdatePost(
    UpdatePostEvent event,
    Emitter<PostState> emit,
  ) async {
    // Capture current posts list before any state changes
    final previousPosts =
        state is PostLoadedState ? (state as PostLoadedState).posts : <Post>[];

    try {
      // We don't need to find the original post in state - just proceed with the update
      // The EditPostPage already has the post data
      emit(
        PostUpdatingState(
          originalPost: Post(
            id: event.postId,
            title: event.title,
            content: event.content,
            publishedAt: DateTime.now(),
            totalPostReactions: 0,
            like: 0,
            love: 0,
            funny: 0,
            sad: 0,
            commentsCount: 0,
            tags: event.tags ?? [],
            images: event.imageUrls ?? [],
            privacy: event.privacy ?? PostPrivacy.public,
            createdAt: DateTime.now(),
            author: Author(
              id: '',
              firstName: '',
              lastName: '',
              email: '',
              profile: Profile(
                id: '',
                userName: '',
                profilePic: '',
                aboutMe: '',
                gender: '',
                birthdate: DateTime.fromMillisecondsSinceEpoch(0),
              ),
              educationalBackground: const [],
              contactInformation: const [],
              workplace: const [],
            ),
          ),
        ),
      );

      final updatedPost = await _postRepository.updatePost(
        event.postId,
        title: event.title,
        content: event.content,
        tags: event.tags,
        privacy: event.privacy?.value,
        imageUrls: event.imageUrls,
        mentionedUserIds: event.mentionedUserIds,
      );

      _refreshRecentlyCreatedPost(updatedPost);

      // Update the in-memory posts list first, then emit states
      List<Post>? updatedPosts;
      if (previousPosts.isNotEmpty) {
        final postIndex = previousPosts.indexWhere(
          (p) => p.id == updatedPost.id,
        );
        if (postIndex != -1) {
          updatedPosts = List<Post>.from(previousPosts);
          updatedPosts[postIndex] = updatedPost;
        }
      }

      // Emit the updated state for the EditPostPage
      emit(PostUpdatedState(updatedPost: updatedPost));

      // Then restore the posts list with the updated post
      if (updatedPosts != null) {
        emit(PostLoadedState(posts: updatedPosts));
      }
    } catch (e) {
      emit(
        PostUpdateErrorState(
          message: e.toString(),
          originalPost: Post(
            id: event.postId,
            title: event.title,
            content: event.content,
            publishedAt: DateTime.now(),
            totalPostReactions: 0,
            like: 0,
            love: 0,
            funny: 0,
            sad: 0,
            commentsCount: 0,
            tags: event.tags ?? [],
            images: event.imageUrls ?? [],
            privacy: event.privacy ?? PostPrivacy.public,
            createdAt: DateTime.now(),
            author: Author(
              id: '',
              firstName: '',
              lastName: '',
              email: '',
              profile: Profile(
                id: '',
                userName: '',
                profilePic: '',
                aboutMe: '',
                gender: '',
                birthdate: DateTime.fromMillisecondsSinceEpoch(0),
              ),
              educationalBackground: const [],
              contactInformation: const [],
              workplace: const [],
            ),
          ),
        ),
      );
    }
  }

  Future<void> _onUpdatePostWithImages(
    UpdatePostWithImagesEvent event,
    Emitter<PostState> emit,
  ) async {
    // Capture current posts list before any state changes
    final previousPosts =
        state is PostLoadedState ? (state as PostLoadedState).posts : <Post>[];

    try {
      emit(
        PostUpdatingState(
          originalPost: Post(
            id: event.postId,
            title: event.title,
            content: event.content,
            publishedAt: DateTime.now(),
            totalPostReactions: 0,
            like: 0,
            love: 0,
            funny: 0,
            sad: 0,
            commentsCount: 0,
            tags: event.tags ?? [],
            images: const [],
            privacy: event.privacy ?? PostPrivacy.public,
            createdAt: DateTime.now(),
            author: Author(
              id: '',
              firstName: '',
              lastName: '',
              email: '',
              profile: Profile(
                id: '',
                userName: '',
                profilePic: '',
                aboutMe: '',
                gender: '',
                birthdate: DateTime.fromMillisecondsSinceEpoch(0),
              ),
              educationalBackground: const [],
              contactInformation: const [],
              workplace: const [],
            ),
          ),
        ),
      );

      // Upload new images if provided
      List<String>? imageUrls;
      if (event.imageFiles != null && event.imageFiles!.isNotEmpty) {
        final imagePickerRepository = ImagePickerRepository();
        final uploadFutures =
            event.imageFiles!
                .map(
                  (imageFile) =>
                      imagePickerRepository.uploadImage('user', imageFile),
                )
                .toList();

        imageUrls = await Future.wait(uploadFutures);
      }

      final updatedPost = await _postRepository.updatePost(
        event.postId,
        title: event.title,
        content: event.content,
        tags: event.tags,
        privacy: event.privacy?.value,
        imageUrls: imageUrls,
      );

      _refreshRecentlyCreatedPost(updatedPost);

      // Update the in-memory posts list first, then emit states
      List<Post>? updatedPosts;
      if (previousPosts.isNotEmpty) {
        final postIndex = previousPosts.indexWhere(
          (p) => p.id == updatedPost.id,
        );
        if (postIndex != -1) {
          updatedPosts = List<Post>.from(previousPosts);
          updatedPosts[postIndex] = updatedPost;
        }
      }

      // Emit the updated state for the EditPostPage
      emit(PostUpdatedState(updatedPost: updatedPost));

      // Then restore the posts list with the updated post
      if (updatedPosts != null) {
        emit(PostLoadedState(posts: updatedPosts));
      }
    } catch (e) {
      emit(
        PostUpdateErrorState(
          message: e.toString(),
          originalPost: Post(
            id: event.postId,
            title: event.title,
            content: event.content,
            publishedAt: DateTime.now(),
            totalPostReactions: 0,
            like: 0,
            love: 0,
            funny: 0,
            sad: 0,
            commentsCount: 0,
            tags: event.tags ?? [],
            images: const [],
            privacy: event.privacy ?? PostPrivacy.public,
            createdAt: DateTime.now(),
            author: Author(
              id: '',
              firstName: '',
              lastName: '',
              email: '',
              profile: Profile(
                id: '',
                userName: '',
                profilePic: '',
                aboutMe: '',
                gender: '',
                birthdate: DateTime.fromMillisecondsSinceEpoch(0),
              ),
              educationalBackground: const [],
              contactInformation: const [],
              workplace: const [],
            ),
          ),
        ),
      );
    }
  }

  Future<void> _onSharePostToFeed(
    SharePostToFeedEvent event,
    Emitter<PostState> emit,
  ) async {
    // Capture current posts before state changes
    final previousPosts =
        state is PostLoadedState ? (state as PostLoadedState).posts : <Post>[];

    try {
      emit(PostSharingState());

      final newSharedPost = (await _postRepository.sharePost(
        sharedPostId: event.postId,
        title: event.title,
        content: event.content,
        mentionedUserIds: event.mentionedUserIds,
      )).withAuthorUserLevel(event.authorUserLevel);

      // Optimistically increment shareCount on the original post
      final updatedPosts =
          previousPosts.map((post) {
            if (post.id == event.postId) {
              return post.copyWith(shareCount: post.shareCount + 1);
            }
            return post;
          }).toList();

      // Insert the new shared post at the top of the feed
      final postsWithShared = [newSharedPost, ...updatedPosts];

      emit(PostSharedState(sharedPost: newSharedPost, postId: event.postId));

      // Restore the feed with the new shared post included
      emit(PostLoadedState(posts: postsWithShared));
    } catch (e) {
      emit(
        PostShareErrorState(
          message: e.toString().replaceAll('Exception: ', ''),
          postId: event.postId,
        ),
      );

      // Restore previous posts list so the feed isn't lost
      if (previousPosts.isNotEmpty) {
        emit(PostLoadedState(posts: previousPosts));
      }
    }
  }

  Future<void> _onClearPosts(
    ClearPostsEvent event,
    Emitter<PostState> emit,
  ) async {
    // Reset pagination and state
    resetPagination();
    emit(PostInitialState());
  }

  Future<void> _onRefreshSinglePost(
    RefreshSinglePostEvent event,
    Emitter<PostState> emit,
  ) async {
    try {
      // Only refresh if we have a loaded state
      if (state is! PostLoadedState) {
        return;
      }

      final currentPosts = (state as PostLoadedState).posts;
      final postIndex = currentPosts.indexWhere((p) => p.id == event.postId);

      // If post not found in current list, ignore
      if (postIndex == -1) {
        return;
      }

      // Fetch the updated post from the repository
      final updatedPost = await _postRepository.getPostById(event.postId);

      // Create a new list with the updated post
      final updatedPosts = List<Post>.from(currentPosts);
      updatedPosts[postIndex] = updatedPost;

      // Emit the updated state
      emit(PostLoadedState(posts: updatedPosts));
    } catch (e) {
      // Silently fail - the post will be refreshed on next full reload
    }
  }

  Future<void> _onLoadCommunityPosts(
    LoadCommunityPostsEvent event,
    Emitter<PostState> emit,
  ) async {
    if (_isFetching && !event.reset) return;

    if (event.reset) {
      currentPage = 1;
      hasMore = true;
      _communityLoadGeneration++;
      _communityResetGeneration++;
      _communityStash.clear();
      _communityStashReplaces = false;
    }

    if (!hasMore) return;

    final generation = _communityLoadGeneration;
    final resetGeneration = _communityResetGeneration;
    _isFetching = true;

    try {
      if (event.showLoading && event.reset) {
        emit(PostLoadingState());
      }

      final result = await _communityRepository.getMyCommunityPosts(
        pageSize: _communityPageSize,
        reset: event.reset,
      );
      if (generation != _communityLoadGeneration) {
        if (resetGeneration == _communityResetGeneration) {
          _communityStash.addAll(result.posts);
          _communityStashReplaces = _communityStashReplaces || event.reset;
        }
        return;
      }

      final fetched = [..._communityStash, ...result.posts];
      final replaces = event.reset || _communityStashReplaces;
      _communityStash.clear();
      _communityStashReplaces = false;

      final existingPosts =
          (state is PostLoadedState && !replaces)
              ? (state as PostLoadedState).posts
              : <Post>[];

      _isFetching = false;

      if (fetched.isEmpty) {
        // Nothing came back: stop paging so scrolling cannot fire load after
        // load. Pull-to-refresh starts over.
        hasMore = false;
        if (existingPosts.isEmpty && result.incomplete) {
          emit(const PostErrorState(message: 'Unable to load community posts'));
        } else {
          emit(PostLoadedState(posts: existingPosts));
        }
        return;
      }

      final seen = <String>{};
      final uniquePosts =
          fetched
              .where((p) => !_isSuccessfullyDeleted(p) && seen.add(p.id))
              .toList();

      final merged = [
        ...existingPosts,
        ..._deduplicatePosts(existingPosts, uniquePosts),
      ];

      hasMore = result.posts.isNotEmpty && result.hasNextPage;
      currentPage++;

      emit(PostLoadedState(posts: PostRepository.sortRecentPosts(merged)));
    } catch (e) {
      if (generation != _communityLoadGeneration) {
        // A refresh dropped by resetPagination() that threw: the repository
        // already swapped in a new feed, so the list on screen is out of date.
        // Nothing to stash; the next load must replace it, not append to it.
        if (event.reset && resetGeneration == _communityResetGeneration) {
          _communityStashReplaces = true;
        }
        return;
      }
      _isFetching = false;
      if (e is DioException) {
        final errorInfo = NetworkErrorAnalyzer.analyzeError(e);
        final cached =
            state is PostLoadedState
                ? (state as PostLoadedState).posts
                : <Post>[];
        emit(PostNetworkErrorState(errorInfo: errorInfo, cachedPosts: cached));
      } else {
        emit(PostErrorState(message: e.toString()));
      }
    }
  }
}

class _RecentlyCreatedPost {
  final Post post;
  final DateTime insertedAt;

  const _RecentlyCreatedPost({
    required this.post,
    required this.insertedAt,
  });
}

/// An [Emitter] that stops emitting once [_sameSession] turns false.
class _SessionEmitter implements Emitter<PostState> {
  _SessionEmitter(this._inner, this._sameSession);

  final Emitter<PostState> _inner;
  final bool Function() _sameSession;

  @override
  void call(PostState state) {
    if (_sameSession()) _inner(state);
  }

  @override
  bool get isDone => _inner.isDone;

  @override
  Future<void> forEach<T>(
    Stream<T> stream, {
    required PostState Function(T data) onData,
    PostState Function(Object error, StackTrace stackTrace)? onError,
  }) => _inner.forEach<T>(stream, onData: onData, onError: onError);

  @override
  Future<void> onEach<T>(
    Stream<T> stream, {
    required void Function(T data) onData,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) => _inner.onEach<T>(stream, onData: onData, onError: onError);
}
