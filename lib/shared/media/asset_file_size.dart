import 'dart:async';
import 'dart:collection';

import 'package:wechat_assets_picker/wechat_assets_picker.dart';

/// Reads how heavy a photo-library asset is without copying it.
///
/// The picker asks for every video tile it shows, so the lookups are bounded:
/// a few run at once, the answers are remembered (up to [maxEntries]), and a
/// lookup that does not answer in [timeout] gives up. Nothing here throws; an
/// unknown size is `null` and the video is simply not blocked by it.
class AssetFileSize {
  const AssetFileSize._();

  static const int maxEntries = 400;
  static const int maxConcurrent = 3;
  static const Duration timeout = Duration(seconds: 4);

  static final LinkedHashMap<String, int> _known = LinkedHashMap();
  static final Map<String, Future<int?>> _inFlight = {};
  static final Queue<Completer<void>> _waiters = Queue();
  static int _running = 0;

  /// Size in bytes of [asset], or `null` when it cannot be read.
  static Future<int?> of(AssetEntity asset) async {
    try {
      final id = asset.id;
      final known = _known[id];
      if (known != null) return known;
      final pending = _inFlight[id];
      if (pending != null) return await pending;

      final lookup = _lookup(asset);
      _inFlight[id] = lookup;
      try {
        return await lookup;
      } finally {
        _inFlight.remove(id);
      }
    } catch (_) {
      return null;
    }
  }

  static Future<int?> _lookup(AssetEntity asset) async {
    var acquired = false;
    try {
      await _acquire();
      acquired = true;
      final bytes = await asset.fileSize.timeout(timeout);
      if (bytes <= 0) return null;
      _remember(asset.id, bytes);
      return bytes;
    } catch (_) {
      return null;
    } finally {
      if (acquired) _release();
    }
  }

  static Future<void> _acquire() async {
    if (_running < maxConcurrent) {
      _running++;
      return;
    }
    final waiter = Completer<void>();
    _waiters.add(waiter);
    await waiter.future;
  }

  static void _release() {
    if (_waiters.isNotEmpty) {
      // Hand the slot straight to the next waiter.
      _waiters.removeFirst().complete();
    } else {
      _running--;
    }
  }

  static void _remember(String id, int bytes) {
    _known.remove(id);
    _known[id] = bytes;
    while (_known.length > maxEntries) {
      _known.remove(_known.keys.first);
    }
  }
}
