import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/profile/models/founding_member_badge.dart';

/// Keeps the founding badge beside the author while the name can truncate.
class PostAuthorName extends StatelessWidget {
  const PostAuthorName({
    super.key,
    required this.name,
    required this.hasBadge,
    this.authorId,
  });

  final Widget name;
  final bool hasBadge;
  final String? authorId;

  void _showBadge(BuildContext context) {
    showDialog<void>(
      context: context,
      builder:
          (dialogContext) => Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Stack(
                children: [
                  AspectRatio(
                    aspectRatio: 1422 / 1106,
                    child: Image.asset(
                      FoundingMemberBadge.assetPath,
                      fit: BoxFit.contain,
                      semanticLabel: 'Founding 500 badge, member since 2026',
                    ),
                  ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: IconButton.filled(
                      tooltip: 'Close badge preview',
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ],
              ),
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewer = context.watch<UserProvider?>()?.user;
    final matchesViewer =
        authorId?.isNotEmpty == true && authorId == viewer?.id;
    // Own profile: a fresh UserProvider value overrides a stale feed snapshot.
    if (matchesViewer && viewer?.profile?.hasBadge == true) {
      return _buildName(context, true);
    }
    return _buildName(context, hasBadge);
  }

  Widget _buildName(BuildContext context, bool showBadge) {
    if (!showBadge) return name;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: name),
        const SizedBox(width: 6),
        Semantics(
          label: 'View Founding 500 badge',
          button: true,
          child: InkWell(
            onTap: () => _showBadge(context),
            borderRadius: BorderRadius.circular(4),
            child: Image.asset(
              FoundingMemberBadge.assetPath,
              width: 40,
              height: 28,
              cacheWidth: 120,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
            ),
          ),
        ),
      ],
    );
  }
}
