import 'package:shared_preferences/shared_preferences.dart';
import '../api/api_client.dart';

typedef IsAuthRoute = bool Function();

/// Reports genuine user interaction to the backend so the server can track
/// idle time. Throttled so at most one ping is sent per [throttle] window:
/// the server only records the time (it ends no session over it), so one ping
/// every five minutes is as good as one every minute.
class SessionActivityService {
  final ApiClient _apiClient;
  final DateTime Function() _now;
  final IsAuthRoute _isAuthRoute;
  final Duration throttle;

  DateTime? _lastPingAt;

  SessionActivityService({
    required ApiClient apiClient,
    DateTime Function()? now,
    IsAuthRoute? isAuthRoute,
    this.throttle = const Duration(minutes: 5),
  }) : _apiClient = apiClient,
       _now = now ?? DateTime.now,
       _isAuthRoute = isAuthRoute ?? (() => false);

  Future<void> recordInteraction() async {
    final now = _now();
    if (_lastPingAt != null && now.difference(_lastPingAt!) < throttle) {
      return;
    }
    if (_isAuthRoute()) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('access_token');
    if (token == null || token.isEmpty) {
      return;
    }
    _lastPingAt = now;
    try {
      await _apiClient.post('/auth/activity');
    } catch (_) {
      // Best-effort: a failed ping must never crash the app or force a logout.
    }
  }
}
