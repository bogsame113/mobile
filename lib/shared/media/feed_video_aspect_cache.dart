import 'dart:collection';

/// The shape (width over height) of videos the feed has played, by media id.
///
/// A post card sizes its media block from the shape in the post data. When the
/// data does not give one, the block starts in a standard frame and takes the
/// video's own shape once the player knows it; remembering it here means the
/// block is already that shape when the card is built again (scrolling back,
/// a refresh), so it does not resize every time.
class FeedVideoAspectCache {
  FeedVideoAspectCache._();

  static const int maxEntries = 500;

  static final LinkedHashMap<String, double> _aspects =
      LinkedHashMap<String, double>();

  static double? get(String mediaId) => _aspects[mediaId];

  static void put(String mediaId, double aspect) {
    if (mediaId.isEmpty || !aspect.isFinite || aspect <= 0) return;
    _aspects
      ..remove(mediaId)
      ..[mediaId] = aspect;
    while (_aspects.length > maxEntries) {
      _aspects.remove(_aspects.keys.first);
    }
  }

  static void clear() => _aspects.clear();
}
