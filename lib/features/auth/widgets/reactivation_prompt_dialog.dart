import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';

/// Offered when correct credentials belong to a deactivated account. Accepting
/// pops `true`; declining (button or barrier) pops `false`/`null`. The dialog
/// holds no token — the caller keeps the single-use reactivation token and only
/// acts on an accept.
class ReactivationPromptDialog extends StatelessWidget {
  final String message;

  const ReactivationPromptDialog({super.key, required this.message});

  /// Shows the prompt and resolves to `true` only when the user chose to
  /// reactivate. A dismissed or declined prompt resolves to `false`.
  static Future<bool> show(BuildContext context, {required String message}) async {
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => ReactivationPromptDialog(message: message),
    );
    return accepted ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: AppColors.getCardSurface(context),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.getPrimary(context).withAlpha(26),
                    shape: BoxShape.circle,
                  ),
                  padding: const EdgeInsets.all(6),
                  child: Icon(
                    Icons.restore,
                    color: AppColors.getPrimary(context),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Welcome back',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              message,
              style: TextStyle(fontSize: 14, color: AppColors.getTextSecondary(context)),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(
                    'Not now',
                    style: TextStyle(color: AppColors.getTextSecondary(context)),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  style: AppButtonStyles.primary(context),
                  child: const Text('Reactivate my account'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
