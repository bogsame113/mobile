import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/api/paged_fetch.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/shared/widgets/skeleton/skeleton_post_card.dart';
import '../../../core/constants/colors.dart';
import '../../../core/services/connection_request_stream_service.dart';
import '../../post/bloc/post_bloc.dart';

import '../../post/bloc/post_state.dart';
import '../../post/models/post_model.dart';
import '../../post/widgets/post_card.dart';
import '../../post/widgets/user_posts_empty_state.dart';
import '../../post/repositories/post_repository.dart';
import '../../profile/repositories/profile_repository.dart';
import '../../reaction/bloc/reaction_bloc.dart';
import '../../reaction/bloc/reaction_event.dart' as reaction_events;
import 'dart:async';
import 'dart:convert';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';

class UserPostPage extends StatefulWidget {
  final String userId;

  /// Called with the author's level once it is seen on one of their posts, so
  /// a profile can show it (the profile response does not carry it).
  final ValueChanged<int>? onAuthorLevel;

  const UserPostPage({super.key, required this.userId, this.onAuthorLevel});

  @override
  State<UserPostPage> createState() => _UserPostPageState();
}

class _UserPostPageState extends State<UserPostPage>
    with AutomaticKeepAliveClientMixin {
  final ProfileRepository _profileRepository = ProfileRepository();
  late final ConnectionRequestStreamService _connectionStreamService;
  bool _isVerified = false;
  int _connectionRequestCount = 0;
  StreamSubscription<int>? _countStreamSubscription;
  late ScrollController _scrollController;
  bool _hasLoadedPostsOnce = false;

  // Local state for author-specific posts (separate from global PostBloc)
  List<Post> _authorPosts = [];
  bool _isLoadingAuthorPosts = false;
  Timer? _refreshTimer; // Timer for delayed refresh operations

  // Keeps the tab alive when the user switches profile tabs. The cards in it
  // no longer do, and the tab must not load its posts again.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _connectionStreamService = GetIt.instance<ConnectionRequestStreamService>();
    _loadUserProfile();

    // Load author-specific posts using local state management
    _loadAuthorPosts();

    _startConnectionRequestStream();
    _scrollController = ScrollController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ReactionBloc>().add(
        const reaction_events.LoadAvailableReactionsEvent(),
      );
    });
  }

  void _reportAuthorLevel(List<Post> posts) {
    final callback = widget.onAuthorLevel;
    if (callback == null) return;
    final userId = widget.userId.trim().toLowerCase();
    for (final post in posts) {
      if (post.author.id.trim().toLowerCase() != userId) continue;
      final level = post.author.userLevel;
      if (level != null && level > 0) {
        callback(level);
        return;
      }
    }
  }

  Future<void> _loadAuthorPosts() async {
    if (_isLoadingAuthorPosts || !mounted) return;

    if (mounted) {
      setState(() {
        _isLoadingAuthorPosts = true;
      });
    }

    try {
      final postRepository = PostRepository();
      const pageSize = 20;
      // Every page of the user's posts is read (this list is not paged on
      // screen), so the number of pages is bounded: the latest 500 posts, and
      // nothing more is asked once the screen is gone.
      const maxPagesToFetch = 25;
      final allPosts = <Post>[];
      final seenPostIds = <String>{};

      await fetchAllPages<Post>(
        maxPages: maxPagesToFetch,
        maxItems: maxPagesToFetch * pageSize,
        shouldContinue: () => mounted,
        loadPage: (page) async {
          final paginatedResponse = await postRepository
              .getPostsByAuthorPaginated(
                widget.userId,
                page: page,
                pageSize: pageSize,
              );

          _reportAuthorLevel(paginatedResponse.items);

          final newPosts = <Post>[];
          for (final post in paginatedResponse.items) {
            final trimmedId = post.id.trim();
            final dedupeKey =
                trimmedId.isNotEmpty
                    ? trimmedId
                    : '${post.author.id}_${post.publishedAt.toIso8601String()}_${post.content.hashCode}';
            if (seenPostIds.add(dedupeKey)) {
              newPosts.add(post);
            }
          }
          allPosts.addAll(newPosts);

          final hasNextByFlag = paginatedResponse.hasNextPage;
          final hasNextByTotalPages = page < paginatedResponse.totalPages;
          final hasNextByCountHint =
              paginatedResponse.totalCount > 0 &&
              allPosts.length < paginatedResponse.totalCount &&
              paginatedResponse.items.isNotEmpty;

          return PageData<Post>(
            items: newPosts,
            hasNext:
                paginatedResponse.items.isNotEmpty &&
                (hasNextByFlag || hasNextByTotalPages || hasNextByCountHint),
          );
        },
      );

      allPosts.sort((a, b) => b.publishedAt.compareTo(a.publishedAt));

      if (mounted) {
        setState(() {
          _authorPosts = allPosts;
          _hasLoadedPostsOnce = true;
        });
      }
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingAuthorPosts = false;
        });
      }
    }
  }

  Future<void> _onRefresh() async {
    // Pull to refresh reloads this user's posts
    await _loadAuthorPosts();
    await Future.delayed(const Duration(milliseconds: 500));
  }

  Future<void> _loadUserProfile() async {
    try {
      final userProfile = await _profileRepository.getFullProfile();
      if (userProfile != null) {
        if (mounted) {
          setState(() {
            _isVerified = userProfile.isVerified;
          });
          Provider.of<UserProvider>(
            context,
            listen: false,
          ).setUser(userProfile);
        }
      }
    } catch (e) {
      // Error loading user profile
    }
  }

  Future<void> _startConnectionRequestStream() async {
    // Start the singleton stream service (idempotent - safe to call multiple times)
    await _connectionStreamService.startStream();

    // Listen to count updates from the service
    _countStreamSubscription = _connectionStreamService.countStream.listen(
      (count) {
        if (mounted && count != _connectionRequestCount) {
          setState(() {
            _connectionRequestCount = count;
          });
        }
      },
      onError: (error) {
        // Ignore errors - post operation can recover on retry
      },
    );

    // Set initial count if available
    if (mounted) {
      setState(() {
        _connectionRequestCount = _connectionStreamService.currentCount;
      });
    }
  }

  @override
  void dispose() {
    _countStreamSubscription?.cancel();
    _scrollController.dispose();
    _refreshTimer?.cancel(); // Cancel any pending refresh operations
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      backgroundColor: AppColors.getSurface(context),
      body: Column(children: [Expanded(child: _buildPostsList())]),
    );
  }

  Widget _buildPostsList() {
    return BlocListener<PostBloc, PostState>(
      listener: (context, state) {
        // Listen for post updates and deletions and refresh the author's posts
        if (state is PostUpdatedState) {
          // When a post is updated, refresh this user's posts
          _refreshTimer?.cancel(); // Cancel any pending refresh
          _refreshTimer = Timer(const Duration(milliseconds: 200), () {
            if (mounted) {
              _loadAuthorPosts();
            }
          });
        } else if (state is PostDeletedState) {
          // CRITICAL: Optimistically remove the deleted post from local state IMMEDIATELY
          // This ensures instant UI update, just like HomePage does
          if (mounted) {
            setState(() {
              _authorPosts.removeWhere(
                (post) => post.id == state.deletedPostId,
              );
            });
          }

        }
      },
      child: Builder(
        builder: (context) {
          final feedVideoItems = _collectVideoFeedItems(_authorPosts);
          // Use local state instead of global PostBloc state
          if (_isLoadingAuthorPosts && !_hasLoadedPostsOnce) {
            return _buildSkeletonLoading();
          } else if (_authorPosts.isEmpty && _hasLoadedPostsOnce) {
            return _buildEmptyState();
          } else {
            return RefreshIndicator(
              onRefresh: _onRefresh,
              child: ListView.builder(
                padding: const EdgeInsets.only(top: 8),
                physics:
                    const NeverScrollableScrollPhysics(), // Let parent handle scrolling
                // No shrinkWrap: it made the list build every post of the user
                // at once. The parent (the profile's NestedScrollView) drives
                // this list through its own scroll position, and a lazy list
                // gives it the same viewport.
                itemCount: _getItemCount(_authorPosts),
                itemBuilder: (context, index) {
                  return _buildListItem(
                    context,
                    _authorPosts,
                    index,
                    feedVideoItems,
                  );
                },
              ),
            );
          }
        },
      ),
    );
  }

  Widget _buildSkeletonLoading() {
    return ListView.builder(
      padding: const EdgeInsets.only(top: 8),
      physics:
          const NeverScrollableScrollPhysics(), // Let parent handle scrolling
      shrinkWrap: true, // Important for nested scrolling
      itemCount: 5,
      itemBuilder: (context, index) => const SkeletonPostCard(),
    );
  }

  List<VideoFeedItem> _collectVideoFeedItems(List<Post> posts) {
    final feedItems = <VideoFeedItem>[];
    final seen = <String>{};

    for (final post in posts) {
      final authorId = post.author.id.trim();
      final authorFullName = post.author.fullName.trim();
      final authorProfilePicFileId = post.author.profile.profilePic.trim();

      for (final mediaEntry in post.images) {
        final videoId = _extractVideoFileId(mediaEntry);
        if (videoId == null) continue;
        if (!seen.add(videoId)) continue;

        feedItems.add(
          VideoFeedItem(
            fileId: videoId,
            postId: post.id.trim().isEmpty ? null : post.id.trim(),
            authorId: authorId.isEmpty ? null : authorId,
            authorFullName: authorFullName.isEmpty ? null : authorFullName,
            authorNickname: post.author.profile.userName,
            authorUseNickname: post.author.profile.useNickname,
            authorProfilePicFileId:
                authorProfilePicFileId.isEmpty ? null : authorProfilePicFileId,
            authorUserLevel: post.author.userLevel,
            postContent:
                post.content.trim().isEmpty ? null : post.content.trim(),
            commentCount: post.commentsCount,
            shareCount: post.shareCount,
            viewCount: post.viewCount,
          ),
        );
      }
    }

    return feedItems;
  }

  String? _extractVideoFileId(String mediaEntry) {
    final trimmed = mediaEntry.trim();
    if (trimmed.isEmpty) return null;

    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final mediaType =
            (decoded['type'] ??
                    decoded['content_type'] ??
                    decoded['contentType'] ??
                    decoded['media_type'] ??
                    decoded['mediaType'] ??
                    decoded['mime_type'] ??
                    decoded['mimeType'])
                ?.toString()
                .toLowerCase();
        final mediaId =
            (decoded['id'] ?? decoded['fileId'] ?? decoded['file_id'])
                ?.toString()
                .trim();
        if (mediaType != null &&
            mediaType.contains('video') &&
            mediaId != null &&
            mediaId.isNotEmpty) {
          return mediaId;
        }
      }
    } catch (_) {
      // Handle non-JSON media strings below.
    }

    final lower = trimmed.toLowerCase();
    final isVideoLike = VideoStreamSupport.isVideoLikeMediaReference(lower);
    if (!isVideoLike) return null;

    final idMatch = RegExp(
      r'''(?:"id"|'id'|\bid\b|file_id|fileId)\s*[:=]\s*["']?([^,"'}\s]+)''',
    ).firstMatch(trimmed);

    final extractedId = idMatch?.group(1)?.trim();
    if (extractedId != null && extractedId.isNotEmpty) {
      return extractedId;
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }

    return null;
  }

  Widget _buildListItem(
    BuildContext context,
    List<Post> authorPosts,
    int index,
    List<VideoFeedItem> feedVideoItems,
  ) {
    // Check if this is the last item (the "no more posts" indicator)
    if (index >= authorPosts.length) {
      return _buildNoMorePostsIndicator();
    }

    // Regular post card
    final post = authorPosts[index];
    return PostCard(
      key: ValueKey('user_post_${post.id}'),
      post: post,
      feedVideoItems: feedVideoItems,
      hydrateVideoFeedWithGlobalPosts: false,
      isVerified: _isVerified,
      showReportedIndicator: true,
    );
  }

  Widget _buildNoMorePostsIndicator() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Column(
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 48,
            color: AppColors.getTextHint(context),
          ),
          const SizedBox(height: 12),
          Text(
            'No more posts to show',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: AppColors.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'You\'ve reached the end of the feed',
            style: TextStyle(
              fontSize: 14,
              color: AppColors.getTextHint(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return UserPostsEmptyState(
      onRefresh: () {
        // Refresh handled by parent - just show visual feedback
        setState(() {});
      },
    );
  }

  int _getItemCount(List<Post> authorPosts) {
    // Add 1 extra item for "no more posts" indicator if we have posts
    if (authorPosts.isNotEmpty) {
      return authorPosts.length + 1;
    }
    return authorPosts.length;
  }
}
