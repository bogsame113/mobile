import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/post/models/post_model.dart';
import 'package:veryfyd/features/post/widgets/post_card.dart';

/// Pinned "Top contributions" — the best posts by top-ranked members, shown
/// above the chronological feed. Renders nothing when [contributions] is empty.
class TopContributionsSection extends StatelessWidget {
  final List<Post> contributions;
  final bool isVerified;
  final void Function(String postId)? onPostDeleted;

  const TopContributionsSection({
    super.key,
    required this.contributions,
    required this.isVerified,
    this.onPostDeleted,
  });

  @override
  Widget build(BuildContext context) {
    if (contributions.isEmpty) return const SizedBox.shrink();
    final primary = AppColors.getPrimary(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.push_pin_outlined, size: 18, color: primary),
            const SizedBox(width: 8),
            Text(
              'Top contributions',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.getTextPrimary(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (final post in contributions)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: primary.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.emoji_events_outlined, size: 13, color: primary),
                          const SizedBox(width: 4),
                          Text(
                            'Top contributor',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  PostCard(
                    post: post,
                    isVerified: isVerified,
                    showGroupHeader: false,
                    onPostDeleted: onPostDeleted,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
