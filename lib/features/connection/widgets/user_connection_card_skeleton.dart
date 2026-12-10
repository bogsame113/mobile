import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';

class UserConnectionCardSkeleton extends StatelessWidget {
  const UserConnectionCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final baseColor = AppColors.getSurface(context);

    Widget line(double width, double height) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: baseColor,
          borderRadius: BorderRadius.circular(8),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(radius: 22, backgroundColor: baseColor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 104,
                  height: 24,
                  decoration: BoxDecoration(
                    color: baseColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 10),
                line(164, 16),
                const SizedBox(height: 8),
                line(116, 13),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  height: 52,
                  decoration: BoxDecoration(
                    color: baseColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.getDivider(
                        context,
                      ).withValues(alpha: 0.6),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: 132,
                  height: 38,
                  decoration: BoxDecoration(
                    color: baseColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
