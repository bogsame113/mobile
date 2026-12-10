import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/colors.dart';
import '../models/app_announcement.dart';
import '../services/announcement_coordinator.dart';
import '../utils/announcement_actions.dart';

/// The admin's live announcements at the top of the notifications page (the bell). Opening the page counts them as
/// seen (the bell's badge goes down). At most [collapsedCount] show until "Show all". Hidden when there are none.
class AnnouncementsSection extends StatefulWidget {
  const AnnouncementsSection({super.key, this.coordinator, this.collapsedCount = 2});

  final AnnouncementCoordinator? coordinator;
  final int collapsedCount;

  @override
  State<AnnouncementsSection> createState() => _AnnouncementsSectionState();
}

class _AnnouncementsSectionState extends State<AnnouncementsSection> {
  late final AnnouncementCoordinator _coordinator = widget.coordinator ?? AnnouncementCoordinator.shared;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    await _coordinator.refreshList();
    // the page is open and shows what is there: it counts as seen
    await _coordinator.markBellSeen();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<AppAnnouncement>>(
      valueListenable: _coordinator.bell,
      builder: (context, items, _) {
        if (items.isEmpty) return const SizedBox.shrink();
        final shown = _expanded ? items : items.take(widget.collapsedCount).toList();
        return Container(
          key: const Key('announcements_section'),
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          color: AppColors.getSurface(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final a in shown) _Card(announcement: a, onClose: () => unawaited(_coordinator.dismissFromBell(a.key))),
              if (items.length > widget.collapsedCount)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const Key('announcements_toggle'),
                    onPressed: () => setState(() => _expanded = !_expanded),
                    child: Text(
                      _expanded ? 'Show less' : 'Show all (${items.length})',
                      style: TextStyle(color: AppColors.getPrimary(context), fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.announcement, required this.onClose});

  final AppAnnouncement announcement;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.getPrimary(context);
    final date = announcement.publishedAt;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: primary.withValues(alpha: .45)),
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 40, 14),
            child: _content(context, primary, date),
          ),
          Positioned(
            right: 2,
            top: 2,
            child: IconButton(
              key: Key('announcement_dismiss_${announcement.id}'),
              tooltip: 'Close',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close, size: 20, color: AppColors.getTextSecondary(context)),
              onPressed: onClose,
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, Color primary, DateTime? date) {
    return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: primary.withValues(alpha: .18), shape: BoxShape.circle),
            child: Icon(Icons.campaign, color: primary, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('ANNOUNCEMENT', style: TextStyle(color: primary, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .8)),
                    if (date != null) ...[
                      const SizedBox(width: 8),
                      Text(DateFormat.MMMd().format(date), style: TextStyle(color: AppColors.getTextHint(context), fontSize: 11)),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  announcement.title,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.getTextPrimary(context)),
                ),
                if (announcement.message.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    announcement.message,
                    style: TextStyle(fontSize: 14, height: 1.3, color: AppColors.getTextSecondary(context)),
                  ),
                ],
                if (announcement.hasAction) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 36,
                    child: FilledButton(
                      key: Key('announcement_action_${announcement.id}'),
                      style: FilledButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: AppColors.getOnPrimary(context),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => openAnnouncementAction(Navigator.maybeOf(context), announcement),
                      child: Text(announcement.actionLabel!, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
  }
}
