import 'dart:async';
import 'dart:convert';
import 'package:veryfyd/core/constants/app_button_styles.dart';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/post/bloc/post_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_state.dart';
import 'package:veryfyd/features/post/models/paginated_posts_response.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/shared/media/video_stream_support.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';
import 'package:veryfyd/shared/widgets/skeleton/skeleton_post_card.dart';

typedef ProfilePostsPageLoader =
    Future<PaginatedPostsResponse> Function(int page, int pageSize);

class ProfilePostCollectionView extends StatefulWidget {
  final ProfilePostsPageLoader loadPage;
  final String emptyTitle;
  final String emptySubtitle;
  final int pageSize;

  const ProfilePostCollectionView({
    super.key,
    required this.loadPage,
    required this.emptyTitle,
    required this.emptySubtitle,
    this.pageSize = 20,
  });

  @override
  State<ProfilePostCollectionView> createState() =>
      _ProfilePostCollectionViewState();
}

class _ProfilePostCollectionViewState extends State<ProfilePostCollectionView>
    with AutomaticKeepAliveClientMixin {
  final List<Post> _posts = [];
  bool _isLoading = false;
  bool _hasLoadedOnce = false;
  String? _errorMessage;
  Timer? _refreshTimer;

  bool get _currentUserIsVerified =>
      Provider.of<UserProvider>(context, listen: false).user.isVerified;

  // Keeps the tab alive when the user switches profile tabs. The cards in it
  // no longer do, and the tab must not load its posts again.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadPosts();
  }

  Future<void> _loadPosts() async {
    if (_isLoading || !mounted) return;

    setState(() {
      _isLoading = true;
    });

    try {
      var page = 1;
      var shouldContinue = true;
      const maxPagesToFetch = 100;
      final allPosts = <Post>[];
      final seenPostIds = <String>{};

      while (shouldContinue && page <= maxPagesToFetch) {
        final response = await widget.loadPage(page, widget.pageSize);

        for (final post in response.items) {
          final trimmedId = post.id.trim();
          final dedupeKey =
              trimmedId.isNotEmpty
                  ? trimmedId
                  : '${post.author.id}_${post.publishedAt.toIso8601String()}_${post.content.hashCode}';
          if (seenPostIds.add(dedupeKey)) {
            allPosts.add(post);
          }
        }

        final hasNextByFlag = response.hasNextPage;
        final hasNextByTotalPages = page < response.totalPages;
        final hasNextByCountHint =
            response.totalCount > 0 &&
            allPosts.length < response.totalCount &&
            response.items.isNotEmpty;

        shouldContinue =
            response.items.isNotEmpty &&
            (hasNextByFlag || hasNextByTotalPages || hasNextByCountHint);
        page += 1;
      }

      if (!mounted) return;

      setState(() {
        _posts
          ..clear()
          ..addAll(allPosts);
        _hasLoadedOnce = true;
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _hasLoadedOnce = true;
        _errorMessage = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _onRefresh() async {
    await _loadPosts();
    await Future.delayed(const Duration(milliseconds: 300));
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return BlocListener<PostBloc, PostState>(
      listener: (context, state) {
        if (state is PostUpdatedState) {
          _refreshTimer?.cancel();
          _refreshTimer = Timer(const Duration(milliseconds: 200), () {
            if (mounted) {
              _loadPosts();
            }
          });
        } else if (state is PostDeletedState) {
          if (mounted) {
            setState(() {
              _posts.removeWhere((post) => post.id == state.deletedPostId);
            });
          }
        }
      },
      child: ColoredBox(
        color: AppColors.getSurface(context),
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    final feedVideoItems = _collectVideoFeedItems(_posts);

    if (_isLoading && !_hasLoadedOnce) {
      return ListView.builder(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: 4,
        itemBuilder: (context, index) => const SkeletonPostCard(),
      );
    }

    if (_posts.isEmpty && _hasLoadedOnce) {
      if (_errorMessage != null) {
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 80, 24, 24),
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 72,
              color: AppColors.errorColor(context),
            ),
            const SizedBox(height: 14),
            Text(
              'Unable to load this section',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.getTextSecondary(context),
              ),
            ),
            const SizedBox(height: 18),
            Center(
              child: ElevatedButton(
                onPressed: _loadPosts,
                style: AppButtonStyles.primary(context),
                child: const Text('Retry'),
              ),
            ),
          ],
        );
      }

      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 80, 24, 24),
        children: [
          Icon(
            Icons.layers_clear_outlined,
            size: 72,
            color: AppColors.getTextHint(context),
          ),
          const SizedBox(height: 14),
          Text(
            widget.emptyTitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.emptySubtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: AppColors.getTextSecondary(context),
            ),
          ),
        ],
      );
    }

    return RefreshIndicator(
      onRefresh: _onRefresh,
      child: ListView.builder(
        addAutomaticKeepAlives: false,
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _posts.length,
        itemBuilder: (context, index) {
          return RepaintBoundary(
            child: PostCard(
              key: ValueKey('profile_collection_${_posts[index].id}'),
              post: _posts[index],
              feedVideoItems: feedVideoItems,
              hydrateVideoFeedWithGlobalPosts: false,
              isVerified: _currentUserIsVerified,
            ),
          );
        },
      ),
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
}
