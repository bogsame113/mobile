import 'package:flutter/material.dart';

import '../../../core/constants/colors.dart';
import '../../../data/models/invitation_models.dart';

/// Pending (yellow), Confirmed (green) or Revoked (red).
class InviteStatusBadge extends StatelessWidget {
  const InviteStatusBadge({super.key, required this.status});

  final InviteStatus status;

  static const Color _confirmedGreen = Color(0xFF43A047);

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = switch (status) {
      InviteStatus.pending => ('Pending', AppColors.getPrimary(context), Icons.schedule),
      InviteStatus.confirmed => ('Confirmed', _confirmedGreen, Icons.check_circle),
      InviteStatus.revoked => ('Revoked', AppColors.error, Icons.cancel),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
