import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';

import '../models/post_privacy.dart';

class PrivacySelectorModal {
  static void show({
    required BuildContext context,
    required PostPrivacy currentPrivacy,
    required Function(PostPrivacy privacy, String privacyText) onPrivacyChanged,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(
                  'Who can see your post?',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.getTextPrimary(context),
                  ),
                ),
              ),
              ListTile(
                leading: Icon(
                  Icons.public,
                  color:
                      currentPrivacy == PostPrivacy.public
                          ? AppColors.getPrimary(context)
                          : AppColors.getTextSecondary(context),
                ),
                title: Text('Public', style: TextStyle(color: AppColors.getTextPrimary(context))),
                subtitle: Text(
                  'Everyone can see',
                  style: TextStyle(color: AppColors.getTextSecondary(context), fontSize: 12),
                ),
                selected: currentPrivacy == PostPrivacy.public,
                selectedTileColor: AppColors.getPrimary(context).withValues(alpha: 0.1),
                onTap: () {
                  onPrivacyChanged(PostPrivacy.public, 'Public');
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.people,
                  color:
                      currentPrivacy == PostPrivacy.connectionsOnly
                          ? AppColors.getPrimary(context)
                          : AppColors.getTextSecondary(context),
                ),
                title: Text(
                  'Connections Only',
                  style: TextStyle(color: AppColors.getTextPrimary(context)),
                ),
                subtitle: Text(
                  'Only connections can see',
                  style: TextStyle(color: AppColors.getTextSecondary(context), fontSize: 12),
                ),
                selected: currentPrivacy == PostPrivacy.connectionsOnly,
                selectedTileColor: AppColors.getPrimary(context).withValues(alpha: 0.1),
                onTap: () {
                  onPrivacyChanged(PostPrivacy.connectionsOnly, 'Connections Only');
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.lock,
                  color:
                      currentPrivacy == PostPrivacy.onlyMe
                          ? AppColors.getPrimary(context)
                          : AppColors.getTextSecondary(context),
                ),
                title: Text('Only Me', style: TextStyle(color: AppColors.getTextPrimary(context))),
                subtitle: Text(
                  'Only you can see',
                  style: TextStyle(color: AppColors.getTextSecondary(context), fontSize: 12),
                ),
                selected: currentPrivacy == PostPrivacy.onlyMe,
                selectedTileColor: AppColors.getPrimary(context).withValues(alpha: 0.1),
                onTap: () {
                  onPrivacyChanged(PostPrivacy.onlyMe, 'Only Me');
                  Navigator.pop(context);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
