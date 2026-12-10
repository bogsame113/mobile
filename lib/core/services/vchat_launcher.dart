import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens VChat first, then its platform-specific installer.
class VChatLauncher {
  static const androidPackage = 'com.veryfyd.veryfyd_chat';
  // Set to VChat's numeric App Store ID when building for iOS.
  static const iosAppStoreId = String.fromEnvironment('VCHAT_APP_STORE_ID');
  // Use VChat's public beta invitation until its App Store release.
  static const iosTestFlightUrl = String.fromEnvironment(
    'VCHAT_TESTFLIGHT_URL',
    defaultValue: 'https://testflight.apple.com/join/wb6P4Ffm',
  );

  static Future<bool> open(
    String? currentUserId, {
    String testFlightUrl = iosTestFlightUrl,
  }) async {
    final deepLink = Uri(
      scheme: 'veryfyd-messenger',
      host: 'open-chat',
      queryParameters: {'userId': '', 'currentUserId': currentUserId},
    );
    if (await _launch(deepLink)) return true;

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      if (await _launch(Uri.parse('market://details?id=$androidPackage'))) {
        return true;
      }
      return _launch(
        Uri.https('play.google.com', '/store/apps/details', {
          'id': androidPackage,
        }),
      );
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      final invitation = Uri.tryParse(testFlightUrl.trim());
      if (invitation != null &&
          invitation.scheme == 'https' &&
          invitation.host == 'testflight.apple.com' &&
          invitation.pathSegments.length == 2 &&
          invitation.pathSegments.first == 'join' &&
          invitation.pathSegments.last.isNotEmpty) {
        return _launch(invitation);
      }
      if (!RegExp(r'^\d+$').hasMatch(iosAppStoreId)) return false;
      if (await _launch(
        Uri.parse('itms-apps://itunes.apple.com/app/id$iosAppStoreId'),
      )) {
        return true;
      }
      return _launch(Uri.https('apps.apple.com', '/app/id$iosAppStoreId'));
    }
    return false;
  }

  static Future<bool> _launch(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
