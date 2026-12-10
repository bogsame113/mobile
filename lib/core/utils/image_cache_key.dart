/// Query parameters Azure Storage adds to a shared-access-signature (SAS) URL.
const _sasParameters = <String>{
  'sv', 'ss', 'srt', 'sp', 'se', 'st', 'spr', 'sr', 'sig', 'sip', 'si',
  'skoid', 'sktid', 'skt', 'ske', 'sks', 'skv', 'saoid', 'suoid', 'scid',
  'sdd', 'rscc', 'rscd', 'rsce', 'rscl', 'rsct',
};

/// Cache key for a network image that does not change when the URL's signature does.
///
/// `/multimedia/get-image-url` returns a short-lived signed blob URL: its `se` (expiry) and
/// `sig` change on every call, so the same image gets a different URL each time. The image
/// cache keys on the full URL by default, so every new signature re-downloaded the same file.
/// Only the SAS parameters are dropped, and only when the URL carries both `sig` and `sv`
/// (an Azure SAS); any other query parameter stays in the key, so a URL whose query selects
/// the image, or carries a version, keeps a distinct key. Anything unparsable keeps its full URL.
String stableImageCacheKey(String url) {
  try {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority || !uri.hasQuery) {
      return url;
    }
    final parts = uri.query.split('&');
    String nameOf(String part) => part.split('=').first;
    final names = parts.map(nameOf).toSet();
    if (!names.contains('sig') || !names.contains('sv')) {
      return url;
    }
    final kept = parts
        .where((part) => part.isNotEmpty && !_sasParameters.contains(nameOf(part)))
        .toList();
    final base = '${uri.scheme}://${uri.authority}${uri.path}';
    return kept.isEmpty ? base : '$base?${kept.join('&')}';
  } catch (_) {
    return url;
  }
}
