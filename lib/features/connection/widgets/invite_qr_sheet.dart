import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/constants/colors.dart';
import '../services/invite_qr_service.dart';

/// Bottom sheet that renders an invite [url] as a QR code, with actions to
/// save it to the photo gallery or open the OS share sheet.
///
/// The QR itself is always dark-on-light (fixed by [InviteQrService]/
/// [QrImageView]) for scan reliability; the surrounding chrome follows the
/// app theme via [AppColors].
class InviteQrSheet extends StatelessWidget {
  InviteQrSheet({super.key, required this.url, InviteQrService? service})
      : service = service ?? InviteQrService();

  final String url;
  final InviteQrService service;

  /// Shows the sheet as a modal bottom sheet.
  static void show(
    BuildContext context, {
    required String url,
    InviteQrService? service,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => InviteQrSheet(url: url, service: service),
    );
  }

  Future<void> _saveImage(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    var saved = false;
    try {
      saved = await service.saveToGallery(url);
    } catch (_) {
      // saved stays false; failure snackbar shown below.
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          saved ? 'QR code saved to Photos' : 'Couldn\'t save QR code',
        ),
      ),
    );
  }

  Future<void> _share(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await service.shareImage(url);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Couldn\'t share QR code')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Invite QR code',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              color: Colors.white,
              child: QrImageView(
                // Keyed by the encoded url: qr_flutter keeps `data` private,
                // so tests can't read it back off the widget directly — the
                // key gives them an observable, still-correct proxy for it.
                key: ValueKey('invite-qr-$url'),
                data: url,
                version: QrVersions.auto,
                size: 220,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Anyone who scans this joins the community.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.getTextSecondary(context),
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _saveImage(context),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Save image'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _share(context),
                    icon: const Icon(Icons.ios_share_rounded, size: 18),
                    label: const Text('Share'),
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
