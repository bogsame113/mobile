import 'package:flutter/material.dart';

import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/search/models/search_user_result.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';

class PeopleResultsSection extends StatelessWidget {
  final List<SearchUserResult> results;
  final int totalCount;
  final VoidCallback onSeeAll;
  final ValueChanged<SearchUserResult> onUserTap;

  const PeopleResultsSection({
    super.key,
    required this.results,
    required this.totalCount,
    required this.onSeeAll,
    required this.onUserTap,
  });

  @override
  Widget build(BuildContext context) {
    if (results.isEmpty) return const SizedBox.shrink();

    final display = results.take(3).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'People ($totalCount)',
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
          height: 100,
          // Own key: under the key of the All tab the row would share the
          // tab's offset, and the tab would get the row's offset back.
          child: ListView.separated(
            key: const PageStorageKey<String>('search-all-people-row'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: display.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final user = display[index];
              return _buildCard(context, user);
            },
          ),
        ),
        const SizedBox(height: 8),
        Divider(color: AppColors.getDivider(context), height: 1),
      ],
    );
  }

  Widget _buildCard(BuildContext context, SearchUserResult user) {
    return GestureDetector(
      onTap: () => onUserTap(user),
      child: SizedBox(
        width: 90,
        child: Column(
          children: [
            CircularProfilePicture(
              imageUrl: user.profilePic,
              radius: 28,
              useAppImage: user.profilePic != null,
            ),
            const SizedBox(height: 6),
            Text(
              user.fullName,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.getTextPrimary(context),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
            if (user.headline != null)
              Text(
                user.headline!,
                style: TextStyle(
                  fontSize: 10,
                  color: AppColors.getTextSecondary(context),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
          ],
        ),
      ),
    );
  }
}
