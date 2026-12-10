import 'package:flutter/material.dart';

import '../../../core/constants/colors.dart';
import '../models/app_announcement.dart';

/// What the person chose in an announcement alert.
enum AnnouncementChoice { action, dismissed }

/// The alert of an admin announcement: a megaphone, the title and the message, the admin's button (or "Got it") and
/// "Maybe later". The X, a tap outside and the back button all count as dismissed.
class AnnouncementDialog extends StatelessWidget {
  const AnnouncementDialog({super.key, required this.announcement});

  final AppAnnouncement announcement;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.getPrimary(context);
    final hasAction = announcement.hasAction;
    return Dialog(
      backgroundColor: AppColors.getCardSurface(context),
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(color: primary.withValues(alpha: .18), shape: BoxShape.circle),
                  child: Icon(Icons.campaign, color: primary, size: 32),
                ),
                const SizedBox(height: 12),
                Text(
                  'ANNOUNCEMENT',
                  style: TextStyle(color: primary, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          announcement.title,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: AppColors.getTextPrimary(context)),
                        ),
                        if (announcement.message.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            announcement.message,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 15.5, height: 1.35, color: AppColors.getTextSecondary(context)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    key: const Key('announcement_primary'),
                    style: FilledButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: AppColors.getOnPrimary(context),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => Navigator.of(context).pop(hasAction ? AnnouncementChoice.action : AnnouncementChoice.dismissed),
                    child: Text(hasAction ? announcement.actionLabel! : 'Got it', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  ),
                ),
                if (hasAction)
                  TextButton(
                    key: const Key('announcement_later'),
                    onPressed: () => Navigator.of(context).pop(AnnouncementChoice.dismissed),
                    child: Text('Maybe later', style: TextStyle(color: AppColors.getTextSecondary(context))),
                  ),
              ],
            ),
          ),
          Positioned(
            right: 4,
            top: 4,
            child: IconButton(
              key: const Key('announcement_close'),
              tooltip: 'Close',
              icon: Icon(Icons.close, color: AppColors.getTextSecondary(context)),
              onPressed: () => Navigator.of(context).pop(AnnouncementChoice.dismissed),
            ),
          ),
        ],
      ),
    );
  }
}
