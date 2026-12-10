import 'package:flutter/material.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';

class ProfileVisibilitySelector extends StatelessWidget {
  const ProfileVisibilitySelector({
    super.key,
    required this.value,
    required this.enabled,
    required this.managedByAccountLevel,
    required this.onChanged,
  });

  final ProfileVisibility value;
  final bool enabled;
  final bool managedByAccountLevel;
  final ValueChanged<ProfileVisibility> onChanged;

  static const _descriptions = {
    ProfileVisibility.public: 'Eligible adults can find and view your profile.',
    ProfileVisibility.friendsOnly: 'People can find you, but only friends can view your full profile.',
    ProfileVisibility.private: 'Only you can find and view your full profile.',
  };

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: const Text(
            'Profile visibility',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        if (managedByAccountLevel) ...[
          const SizedBox(height: 5),
          Text(
            'Managed by your account level',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: 8),
        RadioGroup<ProfileVisibility>(
          groupValue: value,
          onChanged:
              enabled
                  ? (newValue) {
                    if (newValue != null) {
                      onChanged(newValue);
                    }
                  }
                  : (_) {},
          child: Column(
            children:
                ProfileVisibility.values
                    .map(
                      (visibility) => RadioListTile<ProfileVisibility>(
                        value: visibility,
                        enabled: enabled,
                        selected: visibility == value,
                        title: Text(_labelFor(visibility)),
                        subtitle: Text(_descriptions[visibility]!),
                        contentPadding: EdgeInsets.zero,
                      ),
                    )
                    .toList(),
          ),
        ),
      ],
    );
  }

  static String _labelFor(ProfileVisibility visibility) {
    switch (visibility) {
      case ProfileVisibility.public:
        return 'Public';
      case ProfileVisibility.friendsOnly:
        return 'Friends only';
      case ProfileVisibility.private:
        return 'Private';
    }
  }
}
