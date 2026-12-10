import 'package:flutter/material.dart';

import '../../../core/constants/colors.dart';
import '../../../data/models/invitation_models.dart';
import 'invited_user_card.dart';

/// The Invited Users block under the counters: header with "N of M used", then
/// the cards, an empty line, a spinner, or an error with Retry.
class InvitedUsersSection extends StatelessWidget {
  const InvitedUsersSection({
    super.key,
    required this.usesCount,
    required this.inviteLimit,
    required this.users,
    required this.loadFailed,
    required this.now,
    required this.onRetry,
    required this.onViewDetails,
    required this.onRevoke,
  });

  final int usesCount;
  final int inviteLimit;

  /// Null until the first load finishes.
  final List<InvitedUser>? users;
  final bool loadFailed;
  final DateTime now;
  final VoidCallback onRetry;
  final ValueChanged<InvitedUser> onViewDetails;
  final ValueChanged<InvitedUser> onRevoke;

  @override
  Widget build(BuildContext context) {
    final secondary = TextStyle(color: AppColors.getTextSecondary(context));
    final users = this.users;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Invited Users',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.getTextPrimary(context),
                ),
              ),
            ),
            Text('$usesCount of $inviteLimit used', style: secondary),
          ],
        ),
        const SizedBox(height: 12),
        if (loadFailed) ...[
          Text('Unable to load invited users.', textAlign: TextAlign.center, style: secondary),
          Center(
            child: TextButton(
              key: const ValueKey('invited-users-retry'),
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
          ),
        ] else if (users == null)
          const Center(
            child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()),
          )
        else if (users.isEmpty)
          Text(
            'No one has used your invitation yet.',
            textAlign: TextAlign.center,
            style: secondary,
          )
        else
          for (final user in users)
            Padding(
              key: ValueKey('invited-user-${user.inviteeUserId}'),
              padding: const EdgeInsets.only(bottom: 12),
              child: InvitedUserCard(
                user: user,
                now: now,
                onViewDetails: () => onViewDetails(user),
                onRevoke: () => onRevoke(user),
              ),
            ),
      ],
    );
  }
}
