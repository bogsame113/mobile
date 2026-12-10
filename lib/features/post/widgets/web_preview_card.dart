import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as parser;
import 'package:http/http.dart' as http;
import 'package:cached_network_image/cached_network_image.dart';

/// What a link preview shows, read from the linked page.
class _Preview {
  const _Preview({this.title, this.description, this.imageUrl});

  final String? title;
  final String? description;
  final String? imageUrl;
}

@visibleForTesting
void clearWebPreviewCache() => _WebPreviewCardState._previews.clear();

class WebPreviewCard extends StatefulWidget {
  final String url;
  final VoidCallback onTap;
  final bool showMiniWebView;

  const WebPreviewCard({
    super.key,
    required this.url,
    required this.onTap,
    this.showMiniWebView = false,
  });

  @override
  State<WebPreviewCard> createState() => _WebPreviewCardState();
}

class _WebPreviewCardState extends State<WebPreviewCard> {
  // One fetch per link, shared by every card that shows it: the feed mounts a
  // card again each time it scrolls back into view, and each mount used to ask
  // the linked page again. Previews are stable, so nothing expires; past
  // [_maxPreviews] links the oldest goes first.
  static const int _maxPreviews = 200;
  static final Map<String, Future<_Preview>> _previews =
      <String, Future<_Preview>>{};

