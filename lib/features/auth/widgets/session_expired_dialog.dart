import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';

class SessionExpiredDialog extends StatelessWidget {
  final String title;
  final String message;

  const SessionExpiredDialog({
    super.key,
    this.title = 'Session Expired',
    this.message = 'Your session has expired. Please log in again.',
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.timer_off, size: 48, color: AppColors.error),
            const SizedBox(height: 16),
            Text(
              title,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: AppColors.getTextSecondary(context)),
            ),
            const SizedBox(height: 24),
            ElevatedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK')),
          ],
        ),
      ),
    );
  }
}
