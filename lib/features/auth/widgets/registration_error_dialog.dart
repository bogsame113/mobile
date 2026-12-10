import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';

class RegistrationErrorDialog extends StatelessWidget {
  final String errorMessage;

  const RegistrationErrorDialog({super.key, required this.errorMessage});

  @override
  Widget build(BuildContext context) {
    // Log the message being displayed for debugging

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
                    color: AppColors.error.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  padding: const EdgeInsets.all(6),
                  child: const Icon(Icons.error_outline, color: AppColors.error, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Registration Failed',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.getTextPrimary(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Display only the exact error message
            Text(
              errorMessage,
              style: TextStyle(fontSize: 14, color: AppColors.getTextSecondary(context)),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('OK'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
