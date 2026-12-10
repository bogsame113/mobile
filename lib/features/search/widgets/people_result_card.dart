import 'package:flutter/material.dart';

import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/search/models/search_user_result.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';

class PeopleResultCard extends StatelessWidget {
  final SearchUserResult user;
  final VoidCallback onTap;

  const PeopleResultCard({super.key, required this.user, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            CircularProfilePicture(
              imageUrl: user.profilePic,
              radius: 24,
              useAppImage: user.profilePic != null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          user.fullName,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppColors.getTextPrimary(context),
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (user.isVerified) ...[
                        const SizedBox(width: 4),
                        Icon(Icons.verified, color: AppColors.getPrimary(context), size: 16),
                      ],
                    ],
                  ),
                  if (user.headline != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      user.headline!,
                      style: TextStyle(fontSize: 13, color: AppColors.getTextSecondary(context)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (user.isPrivateProfile) ...[
                    const SizedBox(height: 6),
                    _PrivateProfileChip(),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrivateProfileChip extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.getPrimary(context).withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: AppColors.getPrimary(context).withValues(alpha: 0.28),
        ),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_rounded, size: 12),
          SizedBox(width: 4),
          Text(
            'Private',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
