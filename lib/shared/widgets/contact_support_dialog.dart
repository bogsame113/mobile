import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/colors.dart';

const supportEmail = 'support@veryfyd.com';

typedef SupportUrlLauncher = Future<bool> Function(Uri uri);

Future<void> showContactSupportDialog(
  BuildContext context, {
  SupportUrlLauncher? launchUrlOverride,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _ContactSupportDialog(launchUrlOverride: launchUrlOverride),
  );
}

class _ContactSupportDialog extends StatelessWidget {
  const _ContactSupportDialog({this.launchUrlOverride});

  final SupportUrlLauncher? launchUrlOverride;

  Future<bool> _launch(Uri uri) => launchUrlOverride?.call(uri) ?? launchUrl(uri);

  Future<bool> _copyEmail() async {
    try {
      await Clipboard.setData(const ClipboardData(text: supportEmail));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _copyFromDialog(BuildContext context) async {
    final copied = await _copyEmail();
    if (!context.mounted) return;

    if (!copied) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't copy the support email. Please copy it manually.")),
      );
      return;
    }

    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Support email copied.')));
  }

  Future<void> _emailSupport(BuildContext context) async {
    var launched = false;
    try {
      launched = await _launch(
        Uri(scheme: 'mailto', path: supportEmail, queryParameters: const {'subject': 'Veryfyd support request'}),
      );
    } catch (_) {
      // Some platforms throw instead of returning false when no mail app exists.
    }
    if (!context.mounted || launched) return;

    await showDialog<void>(
      context: context,
      builder:
          (fallbackContext) => AlertDialog(
            backgroundColor: AppColors.getCardSurface(fallbackContext),
            title: Text('No email app available', style: TextStyle(color: AppColors.getTextPrimary(fallbackContext))),
            content: const Text('Copy $supportEmail and paste it into your preferred email service.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(fallbackContext), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  final copied = await _copyEmail();
                  if (!fallbackContext.mounted || !context.mounted) return;

                  if (!copied) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text("Couldn't copy the support email. Please copy it manually.")),
                    );
                    return;
                  }

                  Navigator.pop(fallbackContext);
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Support email copied.')),
                  );
                },
                child: const Text('Copy support email'),
              ),
            ],
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.getCardSurface(context),
      title: Text('Contact Support', style: TextStyle(color: AppColors.getTextPrimary(context))),
      content: Text(
        'Email our support team at $supportEmail.',
        style: TextStyle(color: AppColors.getTextSecondary(context)),
      ),
      actions: [
        TextButton(onPressed: () => _copyFromDialog(context), child: const Text('Copy support email')),
        FilledButton(onPressed: () => _emailSupport(context), child: const Text('Email support')),
      ],
    );
  }
}
