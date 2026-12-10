import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';

/// Compact overview tile (icon + value + label) for the analytics page.
/// Mirrors the Creator Studio overview-card style.
class AnalyticsMetricCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final double width;

  const AnalyticsMetricCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.width,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.getDivider(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.getPrimary(context)),
          const SizedBox(height: 14),
          Text(
            value,
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: AppColors.getTextSecondary(context),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
