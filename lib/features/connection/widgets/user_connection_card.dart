import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';

class UserConnectionCard extends StatelessWidget {
  final String fullName;
  final String? subtitle;
  final String? metaText;
  final String? profilePic;
  final String? bannerImage;
  final Widget? actionWidget;
  final VoidCallback? onTap;
  final String? description;
  final String? badgeLabel;
  final IconData? badgeIcon;
  final Color? accentColor;
  final int descriptionMaxLines;

  const UserConnectionCard({
    super.key,
    required this.fullName,
    this.subtitle,
    this.metaText,
    this.profilePic,
    this.bannerImage,
    this.actionWidget,
    this.onTap,
    this.description,
    this.badgeLabel,
    this.badgeIcon,
    this.accentColor,
    this.descriptionMaxLines = 3,
  });

  @override
  Widget build(BuildContext context) {
    final accent = accentColor ?? AppColors.getPrimary(context);
    final surface = AppColors.getSurface(context);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircularProfilePicture(
                  imageUrl: profilePic,
                  radius: 22,
                  useAppImage: true,
                  containerName: 'user',
                  backgroundColor: AppColors.getCardSurface(context),
                  iconColor: AppColors.getTextSecondary(context),
                  fallbackChild: Icon(
                    Icons.person,
                    size: 22,
                    color: AppColors.getTextSecondary(context),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if ((badgeLabel?.trim().isNotEmpty ?? false) ||
                          (metaText?.trim().isNotEmpty ?? false))
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (badgeLabel != null &&
                                badgeLabel!.trim().isNotEmpty)
                              _ConnectionBadge(
                                label: badgeLabel!,
                                icon: badgeIcon,
                                accentColor: accent,
                              ),
                            if (metaText != null && metaText!.trim().isNotEmpty)
                              Text(
                                metaText!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.getTextHint(context),
                                ),
                              ),
                          ],
                        ),
                      if ((badgeLabel?.trim().isNotEmpty ?? false) ||
                          (metaText?.trim().isNotEmpty ?? false))
                        const SizedBox(height: 8),
                      Text(
                        fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15.5,
                          color: AppColors.getTextPrimary(context),
                          height: 1.15,
                        ),
                      ),
                      if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.getTextSecondary(context),
                            fontSize: 13,
                            height: 1.3,
                          ),
                        ),
                      ],
                      if (description != null &&
                          description!.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.getDivider(context),
                            ),
                          ),
                          child: Text(
                            description!,
                            maxLines: descriptionMaxLines,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.getTextSecondary(context),
                              fontSize: 13,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                      if (actionWidget != null) ...[
                        const SizedBox(height: 10),
                        actionWidget!,
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionBadge extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color accentColor;

  const _ConnectionBadge({
    required this.label,
    required this.icon,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: accentColor),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: accentColor,
            ),
          ),
        ],
      ),
    );
  }
}
