import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/colors.dart';
import '../../profile/repositories/profile_repository.dart';
import '../blocked_users_store.dart';

/// Sends the block request. Injectable so the flow can be widget-tested
/// without GetIt; production uses [ProfileRepository.blockUser].
typedef BlockUserRequest = Future<void> Function(String userId);

/// The App Review 1.2 block flow (ticket 2170): two confirmations, the block
/// request, then a success dialog. Returns `true` only once the server has
/// confirmed the block, by which point the user is in [BlockedUsersStore] and
/// every open list has dropped their content.
///
/// Callers check `canBlockAndReport` before calling, as every entry point
/// already does for Report.
Future<bool> showBlockUserFlow(
  BuildContext context, {
  required String userId,
  required String displayName,
  BlockUserRequest? blockRequest,
}) async {
  final name = displayName.trim().isEmpty ? 'this user' : displayName.trim();
  final request = blockRequest ?? ((String id) => ProfileRepository().blockUser(id));
  final errorColor = AppColors.errorColor(context);

  final wantsToBlock = await _showBlockDialog(
    context,
    _BlockDialog(
      icon: Icons.error_outline_rounded,
      accent: errorColor,
      title: 'Block $name?',
      message:
          '$name will be removed from your connections. They will no longer be able to interact with you through your connection.',
      cancelLabel: 'Cancel',
      confirmLabel: 'Block',
    ),
  );
  if (!wantsToBlock || !context.mounted) return false;

  final proceeds = await _showBlockDialog(
    context,
    _BlockDialog(
      icon: Icons.shield_outlined,
      accent: AppColors.getPrimary(context),
      title: 'Block $name?',
      message:
          'Blocking $name will hide their posts and comments from your view. You will no longer see their content while they remain blocked.',
      note: 'Their existing posts and comments will be immediately removed from your feed.',
      cancelLabel: 'Cancel',
      confirmLabel: 'Proceed with Blocking',
    ),
  );
  if (!proceeds || !context.mounted) return false;

  while (true) {
    final blocked = await _runWithProgress(context, () => request(userId));
    if (blocked) {
      // Hide as soon as the server confirmed, before the mounted check below,
      // so a block the server saved is never lost to a disposed caller.
      BlockedUsersStore.instance.add(userId);
      break;
    }
    if (!context.mounted) return false;

    final retry = await _showBlockDialog(
      context,
      _BlockDialog(
        icon: Icons.error_outline_rounded,
        accent: errorColor,
        title: "Couldn't block $name",
        message: 'Please try again.',
        cancelLabel: 'Cancel',
        confirmLabel: 'Try Again',
      ),
    );
    if (!retry || !context.mounted) return false;
  }
  if (!context.mounted) return false;

  await _showBlockDialog(
    context,
    _BlockDialog(
      icon: Icons.check_rounded,
      accent: const Color(0xFF58D05A),
      title: '$name Blocked',
      message:
          '$name has been blocked and their content has been removed from your view. You can manage blocked users in Connections → Blocked.',
      confirmLabel: 'Done',
    ),
  );
  return true;
}

Future<bool> _showBlockDialog(BuildContext context, _BlockDialog dialog) async {
  final confirmed = await showDialog<bool>(context: context, builder: (_) => dialog);
  return confirmed ?? false;
}

/// Runs [action] behind a non-dismissible spinner; `false` when it throws.
Future<bool> _runWithProgress(BuildContext context, Future<void> Function() action) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder:
          (_) => const PopScope(canPop: false, child: Center(child: CircularProgressIndicator())),
    ),
  );
  try {
    await action();
    return true;
  } catch (_) {
    return false;
  } finally {
    navigator.pop();
  }
}

/// One dialog shape for every step, styled like
/// `RegistrationCompleteDialog`. Pops `true` on confirm, `false` on cancel.
class _BlockDialog extends StatelessWidget {
  const _BlockDialog({
    required this.icon,
    required this.accent,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.note,
    this.cancelLabel,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String message;
  final String confirmLabel;
  final String? note;
  final String? cancelLabel;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.getPrimary(context);
    final confirmButton = ElevatedButton(
      onPressed: () => Navigator.of(context).pop(true),
      style: ElevatedButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: Colors.black,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 0,
      ),
      child: Text(
        confirmLabel,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.getCardSurface(context),
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withValues(alpha: 0.18),
              ),
              child: Icon(icon, size: 48, color: accent),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.5,
                color: AppColors.getTextSecondary(context),
              ),
            ),
            if (note != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: primary),
                ),
                child: Row(
                  children: [
                    Icon(Icons.groups_outlined, color: primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        note!,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.4,
                          color: AppColors.getTextPrimary(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            if (cancelLabel == null)
              SizedBox(width: double.infinity, child: confirmButton)
            else
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.getTextPrimary(context),
                        side: BorderSide(color: AppColors.getDivider(context)),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(
                        cancelLabel!,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: confirmButton),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
