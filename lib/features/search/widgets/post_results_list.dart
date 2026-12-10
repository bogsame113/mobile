import 'package:flutter/material.dart';

import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';
import 'package:veryfyd/features/search/bloc/search_state.dart';
import 'package:veryfyd/shared/widgets/empty_state_widget.dart';
import 'package:veryfyd/shared/widgets/skeleton/skeleton_post_card.dart';

class PostResultsList extends StatelessWidget {
  final List<Post> results;
  final SearchStatus status;
  final bool hasMore;
  final String query;
  final String resultLabel;
  final String emptyTitle;
  final String emptyMessage;
  final ScrollController scrollController;
  final ValueChanged<Post> onPostTap;
  final bool currentUserIsVerified;
  final VoidCallback onRetry;

  const PostResultsList({
    super.key,
    required this.results,
    required this.status,
    required this.hasMore,
    required this.query,
    this.resultLabel = 'post',
    this.emptyTitle = 'No posts found',
    this.emptyMessage = '',
    required this.scrollController,
    required this.onPostTap,
    required this.currentUserIsVerified,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    // Nothing keeps a search tab alive while the user looks at another one, so
    // the page storage keeps the scroll offset of its list. The key is the
    // list's own: the Posts and the Mentions tab are two lists of this widget
    // on one page, and one shared key would give both the same offset.
    final storageKey = PageStorageKey<String>(
      'search-post-results-$resultLabel',
    );

    if (status == SearchStatus.initial) {
      return const SizedBox.shrink();
    }

    if (status == SearchStatus.loading && results.isEmpty) {
      return ListView.builder(
        key: storageKey,
        itemCount: 3,
        itemBuilder: (_, __) => const SkeletonPostCard(),
      );
    }

    if (status == SearchStatus.error && results.isEmpty) {
      return EmptyStateWidget(
        icon: Icons.error_outline,
        title: 'Something went wrong',
        message: 'Could not load $resultLabel results.',
        onRefresh: onRetry,
        refreshButtonText: 'Retry',
      );
    }

    if (results.isEmpty) {
      return EmptyStateWidget(
        icon: Icons.article_outlined,
        title: emptyTitle,
        message:
            emptyMessage.isNotEmpty
                ? emptyMessage
                : 'No ${resultLabel}s found for \'$query\'.',
      );
    }

    return ListView.builder(
      key: storageKey,
      controller: scrollController,
      itemCount: results.length + (hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == results.length) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onPostTap(results[index]),
          child: PostCard(
            post: results[index],
            hydrateVideoFeedWithGlobalPosts: false,
            preferFullscreenImageViewer: true,
            isVerified: currentUserIsVerified,
            allowUnverifiedProfileNavigation: true,
          ),
        );
      },
    );
  }
}
