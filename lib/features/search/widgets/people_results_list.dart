import 'package:flutter/material.dart';

import 'package:veryfyd/features/search/bloc/search_state.dart';
import 'package:veryfyd/features/search/models/search_user_result.dart';
import 'package:veryfyd/features/search/widgets/people_result_card.dart';
import 'package:veryfyd/shared/widgets/empty_state_widget.dart';

class PeopleResultsList extends StatelessWidget {
  final List<SearchUserResult> results;
  final SearchStatus status;
  final bool hasMore;
  final String query;
  final ScrollController scrollController;
  final ValueChanged<SearchUserResult> onUserTap;
  final VoidCallback onRetry;

  const PeopleResultsList({
    super.key,
    required this.results,
    required this.status,
    required this.hasMore,
    required this.query,
    required this.scrollController,
    required this.onUserTap,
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
        message: 'Could not load people results.',
        onRefresh: onRetry,
        refreshButtonText: 'Retry',
      );
    }

    if (results.isEmpty) {
      return EmptyStateWidget(
        icon: Icons.person_search,
        title: 'No people found',
        message: 'No people found for \'$query\'.',
      );
    }

    return ListView.builder(
      controller: scrollController,
      itemCount: results.length + (hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == results.length) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return PeopleResultCard(user: results[index], onTap: () => onUserTap(results[index]));
      },
    );
  }
}