  String? _title;
  String? _description;
  String? _imageUrl;
  bool _isLoading = true;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _loadCardContent();
  }

  @override
  void didUpdateWidget(covariant WebPreviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.showMiniWebView != widget.showMiniWebView) {
      setState(() {
        _title = null;
        _description = null;
        _imageUrl = null;
        _isLoading = true;
        _hasError = false;
      });
      _loadCardContent();
    }
  }

  Uri? _parsePreviewUri() {
    final trimmed = widget.url.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    final normalizedUrl =
        trimmed.startsWith('http://') || trimmed.startsWith('https://')
            ? trimmed
            : 'https://$trimmed';

    final uri = Uri.tryParse(normalizedUrl);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      return null;
    }

    return uri;
  }

  Future<void> _loadCardContent() async {
    if (widget.showMiniWebView) {
      _isLoading = false;
      _hasError = false;
      return;
    }
    await _fetchPreview();
  }

  Future<void> _fetchPreview() async {
    final uri = _parsePreviewUri();
    if (uri == null) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _isLoading = false;
        });
      }
      return;
    }

    try {
      final preview = await _previewOf(uri);
      if (mounted) {
        setState(() {
          _title = preview.title;
          _description = preview.description;
          _imageUrl = preview.imageUrl;
          _hasError = false;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _isLoading = false;
        });
      }
    }
  }

  /// The preview of [uri]: downloaded once, then shared. A failed download is
  /// not kept, so the next mount tries again.
  Future<_Preview> _previewOf(Uri uri) {
    final key = uri.toString();
    final known = _previews[key];
    if (known != null) return known;

    final download = _downloadPreview(uri);
    _previews[key] = download;
    if (_previews.length > _maxPreviews) {
      _previews.remove(_previews.keys.first);
    }
    download.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_previews[key], download)) _previews.remove(key);
      },
    );
    return download;
  }

  Future<_Preview> _downloadPreview(Uri uri) async {
    final request = http.get(
      uri,
      headers: const {
        'User-Agent':
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36'
            ' (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
        'Accept-Language': 'en-US,en;q=0.9',
      },
    );
    // A page that never answers must not keep every card of the link waiting;
    // the failed download is dropped, so the next mount tries again.
    final response = await request.timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw Exception('Link preview unavailable (${response.statusCode}).');
    }

    final document = parser.parse(response.body);
    final extractedTitle = _extractMetaContent(document, const [
      'meta[property="og:title"]',
      'meta[name="twitter:title"]',
      'meta[name="title"]',
    ]);
    final extractedDescription = _extractMetaContent(document, const [
      'meta[property="og:description"]',
      'meta[name="twitter:description"]',
      'meta[name="description"]',
    ]);
    final extractedImage = _resolveResourceUrl(
      uri,
      _extractMetaContent(document, const [
        'meta[property="og:image"]',
        'meta[property="og:image:url"]',
        'meta[name="twitter:image"]',
        'meta[name="twitter:image:src"]',
      ]),
    );
    final fallbackImage = _extractFirstImageFromDocument(uri, document);
    final titleFromDocument = document.querySelector('title')?.text.trim();

    return _Preview(
      title: extractedTitle ?? titleFromDocument,
      description: extractedDescription,
      imageUrl: extractedImage ?? fallbackImage,
    );
  }

  String? _extractMetaContent(dom.Document document, List<String> selectors) {
    for (final selector in selectors) {
      final value = document.querySelector(selector)?.attributes['content'];
      if (value != null && value.trim().isNotEmpty) {
        return value.trim();
      }
    }
    return null;
  }

  String? _resolveResourceUrl(Uri baseUri, String? rawUrl) {
    final candidate = rawUrl?.trim();
    if (candidate == null || candidate.isEmpty) {
      return null;
    }
    if (candidate.startsWith('data:')) {
      return null;
    }
    if (candidate.startsWith('//')) {
      return '${baseUri.scheme}:$candidate';
    }

    final parsed = Uri.tryParse(candidate);
    if (parsed == null) {
      return null;
    }
    if (parsed.hasScheme && parsed.hasAuthority) {
      return parsed.toString();
    }
    if (parsed.hasScheme && !parsed.hasAuthority) {
      return null;
    }

    return baseUri.resolveUri(parsed).toString();
  }

  String? _extractFirstImageFromDocument(Uri baseUri, dom.Document document) {
    for (final image in document.querySelectorAll('img[src]')) {
      final src = image.attributes['src'];
      final resolved = _resolveResourceUrl(baseUri, src);
      if (resolved != null && resolved.isNotEmpty) {
        return resolved;
      }
    }
    return null;
  }

  bool _looksLikeVideoUrl(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host.contains('youtube.com') ||
        host.contains('youtu.be') ||
        host.contains('vimeo.com') ||
        host.contains('tiktok.com') ||
        host.contains('dailymotion.com')) {
      return true;
    }

    final path = uri.path.toLowerCase();
    return path.endsWith('.mp4') ||
        path.endsWith('.mov') ||
        path.endsWith('.m4v') ||
        path.endsWith('.webm');
  }

  Widget _buildFallbackCard() {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        title: Text(widget.url),
        leading: const Icon(Icons.link),
        onTap: widget.onTap,
      ),
    );
  }

  String _formatMiniCardText(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return rawUrl;
    }
    if (!trimmed.contains('?') || trimmed.contains('\n')) {
      return trimmed;
    }

    final queryIndex = trimmed.indexOf('?');
    if (queryIndex <= 0 || queryIndex >= trimmed.length - 1) {
      return trimmed;
    }

    return '${trimmed.substring(0, queryIndex + 1)}\n${trimmed.substring(queryIndex + 1)}';
  }

  Widget _buildMiniPreviewCard() {
    final theme = Theme.of(context);
    final isDarkMode = theme.brightness == Brightness.dark;
    final uri = _parsePreviewUri();
    final hasVideoPreview = uri != null && _looksLikeVideoUrl(uri);
    final cardBackgroundColor =
        isDarkMode ? const Color(0xFF27282B) : theme.cardColor;
    final iconColor = isDarkMode ? Colors.white70 : Colors.black54;
    final textColor =
        isDarkMode ? Colors.white.withValues(alpha: 0.92) : Colors.black87;
    final linkText = _formatMiniCardText(widget.url);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Container(
          color: cardBackgroundColor,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                hasVideoPreview
                    ? Icons.play_circle_outline_rounded
                    : Icons.link,
                size: 20,
                color: iconColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  linkText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: textColor,
                    height: 1.3,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = _imageUrl?.trim();
    final title = _title?.trim();
    final description = _description?.trim();

    if (widget.showMiniWebView) {
      return _buildMiniPreviewCard();
    }

    if (_isLoading) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16.0),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (_hasError) {
      return _buildFallbackCard();
    }
    return Card(
      child: InkWell(
        onTap: widget.onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (imageUrl != null && imageUrl.isNotEmpty)
              CachedNetworkImage(
                imageUrl: imageUrl,
                height: 200,
                width: double.infinity,
                fit: BoxFit.cover,
                memCacheWidth: 1080,
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null && title.isNotEmpty)
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (description != null && description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: Text(
                        description,
                        style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
