import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';

/// Small circular rank indicator; rank 1 gets a highlighted crown.
class RankBubble extends StatelessWidget {
  final int rank;
  const RankBubble({super.key, required this.rank});

  @override
  Widget build(BuildContext context) {
    final isFirst = rank == 1;
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color:
            isFirst
                ? AppColors.getPrimary(context).withValues(alpha: 0.15)
                : AppColors.getSurface(context),
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.getDivider(context)),
      ),
      alignment: Alignment.center,
      child:
          isFirst
              ? Icon(Icons.workspace_premium, size: 14, color: AppColors.getPrimary(context))
              : Text(
                '$rank',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.getTextSecondary(context),
                ),
              ),
    );
  }
}

/// Net reputation score pill, e.g. "▲ 128".
class NetScorePill extends StatelessWidget {
  final int netScore;
  const NetScorePill({super.key, required this.netScore});

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.getPrimary(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.arrow_upward_rounded, size: 13, color: primary),
          const SizedBox(width: 2),
          Text(
            '$netScore',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: primary),
          ),
        ],
      ),
    );
  }
}

/// Verified tick matching the app's people-result badge.
class VerifiedTick extends StatelessWidget {
  final double size;
  const VerifiedTick({super.key, this.size = 16});

  @override
  Widget build(BuildContext context) {
    return Icon(Icons.verified, color: AppColors.getPrimary(context), size: size);
  }
}
