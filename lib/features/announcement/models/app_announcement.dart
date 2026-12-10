/// An alert the admin wrote for the app (admin-service `GET /v1/admin/announcements/active`).
class AppAnnouncement {
  const AppAnnouncement({
    required this.id,
    required this.title,
    required this.message,
    required this.showOnce,
    required this.actionDestination,
    this.actionLabel,
    this.actionUrl,
    this.publishedAt,
    this.revision = 1,
  });

  final String id;
  final String title;
  final String message;

  /// Shown to a phone only once (the id is remembered); false = once per time the app is opened.
  final bool showOnce;

  /// `none`, `whats_new` or `url`.
  final String actionDestination;
  final String? actionLabel;

  /// An https address, only for `url`.
  final String? actionUrl;
  final DateTime? publishedAt;

  /// 1, then +1 each time the admin republishes it.
  final int revision;

  /// What the phone remembers it by (seen, closed): the id, plus the revision once it was republished. A republished
  /// announcement has a new key, so it shows again to people who saw the earlier one. Revision 1 keeps the plain id,
  /// so what was remembered before this existed still counts.
  String get key => revision > 1 ? '$id#$revision' : id;

  /// The alert has a button besides "Got it".
  bool get hasAction => actionDestination != 'none' && (actionLabel ?? '').isNotEmpty;

  /// Null when the row is not usable (no id or nothing to say): such a row is skipped, never shown half empty.
  static AppAnnouncement? tryParse(Object? raw) {
    if (raw is! Map) return null;
    String? text(String key) {
      final value = raw[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    final id = text('id');
    final title = text('title');
    if (id == null || title == null) return null;
    final destination = text('action_destination') ?? 'none';
    final url = text('action_url');
    final safeDestination = destination == 'url' && !(url ?? '').toLowerCase().startsWith('https://')
        ? 'none'
        : (const {'none', 'whats_new', 'url'}.contains(destination) ? destination : 'none');
    final published = text('published_at');
    return AppAnnouncement(
      id: id,
      title: title,
      message: text('message') ?? '',
      showOnce: raw['show_once'] != false,
      actionDestination: safeDestination,
      actionLabel: safeDestination == 'none' ? null : text('action_label'),
      actionUrl: safeDestination == 'url' ? url : null,
      publishedAt: published == null ? null : DateTime.tryParse(published)?.toLocal(),
      revision: raw['revision'] is num ? (raw['revision'] as num).toInt().clamp(1, 1000000) : 1,
    );
  }
}
