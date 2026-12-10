import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';

class RecentSearchesService {
  static const String _key = SessionCleanup.recentSearchesKey;
  static const int _maxEntries = 15;

  Future<List<String>> getRecentSearches() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      final decoded = jsonDecode(raw) as List;
      return decoded.cast<String>();
    } catch (_) {
      return [];
    }
  }

  Future<void> addSearch(String term) async {
    final trimmed = term.trim();
    if (trimmed.isEmpty) return;
    final searches = await getRecentSearches();
    searches.remove(trimmed);
    searches.insert(0, trimmed);
    if (searches.length > _maxEntries) {
      searches.removeRange(_maxEntries, searches.length);
    }
    await _save(searches);
  }

  Future<void> removeSearch(String term) async {
    final searches = await getRecentSearches();
    searches.remove(term);
    await _save(searches);
  }

  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }

  Future<void> _save(List<String> searches) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(searches));
  }
}
