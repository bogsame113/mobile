import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/group/models/group_top_member_model.dart';
import 'package:veryfyd/features/group/widgets/reputation_badges.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';

/// Always-visible strip of the top reputation-ranked members on the group page.
/// Renders nothing when [topMembers] is empty.
class TopMembersStrip extends StatelessWidget {
  final List<GroupTopMember> topMembers;
  final Map<String, bool> verifiedById;
  final VoidCallback onSeeAll;
  final int maxToShow;

  const TopMembersStrip({
    super.key,
    required this.topMembers,
    required this.verifiedById,
    required this.onSeeAll,
    this.maxToShow = 3,
  });

  @override
  Widget build(BuildContext context) {
    if (topMembers.isEmpty) return const SizedBox.shrink();
    final shown = topMembers.take(maxToShow).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.emoji_events_outlined, size: 18, color: AppColors.getPrimary(context)),
            const SizedBox(width: 8),
            Text(
              'Top members',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: onSeeAll,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'See all',
                      style: TextStyle(fontSize: 13, color: AppColors.getPrimary(context)),
                    ),
                    Icon(Icons.chevron_right, size: 16, color: AppColors.getPrimary(context)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < shown.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _MemberChip(
                  member: shown[i],
                  rank: i + 1,
                  isVerified: verifiedById[shown[i].userId] ?? false,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _MemberChip extends StatelessWidget {
  final GroupTopMember member;
  final int rank;
  final bool isVerified;

  const _MemberChip({required this.member, required this.rank, required this.isVerified});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.getDivider(context).withValues(alpha: 0.85)),
      ),
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              CircularProfilePicture(
                imageUrl: member.profilePic,
                radius: 24,
                useAppImage: true,
                containerName: 'user',
                backgroundColor: AppColors.getSurface(context),
                iconColor: AppColors.getTextSecondary(context),
              ),
              Positioned(top: -6, right: -6, child: RankBubble(rank: rank)),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  member.shortName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.getTextPrimary(context),
                  ),
                ),
              ),
              if (isVerified) ...[const SizedBox(width: 3), const VerifiedTick(size: 14)],
            ],
          ),
          const SizedBox(height: 6),
          NetScorePill(netScore: member.netScore),
        ],
      ),
    );
  }
}
