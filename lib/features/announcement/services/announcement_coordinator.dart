import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/runtime_flags.dart';
import '../models/app_announcement.dart';
import '../repositories/announcement_repository.dart';

/// Decides which admin announcement to show now, and keeps the list the notifications page (the bell) shows.
///
/// Request budget: one GET when the signed-in app opens, and at most one more per [minInterval] when it comes back to
/// the foreground. No timer, no stream, no poll. [RuntimeFlags.announcements] turns it off without a release.
/// Best effort: any failure means "nothing to show".
class AnnouncementCoordinator {
  AnnouncementCoordinator({
    required this.fetch,
    required this.platform,
    required this.version,
    DateTime Function()? now,
    this.minInterval = const Duration(minutes: 15),
  }) : _now = now ?? DateTime.now;

  /// The one the app uses: the alert host and the notifications page share it (and so its last answer).
  static AnnouncementCoordinator get shared => _shared ??= AnnouncementCoordinator.live();
  static AnnouncementCoordinator? _shared;

  /// The coordinator the app uses.
  factory AnnouncementCoordinator.live() {
    AnnouncementRepository? repository;
    return AnnouncementCoordinator(
      fetch: (platform, version) => (repository ??= AnnouncementRepository()).active(platform: platform, version: version),
      platform: () => Platform.isIOS ? 'ios' : 'android',
      version: () async => (await PackageInfo.fromPlatform()).version,
    );
  }

  static const seenKey = 'announcement_seen_ids';

  /// Announcements the person has already looked at in the notifications page (the bell).
  static const bellSeenKey = 'announcement_bell_seen_ids';

  /// Announcements the person closed in the notifications page (the X on the card): hidden there from now on, on this phone.
  static const bellDismissedKey = 'announcement_bell_dismissed_ids';
  static const _maxSeen = 100;

  final Future<List<AppAnnouncement>> Function(String platform, String version) fetch;
  final String Function() platform;
  final Future<String> Function() version;
  final Duration minInterval;
  final DateTime Function() _now;

  final Set<String> _shownThisSession = <String>{};
  DateTime? _lastCheck;
  bool _checking = false;

  /// What the admin has live for this phone, as of the last answer. The notifications page shows it.
  final ValueNotifier<List<AppAnnouncement>> active = ValueNotifier<List<AppAnnouncement>>(const []);

  /// What the notifications page shows: [active] without the ones the person closed there.
  final ValueNotifier<List<AppAnnouncement>> bell = ValueNotifier<List<AppAnnouncement>>(const []);

  /// How many of [bell] the person has not yet seen: added to the bell's badge.
  final ValueNotifier<int> unseen = ValueNotifier<int>(0);

  DateTime? _listAt;
  Future<List<AppAnnouncement>>? _inFlight;

  /// One request at a time, shared by whoever asks (the alert check and the notifications page).
  Future<List<AppAnnouncement>> _load() {
    return _inFlight ??= () async {
      try {
        final items = await fetch(platform(), await version());
        _listAt = _now();
        await _publish(items);
        return items;
      } finally {
        _inFlight = null;
      }
    }();
  }

  Future<void> _publish(List<AppAnnouncement> items) async {
    active.value = List.unmodifiable(items);
    await _refreshBell();
  }

  Future<void> _refreshBell() async {
    final dismissed = await _loadIds(bellDismissedKey);
    final seen = await _loadBellSeen();
    final visible = active.value.where((a) => !dismissed.contains(a.key)).toList();
    bell.value = List.unmodifiable(visible);
    unseen.value = visible.where((a) => !seen.contains(a.key)).length;
  }

  /// The X on a card of the notifications page: it is not shown there again (the admin's copy is untouched).
  /// [key] is [AppAnnouncement.key]: a republished announcement has a new key, so it shows again.
  Future<void> dismissFromBell(String key) async {
    try {
      final dismissed = await _loadIds(bellDismissedKey);
      dismissed.remove(key);
      dismissed.add(key);
      await _saveIds(bellDismissedKey, dismissed);
    } catch (_) {}
    await _refreshBell();
  }

  /// For the notifications page: the list, from the last answer when it is under [maxAge] old, else asked again.
  /// Never throws; on any trouble the list stays as it was.
  Future<void> refreshList({Duration maxAge = const Duration(seconds: 60)}) async {
    if (!RuntimeFlags.isEnabled(RuntimeFlags.announcements)) return;
    final at = _listAt;
    if (at != null && _now().difference(at) < maxAge) return;
    try {
      await _load();
    } catch (_) {}
  }

  /// The notifications page is open: what is in the list counts as seen.
  Future<void> markBellSeen() async {
    try {
      final seen = await _loadBellSeen();
      for (final a in bell.value) {
        seen.remove(a.key);
        seen.add(a.key);
      }
      await _saveIds(bellSeenKey, seen);
      unseen.value = 0;
    } catch (_) {}
  }

  Future<Set<String>> _loadBellSeen() => _loadIds(bellSeenKey);

  Future<Set<String>> _loadIds(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(key) ?? <String>[]).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  /// Keeps the newest [_maxSeen] ids (the set is in insertion order).
  Future<void> _saveIds(String key, Set<String> ids) async {
    final kept = ids.length > _maxSeen ? ids.skip(ids.length - _maxSeen).toList() : ids.toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(key, kept);
  }

  /// The announcement to show now, or null. [force]: a new sign-in, not the usual coming back to the app.
  Future<AppAnnouncement?> next({bool force = false}) async {
    if (!RuntimeFlags.isEnabled(RuntimeFlags.announcements) || _checking) return null;
    final now = _now();
    final last = _lastCheck;
    if (!force && last != null && now.difference(last) < minInterval) return null;
    _checking = true;
    _lastCheck = now;
    try {
      final items = await _load();
      final seen = await _loadSeen();
      for (final a in items) {
        if (_shownThisSession.contains(a.key)) continue;
        if (a.showOnce && seen.contains(a.key)) continue;
        return a;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      _checking = false;
    }
  }

  /// It is on the screen: never again in this session, and with `showOnce` never again on this phone.
  Future<void> markShown(AppAnnouncement a) async {
    _shownThisSession.add(a.key);
    if (!a.showOnce) return;
    try {
      final seen = await _loadSeen();
      seen.remove(a.key);
      seen.add(a.key);
      final kept = seen.length > _maxSeen ? seen.skip(seen.length - _maxSeen).toList() : seen.toList();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(seenKey, kept);
    } catch (_) {}
  }

  Future<List<String>> _loadSeenList() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(seenKey) ?? <String>[];
  }

  Future<Set<String>> _loadSeen() async {
    try {
      return (await _loadSeenList()).toSet();
    } catch (_) {
      return <String>{};
    }
  }
}
