import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/colors.dart';
import '../../../data/models/invitation_models.dart';
import '../../../shared/widgets/circular_profile_picture.dart';
import 'invite_status_badge.dart';

enum _CardAction { viewDetails, revoke }

/// One invited user: who, status, when the code was used, and the action menu.
/// Revoke Invite is offered only when the server says the invitation is
/// still revocable.
class InvitedUserCard extends StatelessWidget {
  const InvitedUserCard({
    super.key,
    required this.user,
    required this.now,
    required this.onViewDetails,
    required this.onRevoke,
  });

  final InvitedUser user;
  final DateTime now;
  final VoidCallback onViewDetails;
  final VoidCallback onRevoke;

  static final DateFormat consumedFormat = DateFormat('MMM d, y');

  @override
  Widget build(BuildContext context) {
    final secondary = TextStyle(fontSize: 13, color: AppColors.getTextSecondary(context));
    return Material(
      color: AppColors.getCardSurface(context),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onViewDetails,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircularProfilePicture(
                imageUrl: user.profilePic,
                radius: 22,
                useAppImage: true,
                containerName: 'user',
                backgroundColor: AppColors.getSurface(context),
                iconColor: AppColors.getTextSecondary(context),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AppColors.getTextPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    InviteStatusBadge(status: user.status),
                    const SizedBox(height: 6),
                    Text('Consumed: ${consumedFormat.format(user.usedAt)}', style: secondary),
                    Text('Total days: ${user.daysSince(now)}', style: secondary),
                  ],
                ),
              ),
              PopupMenuButton<_CardAction>(
                key: ValueKey('invited-user-menu-${user.id}'),
                icon: Icon(Icons.more_vert, color: AppColors.getTextSecondary(context)),
                onSelected:
                    (action) => switch (action) {
                      _CardAction.viewDetails => onViewDetails(),
                      _CardAction.revoke => onRevoke(),
                    },
                itemBuilder:
                    (context) => [
                      const PopupMenuItem(
                        value: _CardAction.viewDetails,
                        child: Text('View Details'),
                      ),
                      if (user.canRevoke)
                        const PopupMenuItem(
                          value: _CardAction.revoke,
                          child: Text('Revoke Invite', style: TextStyle(color: AppColors.error)),
                        ),
                    ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
