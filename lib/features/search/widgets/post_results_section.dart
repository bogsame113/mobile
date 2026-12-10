import 'package:flutter/material.dart';

import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';

class PostResultsSection extends StatelessWidget {
  final List<Post> results;
  final int totalCount;
  final String title;
  final VoidCallback onSeeAll;
  final ValueChanged<Post> onPostTap;
  final bool currentUserIsVerified;

  const PostResultsSection({
    super.key,
    required this.results,
    required this.totalCount,
    this.title = 'Posts',
    required this.onSeeAll,
    required this.onPostTap,
    required this.currentUserIsVerified,
  });

  @override
  Widget build(BuildContext context) {
    if (results.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '$title ($totalCount)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.getTextPrimary(context),
                ),
              ),
              if (totalCount > results.take(3).length)
                GestureDetector(
                  onTap: onSeeAll,
                  child: Text(
                    'See all',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.getPrimary(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
        ...results
            .take(3)
            .map(
              (post) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onPostTap(post),
                child: PostCard(
                  post: post,
                  hydrateVideoFeedWithGlobalPosts: false,
                  preferFullscreenImageViewer: true,
                  isVerified: currentUserIsVerified,
                  allowUnverifiedProfileNavigation: true,
                ),
              ),
            ),
      ],
    );
  }
}
