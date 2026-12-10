import 'package:flutter/material.dart';

import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/search/models/search_hashtag_result.dart';

class HashtagResultsSection extends StatelessWidget {
  final List<SearchHashtagResult> results;
  final int totalCount;
  final VoidCallback onSeeAll;
  final ValueChanged<SearchHashtagResult> onHashtagTap;

  const HashtagResultsSection({
    super.key,
    required this.results,
    required this.totalCount,
    required this.onSeeAll,
    required this.onHashtagTap,
  });

  @override
  Widget build(BuildContext context) {
    if (results.isEmpty) return const SizedBox.shrink();

    final display = results.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Hashtags ($totalCount)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.getTextPrimary(context),
                ),
              ),
              if (totalCount > display.length)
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
        SizedBox(
          height: 56,
          // Own key: under the key of the All tab the row would share the
          // tab's offset, and the tab would get the row's offset back.
          child: ListView.separated(
            key: const PageStorageKey<String>('search-all-hashtag-row'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: display.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final hashtag = display[index];
              return InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => onHashtagTap(hashtag),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.getCardSurface(context),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: AppColors.getPrimary(
                        context,
                      ).withValues(alpha: 0.36),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tag_rounded,
                        size: 16,
                        color: AppColors.getPrimary(context),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        hashtag.normalizedTag,
                        style: TextStyle(
                          color: AppColors.getTextPrimary(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Divider(color: AppColors.getDivider(context), height: 1),
      ],
    );
  }
}
