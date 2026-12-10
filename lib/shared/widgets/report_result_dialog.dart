import 'package:flutter/material.dart';

import '../../core/constants/colors.dart';

Future<bool> runReportSubmissionFlow(
  BuildContext context, {
  required String contentType,
  required Future<void> Function() submit,
  required VoidCallback onSuccess,
}) async {
  while (context.mounted) {
    try {
      await submit();
    } catch (_) {
      if (!context.mounted) return false;
      final shouldRetry = await showReportFailureDialog(context);
      if (!shouldRetry) return false;
      continue;
    }

    if (!context.mounted) return false;
    final successDialog = showReportSuccessDialog(
      context,
      contentType: contentType,
    );
    onSuccess();
    await successDialog;
    return true;
  }
  return false;
}

Future<void> showReportSuccessDialog(
  BuildContext context, {
  required String contentType,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder:
        (dialogContext) => _ReportResultDialog(
          isSuccess: true,
          title: '$contentType Reported',
          message:
              'Thank you for helping keep Veryfyd safe.\n'
              'Your report has been submitted for review,\n'
              'and this ${contentType.toLowerCase()} has been removed\n'
              'from your view.',
          primaryLabel: 'Done',
          onPrimary: () => Navigator.of(dialogContext).pop(),
        ),
  );
}

Future<bool> showReportFailureDialog(BuildContext context) async {
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder:
            (dialogContext) => _ReportResultDialog(
              isSuccess: false,
              title: 'Unable to Submit Report',
              message:
                  "We couldn't submit your report\n"
                  'right now. Please try again.',
              primaryLabel: 'Try Again',
              secondaryLabel: 'Cancel',
              onPrimary: () => Navigator.of(dialogContext).pop(true),
              onSecondary: () => Navigator.of(dialogContext).pop(false),
            ),
      ) ??
      false;
}

class _ReportResultDialog extends StatelessWidget {
  const _ReportResultDialog({
    required this.isSuccess,
    required this.title,
    required this.message,
    required this.primaryLabel,
    required this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  final bool isSuccess;
  final String title;
  final String message;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final statusColor =
        isSuccess ? const Color(0xFF4EDFA6) : AppColors.errorColor(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 390),
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
        decoration: BoxDecoration(
          color: AppColors.getSurface(context),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.getDivider(context)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 30,
              offset: Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _StatusIcon(isSuccess: isSuccess, color: statusColor),
            const SizedBox(height: 24),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.getTextPrimary(context),
                fontSize: 21,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.getTextSecondary(context),
                fontSize: 15,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 28),
            Row(
              children: [
                if (secondaryLabel != null) ...[
                  Expanded(
                    child: _DialogButton(
                      label: secondaryLabel!,
                      onPressed: onSecondary!,
                      backgroundColor: AppColors.getCardSurface(context),
                      foregroundColor: AppColors.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: _DialogButton(
                    label: primaryLabel,
                    onPressed: onPrimary,
                    backgroundColor: AppColors.getPrimary(context),
                    foregroundColor: AppColors.getOnPrimary(context),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusIcon extends StatelessWidget {
  const _StatusIcon({required this.isSuccess, required this.color});

  final bool isSuccess;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 82,
      height: 82,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: color.withOpacity(0.35), blurRadius: 22)],
      ),
      alignment: Alignment.center,
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withOpacity(0.08),
          border: Border.all(color: color, width: 3),
        ),
        child: Icon(
          isSuccess ? Icons.check_rounded : Icons.priority_high_rounded,
          color: color,
          size: 40,
          weight: 700,
        ),
      ),
    );
  }
}

class _DialogButton extends StatelessWidget {
  const _DialogButton({
    required this.label,
    required this.onPressed,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final VoidCallback onPressed;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: backgroundColor,
          foregroundColor: foregroundColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
