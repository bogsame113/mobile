import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'skeleton_loader.dart';

class SkeletonPostCard extends StatelessWidget {
  const SkeletonPostCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            offset: const Offset(0, 1),
            blurRadius: 3,
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Profile section
            _buildProfileSection(context),
            const SizedBox(height: 16),
            // Content section
            _buildContentSection(context),
            const SizedBox(height: 16),
            // Action buttons section
            _buildActionSection(context),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileSection(BuildContext context) {
    return Row(
      children: [
        // Profile picture
        SkeletonLoader(
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: AppColors.getSurface(context), shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 12),
        // Name and timestamp
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Username
              SkeletonLoader(
                child: Container(
                  width: 120,
                  height: 14,
                  decoration: BoxDecoration(
                    color: AppColors.getSurface(context),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              // Timestamp
              SkeletonLoader(
                child: Container(
                  width: 80,
                  height: 12,
                  decoration: BoxDecoration(
                    color: AppColors.getSurface(context),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ],
          ),
        ),
        // Menu icon
        SkeletonLoader(
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: AppColors.getSurface(context),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildContentSection(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Content line 1 (full width)
        SkeletonLoader(
          child: Container(
            width: double.infinity,
            height: 16,
            decoration: BoxDecoration(
              color: AppColors.getSurface(context),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Content line 2 (70% width)
        SkeletonLoader(
          child: Container(
            width: screenWidth * 0.7,
            height: 16,
            decoration: BoxDecoration(
              color: AppColors.getSurface(context),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Content line 3 (50% width)
        SkeletonLoader(
          child: Container(
            width: screenWidth * 0.5,
            height: 16,
            decoration: BoxDecoration(
              color: AppColors.getSurface(context),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionSection(BuildContext context) {
    return Row(
      children: [
        // Like button
        _buildActionButton(context),
        const SizedBox(width: 24),
        // Comment button
        _buildActionButton(context),
        const SizedBox(width: 24),
        // Share button
        _buildActionButton(context),
        const Spacer(),
        // Views count
        SkeletonLoader(
          child: Container(
            width: 50,
            height: 12,
            decoration: BoxDecoration(
              color: AppColors.getSurface(context),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionButton(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Icon
        SkeletonLoader(
          child: Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: AppColors.getSurface(context),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
        const SizedBox(width: 4),
        // Count
        SkeletonLoader(
          child: Container(
            width: 20,
            height: 12,
            decoration: BoxDecoration(
              color: AppColors.getSurface(context),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      ],
    );
  }
}
