import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/colors.dart';
import '../models/app_announcement.dart';

/// "What's new": where an announcement's button leads when the admin chose that destination.
class WhatsNewPage extends StatelessWidget {
  const WhatsNewPage({super.key, required this.announcement});

  final AppAnnouncement announcement;

  @override
  Widget build(BuildContext context) {
    final date = announcement.publishedAt;
    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(
        title: const Text("What's new"),
        backgroundColor: AppColors.getBackground(context),
        foregroundColor: AppColors.getTextPrimary(context),
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.getPrimary(context).withValues(alpha: .18), shape: BoxShape.circle),
            child: Icon(Icons.campaign, color: AppColors.getPrimary(context), size: 32),
          ),
          const SizedBox(height: 18),
          Text(
            announcement.title,
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.getTextPrimary(context)),
          ),
          if (date != null) ...[
            const SizedBox(height: 4),
            Text(DateFormat.yMMMd().format(date), style: TextStyle(color: AppColors.getTextHint(context))),
          ],
          const SizedBox(height: 14),
          Text(
            announcement.message,
            style: TextStyle(fontSize: 17, height: 1.45, color: AppColors.getTextSecondary(context)),
          ),
        ],
      ),
    );
  }
}
