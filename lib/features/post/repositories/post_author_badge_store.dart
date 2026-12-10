import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart'
    show kClientAppHeaderName, kClientAppHeaderValue;
import 'package:veryfyd/core/config/environment.dart';

typedef BadgeLoader = Future<Map<String, bool>> Function(List<String> ids);

class _BadgeEntry {
  const _BadgeEntry(this.value, this.expires);
  final bool? value;
  final DateTime expires;
}

/// Batches missing author flags without blocking posts or changing the session.
class PostAuthorBadgeStore extends ChangeNotifier {
  PostAuthorBadgeStore({BadgeLoader? loader, DateTime Function()? now})
    : _loader = loader ?? _load,
      _now = now ?? DateTime.now;
  static final instance = PostAuthorBadgeStore();
  final BadgeLoader _loader;
  final DateTime Function() _now;
  final _cache = <String, _BadgeEntry>{};
  final _pending = <String>{};
  final _inFlight = <String>{};
  bool _scheduled = false;
  bool _busy = false;
  bool _disposed = false;

  bool? badgeFor(String id) {
    final entry = _cache[id];
    return entry != null && entry.expires.isAfter(_now()) ? entry.value : null;
  }

  void request(String id) {
    if (_disposed || id.trim().isEmpty || _inFlight.contains(id)) return;
    final cached = _cache[id];
    if (cached != null && cached.expires.isAfter(_now())) return;
    if (_pending.length >= 256) return;
    _pending.add(id);
    _schedule();
  }

  void _schedule() {
    if (_busy || _scheduled || _disposed || _pending.isEmpty) return;
    _scheduled = true;
    scheduleMicrotask(_flush);
  }

  Future<void> _flush() async {
    _scheduled = false;
    if (_disposed || _busy || _pending.isEmpty) return;
    _busy = true;
    final ids = _pending.take(50).toList(growable: false);
    _pending.removeAll(ids);
    _inFlight.addAll(ids);
    Map<String, bool> result = {};
    try {
      result = await _loader(ids);
    } catch (_) {
      // A cosmetic lookup failure must not prevent posts from displaying.
    }
    if (!_disposed) {
      for (final id in ids) {
        final value = result[id];
        _cache.remove(id);
        _cache[id] = _BadgeEntry(
          value,
          _now().add(
            value == null
                ? const Duration(seconds: 10)
                : const Duration(minutes: 2),
          ),
        );
      }
      while (_cache.length > 256) {
        _cache.remove(_cache.keys.first);
      }
      notifyListeners();
    }
    _inFlight.removeAll(ids);
    _busy = false;
    _schedule();
  }

  static Future<Map<String, bool>> _load(List<String> ids) async {
    if (!Environment.isInitialized) return {};
    var base = Environment.instance.apiBaseUrl.replaceFirst(RegExp(r'/+$'), '');
    if (!RegExp(r'/v\d+$').hasMatch(base)) base = '$base/v1';
    final preferences = await SharedPreferences.getInstance();
    final token = preferences.getString('access_token')?.trim() ?? '';
    // This client deliberately has no session-expiry callbacks or retries:
    // badge lookup failures cannot clear tokens or redirect users to login.
    final client = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
        sendTimeout: const Duration(seconds: 5),
        headers: {
          kClientAppHeaderName: kClientAppHeaderValue,
          if (token.isNotEmpty) 'Cookie': 'access_token=$token',
        },
      ),
    );
    try {
      final response = await client.post(
        '$base/profile/admin/users',
        data: {'userIds': ids},
      );
      final data =
          response.data is String ? jsonDecode(response.data) : response.data;
      final users = data is Map ? data['users'] : null;
      final badges = <String, bool>{};
      if (users is List) {
        for (final user in users) {
          if (user is! Map) continue;
          final id = user['id'];
          final profile = user['profile'];
          if (id is String &&
              ids.contains(id) &&
              profile is Map &&
              profile['hasBadge'] is bool) {
            badges[id] = profile['hasBadge'] as bool;
          }
        }
      }
      return badges;
    } finally {
      client.close(force: true);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pending.clear();
    super.dispose();
  }
}
