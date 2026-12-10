import 'package:flutter/material.dart';

import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/search/bloc/search_state.dart';
import 'package:veryfyd/features/search/models/search_hashtag_result.dart';
import 'package:veryfyd/shared/widgets/empty_state_widget.dart';

class HashtagResultsList extends StatelessWidget {
  final List<SearchHashtagResult> results;
  final SearchStatus status;
  final bool hasMore;
  final String query;
  final ScrollController scrollController;
  final ValueChanged<SearchHashtagResult> onHashtagTap;
  final VoidCallback onRetry;

  const HashtagResultsList({
    super.key,
    required this.results,
    required this.status,
    required this.hasMore,
    required this.query,
    required this.scrollController,
    required this.onHashtagTap,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    if (status == SearchStatus.initial) {
      return const SizedBox.shrink();
    }

    if (status == SearchStatus.loading && results.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (status == SearchStatus.error && results.isEmpty) {
      return EmptyStateWidget(
        icon: Icons.error_outline,
        title: 'Something went wrong',
        message: 'Could not load hashtag results.',
        onRefresh: onRetry,
        refreshButtonText: 'Retry',
      );
    }

    if (results.isEmpty) {
      return EmptyStateWidget(
        icon: Icons.local_offer_outlined,
        title: 'No hashtags found',
        message: 'No hashtags found for \'$query\'.',
      );
    }

    return ListView.separated(
      controller: scrollController,
      itemCount: results.length + (hasMore ? 1 : 0),
      separatorBuilder:
          (_, __) => Divider(color: AppColors.getDivider(context), height: 1),
      itemBuilder: (context, index) {
        if (index == results.length) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final hashtag = results[index];
        return ListTile(
          onTap: () => onHashtagTap(hashtag),
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.getPrimary(context).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.tag_rounded,
              color: AppColors.getPrimary(context),
            ),
          ),
          title: Text(
            hashtag.normalizedTag,
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            '${hashtag.postCount} post${hashtag.postCount == 1 ? '' : 's'}',
            style: TextStyle(color: AppColors.getTextSecondary(context)),
          ),
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: AppColors.getTextHint(context),
          ),
        );
      },
    );
  }
}
