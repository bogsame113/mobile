import 'package:shared_preferences/shared_preferences.dart';

/// Switches that can turn a background feature off without a new release.
///
/// Every flag is on by default. A flag is turned off by [set] (persisted on
/// the phone) or by [applyRemote], which is where a remote configuration
/// response belongs once the backend serves one. Reading a flag never throws
/// and never waits.
class RuntimeFlags {
  RuntimeFlags._();

  /// The pending connection request stream.
  static const String connectionStream = 'connection_stream';

  /// The realtime notification stream (bell counter and in-app banner).
  static const String notificationStream = 'notification_stream';

  /// Saving the start of upcoming videos ahead of time.
  static const String videoPrefetch = 'video_prefetch';

  /// Asking the server again while a video is still being prepared.
  static const String playbackPoll = 'playback_poll';

  /// Reloading the Invite Friends screen every 30 seconds while it is open.
  static const String invitedUsersPoll = 'invited_users_poll';

  /// Asking the server for the admin's announcements when the app opens.
  static const String announcements = 'announcements';

  /// Counting janky frames per screen for Firebase Performance.
  static const String frameTelemetry = 'frame_telemetry';

  /// Checking the face position live on the video selfie camera.
  static const String faceGuide = 'face_guide';

  static const String _prefix = 'runtime_flag_';

  static final Map<String, bool> _values = <String, bool>{};

  static bool isEnabled(String flag) => _values[flag] ?? true;

  /// Reads the saved flags. Best effort: on any trouble the defaults stay.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        if (!key.startsWith(_prefix)) continue;
        final value = prefs.getBool(key);
        if (value != null) _values[key.substring(_prefix.length)] = value;
      }
    } catch (_) {}
  }

  static Future<void> set(String flag, bool enabled) async {
    _values[flag] = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('$_prefix$flag', enabled);
    } catch (_) {}
  }

  /// Applies a `{flag: bool}` map from a remote source. Unknown keys and
  /// values that are not booleans are ignored.
  static Future<void> applyRemote(Map<String, dynamic> flags) async {
    for (final entry in flags.entries) {
      final value = entry.value;
      if (value is bool) await set(entry.key, value);
    }
  }

  static void resetForTesting() => _values.clear();
}
