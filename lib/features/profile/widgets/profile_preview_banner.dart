import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';

class ProfilePreviewBanner extends StatelessWidget {
  const ProfilePreviewBanner({
    super.key,
    required this.audience,
    required this.onExit,
  });

  final ProfilePreviewAudience audience;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final audienceLabel = switch (audience) {
      ProfilePreviewAudience.public => 'Public',
      ProfilePreviewAudience.friend => 'Friend',
    };

    return Material(
      color: AppColors.getPrimary(context),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Icon(
                Icons.visibility_outlined,
                color: AppColors.getBackground(context),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Viewing as $audienceLabel',
                  style: TextStyle(
                    color: AppColors.getBackground(context),
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: onExit,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.getBackground(context),
                ),
                child: const Text(
                  'Exit preview',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ProfilePreviewAudiencePicker extends StatelessWidget {
  const ProfilePreviewAudiencePicker({super.key, required this.onSelected});

  final ValueChanged<ProfilePreviewAudience> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.public_outlined),
          title: const Text('Public'),
          subtitle: const Text(
            'See what an eligible person who is not connected to you can see.',
          ),
          onTap: () => onSelected(ProfilePreviewAudience.public),
        ),
        ListTile(
          leading: const Icon(Icons.people_outline_rounded),
          title: const Text('Friend'),
          subtitle: const Text('See what an accepted connection can see.'),
          onTap: () => onSelected(ProfilePreviewAudience.friend),
        ),
      ],
    );
  }
}
