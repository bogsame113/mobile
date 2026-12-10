import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Routes storage read URLs through the configured CDN domain.
class MediaUrl {
  static String get displayHost =>
      _host('MEDIA_CDN_HOST', 'dev-blob.veryfyd.com');
  static String get storageHost => _host(
    'MEDIA_STORAGE_HOST',
    'developerstoragebackend.blob.core.windows.net',
  );

  static String _host(String name, String fallback) {
    final value = dotenv.isInitialized ? dotenv.maybeGet(name)?.trim() : null;
    if (value == null || value.isEmpty) return fallback;
    final host = value.toLowerCase();
    final uri = Uri.tryParse('https://$host');
    if (uri == null ||
        uri.host != host ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        uri.path.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ArgumentError('$name must contain a hostname only.');
    }
    return host;
  }

  static String forDisplay(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.toLowerCase() != storageHost) return value;
    return uri.replace(scheme: 'https', host: displayHost).toString();
  }
}
