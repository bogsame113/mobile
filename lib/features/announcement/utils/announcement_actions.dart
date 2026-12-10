import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/app_announcement.dart';
import '../pages/whats_new_page.dart';

/// What an announcement's button does: open its https link outside the app, or the "What's new" page.
/// Never throws.
Future<void> openAnnouncementAction(NavigatorState? navigator, AppAnnouncement a) async {
  try {
    if (a.actionDestination == 'url') {
      final uri = Uri.tryParse(a.actionUrl ?? '');
      if (uri != null && uri.scheme == 'https') await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (a.actionDestination == 'whats_new') {
      await navigator?.push(MaterialPageRoute<void>(builder: (_) => WhatsNewPage(announcement: a)));
    }
  } catch (_) {}
}
