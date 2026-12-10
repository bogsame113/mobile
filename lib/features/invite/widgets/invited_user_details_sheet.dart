import 'package:flutter/material.dart';

import '../../../core/constants/colors.dart';
import '../../../data/models/invitation_models.dart';
import 'invite_status_badge.dart';
import 'invited_user_card.dart';

/// Read-only details for one invited user (AC5).
Future<void> showInvitedUserDetails(BuildContext context, InvitedUser user, DateTime now) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.getSurface(context),
    showDragHandle: true,
    builder:
        (context) => SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Invitation Details',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _row(context, 'First Name', Text(user.firstName)),
                  _row(context, 'Last Name', Text(user.lastName)),
                  _row(context, 'Verification Level', Text('Level ${user.level}')),
                  _row(context, 'Status', InviteStatusBadge(status: user.status)),
                  _row(
                    context,
                    'Date Consumed',
                    Text(InvitedUserCard.consumedFormat.format(user.usedAt)),
                  ),
                  _row(context, 'Total Days', Text('${user.daysSince(now)}')),
                  if (user.revokedAt != null)
                    _row(
                      context,
                      'Date Revoked',
                      Text(InvitedUserCard.consumedFormat.format(user.revokedAt!)),
                    ),
                ],
              ),
            ),
          ),
        ),
  );
}

Widget _row(BuildContext context, String label, Widget value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(child: Text(label, style: TextStyle(color: AppColors.getTextSecondary(context)))),
        const SizedBox(width: 16),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: DefaultTextStyle.merge(
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.getTextPrimary(context),
              ),
              textAlign: TextAlign.end,
              child: value,
            ),
          ),
        ),
      ],
    ),
  );
}
