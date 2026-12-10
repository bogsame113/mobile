import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/utils/push_notification_banner.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/shared/models/video_feed_item.dart';

class SavedPostsPage extends StatefulWidget {
  const SavedPostsPage({super.key});

  @override
  State<SavedPostsPage> createState() => _SavedPostsPageState();
}

class _SavedPostsPageState extends State<SavedPostsPage> {
  final PostRepository _postRepository = PostRepository();
  final ScrollController _scrollController = ScrollController();

  final List<Post> _posts = <Post>[];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasNextPage = true;
  int _pageNumber = 1;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadSavedPosts(refresh: true);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedPosts({bool refresh = false}) async {
    if (_isLoadingMore) return;
    if (!refresh && !_hasNextPage) return;

    if (refresh) {
      setState(() {
        _isLoading = true;
        _pageNumber = 1;
        _hasNextPage = true;
      });
    } else {
      setState(() {
        _isLoadingMore = true;
      });
    }

    try {
      final response = await _postRepository.getSavedPostsPaginated(
        _pageNumber,
        10,
      );
      if (!mounted) return;

      setState(() {
        if (refresh) {
          _posts
            ..clear()
            ..addAll(response.items);
          _isLoading = false;
          _isLoadingMore = false;
        } else {
          _posts.addAll(
            response.items.where(
              (post) => !_posts.any((existing) => existing.id == post.id),
            ),
          );
          _isLoadingMore = false;
        }
        _hasNextPage = response.hasNextPage;
        _pageNumber = response.currentPage + 1;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
      });
      PushNotificationBanner.show(
        messenger: ScaffoldMessenger.maybeOf(context),
        message: 'Unable to load saved posts',
      );
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent * 0.85) {
      _loadSavedPosts();
    }
  }

  void _handleSavedStateChanged(String postId, bool isSaved) {
    if (isSaved) return;
    // A card reports even after its page was left, when the answer came late.
    if (!mounted) return;
    setState(() {
      _posts.removeWhere((post) => post.id == postId);
    });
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
        if (videoId == null || !seen.add(videoId)) continue;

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
                    decoded['contentType'] ??
                    decoded['content_type'])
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
      return null;
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    final feedVideoItems = _collectVideoFeedItems(_posts);
    final isVerified = context.watch<UserProvider>().user.isVerified;

    return Scaffold(
      backgroundColor: AppColors.getSurface(context),
      appBar: AppBar(
        title: const Text('Saved Posts'),
        backgroundColor: AppColors.getCardSurface(context),
        foregroundColor: AppColors.getTextPrimary(context),
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadSavedPosts(refresh: true),
        child:
            _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _posts.isEmpty
                ? ListView(
                  children: [
                    SizedBox(
                      height: MediaQuery.of(context).size.height * 0.65,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.bookmark_border_rounded,
                              size: 56,
                              color: AppColors.getTextHint(context),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No saved posts yet',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AppColors.getTextPrimary(context),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Save posts from the feed to come back later.',
                              style: TextStyle(
                                color: AppColors.getTextSecondary(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
                : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.only(top: 8),
                  itemCount: _posts.length + (_isLoadingMore ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index >= _posts.length) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }

                    return PostCard(
                      key: ValueKey('saved_post_${_posts[index].id}'),
                      post: _posts[index],
                      feedVideoItems: feedVideoItems,
                      onPostSavedStateChanged: _handleSavedStateChanged,
                      isVerified: isVerified,
                    );
                  },
                ),
      ),
    );
  }
}
