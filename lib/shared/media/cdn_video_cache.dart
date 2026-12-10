import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

import 'media_url.dart';
import 'playback_buffering_gate.dart';
import 'video_init_gate.dart';

/// A loopback streaming proxy. Only CDN media bytes are persisted; authenticated
/// API responses are always fetched from the source. Finished (VOD) playlists
/// are kept in memory for [playlistTtl] only, so re-opening a video moments
/// after it was released does not repeat the playlist round trips.
class CdnVideoCache {
  static final instance = CdnVideoCache();
  static const maxObjectBytes = 128 * 1024 * 1024;
  static const defaultMaxBytes = 512 * 1024 * 1024;

  /// How long cached media bytes are kept: a video that was watched does not
  /// load again when the user comes back to it during the day. The disk is
  /// bounded by [defaultMaxBytes] (oldest used goes first), and an entry never
  /// outlives the signed URL's expiry or the origin's own cache lifetime.
  static const maxAge = Duration(hours: 24);
  final Future<Directory> Function() directory;
  final String cdnHost;
  final int maxBytes;
  final Duration playlistTtl;

  /// HLS variants whose shorter side is above this are hidden from the player,
  /// so large videos play at 720p by default. 0 turns the cap off.
  final int maxVariantShortSide;
  static const defaultMaxVariantShortSide = 720;

  /// Share of an upcoming video that [prefetchStart] saves, and the most it
  /// saves of any one video, so a long video cannot fill the cache.
  static const prefetchFraction = 0.5;
  static const maxPrefetchBytes = 10 * 1024 * 1024;

  /// A video file the player left before the reply ended keeps what had
  /// arrived (from its first byte), at least [minPartialBytes] and at most
  /// [maxPartialBytes], so watching it again starts from the device.
  static const minPartialBytes = 256 * 1024;
  static const maxPartialBytes = 64 * 1024 * 1024;
  static const _prefetchTimeout = Duration(seconds: 30);

  /// A video reply is read from the origin at full speed into a temporary
  /// file while the player is served from that file at its own pace, so a
  /// player that pauses reading (its buffer is full) never leaves the origin
  /// connection idle until the origin drops it, which showed as loading in the
  /// middle of long videos. The temporary files are bounded per reply and in
  /// total; bigger replies are passed straight through.
  ///
  /// The origin is read at most [readAheadBytes] ahead of what the player has
  /// taken: enough to ride out a slow stretch, little enough that a video the
  /// user swipes away from does not keep downloading.
  static const defaultReadAheadBytes = 24 * 1024 * 1024;
  static const maxPumpBytes = 256 * 1024 * 1024;
  static const maxPumpTotalBytes = 384 * 1024 * 1024;
  static const _pumpChunkBytes = 256 * 1024;
  int _pumpReserved = 0;

  /// What the last reply read from the origin before it ended.
  @visibleForTesting
  int lastPumpedBytes = 0;
  static final _byteRange = RegExp(r'^bytes=(\d+)-(\d*)$');
  final Set<String> _prefetching = {};
  static const _maxPlaylists = 32;
  final Map<String, ({String body, DateTime expires})> _playlists = {};
  final HttpClient _client =
      HttpClient()..connectionTimeout = const Duration(seconds: 12);
  final Map<String, Map<String, String>> _origins = {};
  final String _token =
      List.generate(
        24,
        (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
  Future<HttpServer>? _server;
  Future<void> _writes = Future.value();
  final Map<String, Completer<void>> _pending = {};
  int _lastUse = 0;

  int _stamp() =>
      _lastUse = max(_lastUse + 1, DateTime.now().microsecondsSinceEpoch);

  static Uri _identity(Uri source) {
    if (!source.queryParameters.containsKey('sv') ||
        !source.queryParameters.containsKey('sig')) {
      return source;
    }
    const sas = {
      'sv',
      'sig',
      'se',
      'st',
      'sp',
      'sr',
      'spr',
      'sip',
      'skoid',
      'sktid',
      'skt',
      'ske',
      'sks',
      'skv',
      'ss',
      'srt',
      'sdd',
      'ses',
    };
    final query = Map<String, dynamic>.from(source.queryParametersAll)
      ..removeWhere((key, _) => sas.contains(key));
    return source.replace(queryParameters: query, fragment: '');
  }

  CdnVideoCache({
    Future<Directory> Function()? directory,
    String? cdnHost,
    this.maxBytes = defaultMaxBytes,
    this.playlistTtl = const Duration(minutes: 10),
    this.maxVariantShortSide = defaultMaxVariantShortSide,
    this.readAheadBytes = defaultReadAheadBytes,
    bool Function()? playerIsWaiting,
  }) : cdnHost = cdnHost ?? MediaUrl.displayHost,
       directory = directory ?? _defaultDirectory,
       _playerIsWaiting = playerIsWaiting ?? _defaultPlayerIsWaiting;

  /// How far the origin is read ahead of the player (see [maxPumpBytes]).
  final int readAheadBytes;

  /// Whether a video the user is watching is starting or waiting for data.
  final bool Function() _playerIsWaiting;

  static bool _defaultPlayerIsWaiting() =>
      PlaybackBufferingGate.isBuffering || VideoInitGate.running > 0;

  /// Saving an upcoming video waits here while a watched one needs the
  /// network, until it can go on or [go] says to stop.
  Future<void> _yieldToPlayer(bool Function() go) async {
    while (go() && _playerIsWaiting()) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  static Future<Directory> _defaultDirectory() async {
    final root = await getTemporaryDirectory();
    return Directory('${root.path}/cdn_video_v1');
  }

  Future<Uri> playbackUri(
    Uri source,
    Map<String, String> headers, {
    required bool isHls,
  }) async {
    if (source.host != cdnHost && !isHls) return source;
    _origins[source.origin] = Map.of(headers);
    final server = await (_server ??= _start());
    return _localUri(server, source, isHls: isHls);
  }

  Future<HttpServer> _start() async {
    try {
      final root = await directory();
      await root.create(recursive: true);
      final files =
          await root.list().where((file) => file is File).cast<File>().toList();
      final indexes =
          files
              .where((file) => file.path.endsWith('.json'))
              .map((file) => file.path)
              .toSet();
      for (final file in files) {
        if (file.path.endsWith('.part') ||
            (file.path.endsWith('.data') &&
                !indexes.contains(
                  file.path.replaceFirst(RegExp(r'\.data$'), '.json'),
                ))) {
          await file.delete();
        }
      }
      await _trim(root);
    } catch (_) {
      // Disk is optional; the proxy can still stream from the CDN.
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      unawaited(_serve(request));
    });
    return server;
  }

  Uri _localUri(HttpServer server, Uri source, {bool isHls = false}) => Uri(
    scheme: 'http',
    host: '127.0.0.1',
    port: server.port,
    path: '/$_token/${isHls ? 'playlist.m3u8' : 'media'}',
    queryParameters: {'source': source.toString()},
  );

  /// Keeps controller comparisons and source diagnostics in original URL space.
  Uri originalUri(Uri uri) {
    if (uri.host == '127.0.0.1' && uri.path.startsWith('/$_token/')) {
      return Uri.tryParse(uri.queryParameters['source'] ?? '') ?? uri;
    }
    return uri;
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    String? pendingKey;
    Completer<void>? pending;
    File? temporary;
    RandomAccessFile? output;
    var reservedPumpBytes = 0;
    try {
      final source = Uri.tryParse(request.uri.queryParameters['source'] ?? '');
      if (!request.uri.path.startsWith('/$_token/') ||
          source == null ||
          !['http', 'https'].contains(source.scheme) ||
          (source.host != cdnHost && !_origins.containsKey(source.origin))) {
        response.statusCode = HttpStatus.forbidden;
        return;
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      final isPlaylist = request.uri.path.endsWith('.m3u8');
      final range = request.headers.value(HttpHeaders.rangeHeader);
      final playlistKey = '$source\n${_origins[source.origin]}';
      final cachedPlaylist = isPlaylist ? _playlists[playlistKey] : null;
      if (cachedPlaylist != null) {
        if (cachedPlaylist.expires.isAfter(DateTime.now())) {
          response.headers.contentType = _playlistContentType;
          if (request.method == 'GET') response.write(cachedPlaylist.body);
          return;
        }
        _playlists.remove(playlistKey);
      }
      // Segments and files are recognised by extension. A stored video is
      // often served from a path with none (the blob id); those qualify too,
      // and are confirmed by their content type once the reply arrives.
      final hasMediaExtension = RegExp(
        r'\.(ts|m4s|mp4|webm|mov|m4v|aac|vtt)$',
        caseSensitive: false,
      ).hasMatch(source.path);
      final isExtensionless =
          source.pathSegments.isNotEmpty &&
          !source.pathSegments.last.contains('.');
      final cacheable =
          !isPlaylist &&
          source.host == cdnHost &&
          (hasMediaExtension || isExtensionless);
      final key =
          sha256
              .convert(utf8.encode('${_identity(source)}\n${range ?? ''}'))
              .toString();
      if (cacheable) {
        while (_pending.containsKey(key)) {
          await _pending[key]!.future;
        }
        pendingKey = key;
        pending = Completer<void>();
        _pending[key] = pending;
      }
      if (cacheable &&
          await _read(key, source, response, head: request.method == 'HEAD')) {
        return;
      }
      // The saved start of an upcoming video (see prefetchStart).
      if (cacheable &&
          request.method == 'GET' &&
          range != null &&
          await _serveWithPrefix(response, source, range, key)) {
        return;
      }

      final upstream = await _client
          .openUrl(request.method, source)
          .timeout(const Duration(seconds: 15));
      (_origins[source.origin] ?? const <String, String>{}).forEach((
        name,
        value,
      ) {
        // CDN reads never receive API credentials.
        if (source.host != cdnHost ||
            !['cookie', 'authorization'].contains(name.toLowerCase())) {
          upstream.headers.set(name, value);
        }
      });
      upstream.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (range != null && !isPlaylist) {
        upstream.headers.set(HttpHeaders.rangeHeader, range);
      }
      final remote = await upstream.close().timeout(
        const Duration(seconds: 20),
      );
      response.statusCode = remote.statusCode;
      final headers = <String, String>{};
      for (final name in [
        HttpHeaders.contentTypeHeader,
        HttpHeaders.contentRangeHeader,
        HttpHeaders.acceptRangesHeader,
        HttpHeaders.etagHeader,
      ]) {
        final value = remote.headers.value(name);
        if (value != null) {
          headers[name] = value;
          response.headers.set(name, value);
        }
      }
      if (request.method == 'HEAD') {
        if (remote.contentLength >= 0) {
          response.contentLength = remote.contentLength;
        }
        await remote.drain<void>();
        return;
      }
      if (isPlaylist && remote.statusCode == HttpStatus.ok) {
        final playlist =
            await utf8.decoder
                .bind(remote.timeout(const Duration(seconds: 20)))
                .join();
        final server = await _server!;
        var playlistSource = source;
        for (final redirect in remote.redirects) {
          playlistSource = playlistSource.resolveUri(redirect.location);
        }
        response.headers.contentType = _playlistContentType;
        // A cosmetic limit must never break playback: any trouble with it
        // and the playlist is served exactly as it came.
        var capped = playlist;
        try {
          capped = capVariantResolution(
            playlist,
            maxShortSide: maxVariantShortSide,
          );
        } catch (_) {}
        final rewritten = rewritePlaylist(capped, playlistSource, (uri) {
          final normalized = Uri.parse(MediaUrl.forDisplay(uri.toString()));
          if (normalized.host != cdnHost &&
              normalized.origin != source.origin) {
            return normalized;
          }
          return _localUri(
            server,
            normalized,
            isHls: normalized.path.toLowerCase().endsWith('.m3u8'),
          );
        });
        response.write(rewritten);
        final policy =
            remote.headers
                .value(HttpHeaders.cacheControlHeader)
                ?.toLowerCase() ??
            '';
        var effectivePlaylistTtl = _playlistCacheTtl(
          policy,
          playlistSource,
          remote.headers.value(HttpHeaders.ageHeader),
          playlistTtl,
        );
        // Segment URLs inside the playlist may be signed: never keep the
        // playlist past the earliest of those expiries.
        final signedLeft = _signedExpiryLeft(playlist);
        if (signedLeft != null && signedLeft < effectivePlaylistTtl) {
          effectivePlaylistTtl =
              signedLeft.isNegative ? Duration.zero : signedLeft;
        }
        // Only finished playlists are immutable; live/event ones must refresh.
        if (effectivePlaylistTtl > Duration.zero &&
            playlist.contains('#EXT-X-ENDLIST') &&
            ![
              'no-store',
              'private',
              'no-cache',
              'must-revalidate',
              'max-age=0',
            ].any(policy.contains)) {
          if (_playlists.length >= _maxPlaylists) {
            _playlists.remove(_playlists.keys.first);
          }
          _playlists[playlistKey] = (
            body: rewritten,
            expires: DateTime.now().add(effectivePlaylistTtl),
          );
        }
        return;
      }
      final control =
          remote.headers.value(HttpHeaders.cacheControlHeader)?.toLowerCase() ??
          '';
      final ttl = _ttl(control, source);
      final contentType = remote.headers.contentType?.mimeType ?? '';
      final looksLikeMedia =
          hasMediaExtension ||
          contentType.startsWith('video/') ||
          contentType.startsWith('audio/') ||
          contentType == 'application/octet-stream' ||
          contentType == 'binary/octet-stream';
      final storable =
          cacheable &&
          looksLikeMedia &&
          [200, 206].contains(remote.statusCode) &&
          !control.contains('no-store') &&
          !control.contains('private') &&
          !control.contains('no-cache') &&
          ttl > Duration.zero;
      var retain = storable && remote.contentLength <= maxObjectBytes;
      if (retain) {
        try {
          final root = await directory();
          await root.create(recursive: true);
          temporary = File('${root.path}/$key.${_stamp()}.part');
          output = await temporary.open(mode: FileMode.write);
        } catch (_) {
          retain = false;
        }
      }
      var length = 0;
      if (remote.contentLength >= 0) {
        response.contentLength = remote.contentLength;
      }
      var pumped = false;
      if (cacheable &&
          looksLikeMedia &&
          [200, 206].contains(remote.statusCode) &&
          remote.contentLength > 0 &&
          remote.contentLength <= maxPumpBytes &&
          _pumpReserved + remote.contentLength <= maxPumpTotalBytes) {
        if (output == null) {
          try {
            final root = await directory();
            await root.create(recursive: true);
            temporary = File('${root.path}/$key.${_stamp()}.part');
            output = await temporary.open(mode: FileMode.write);
          } catch (_) {
            output = null;
          }
        }
        if (output != null && temporary != null) {
          pumped = true;
          reservedPumpBytes = remote.contentLength;
          _pumpReserved += reservedPumpBytes;
          length = await _pumpToPlayer(remote, response, temporary, output);
        }
      }
      if (!pumped) {
        await for (final chunk in remote.timeout(const Duration(seconds: 20))) {
          response.add(chunk);
          length += chunk.length;
          if (retain && length <= maxObjectBytes) {
            try {
              await output!.writeFrom(chunk);
            } catch (_) {
              retain = false;
            }
          } else {
            retain = false;
          }
          await response.flush();
        }
      }
      if (retain &&
          length > 0 &&
          (remote.contentLength < 0 || length == remote.contentLength)) {
        await output!.close();
        output = null;
        final metadata = {
          'status': remote.statusCode,
          'headers': headers,
          'size': length,
          'expires': DateTime.now().add(ttl).millisecondsSinceEpoch,
          'authorization':
              sha256.convert(utf8.encode(source.toString())).toString(),
        };
        // Serialize writes/eviction, and contain disk failures to the cache.
        _writes = _writes
            .then((_) => _write(key, temporary!, metadata))
            .catchError((Object _) {});
        await _writes;
      } else if (pumped &&
          storable &&
          request.method == 'GET' &&
          temporary != null &&
          output != null) {
        // The player left before the end: what arrived is still worth having.
        await _savePartialStart(
          source,
          temporary,
          output,
          received: length,
          status: remote.statusCode,
          contentLength: remote.contentLength,
          headers: headers,
          ttl: ttl,
        );
      }
    } catch (_) {
      // If streaming already began, closing an incomplete response makes the
      // player retry rather than caching corrupt bytes.
      try {
        response.statusCode = HttpStatus.badGateway;
      } catch (_) {}
    } finally {
      _pumpReserved -= reservedPumpBytes;
      try {
        await output?.close();
      } catch (_) {}
      try {
        await temporary?.delete();
      } on FileSystemException {
        /* Committed or unavailable. */
      }
      if (pending != null) {
        if (identical(_pending[pendingKey], pending)) {
          _pending.remove(pendingKey);
        }
        pending.complete();
      }
      try {
        await response.close();
      } catch (_) {}
    }
  }

  /// Streams [remote] into [file] as fast as the origin delivers it and sends
  /// the player what is there as it asks for it. Returns the bytes received
  /// from the origin; fewer than the reply's length means it was cut short
  /// (the player left, or the origin failed) and the reply is closed early so
  /// the player retries.
  ///
  /// The reply goes out on the detached socket: the HTTP server never notices
  /// a player that has gone (writes just succeed), and a video the user
  /// swiped away from would keep downloading. The socket does notice.
  Future<int> _pumpToPlayer(
    HttpClientResponse remote,
    HttpResponse response,
    File file,
    RandomAccessFile output,
  ) async {
    var written = 0;
    var finished = false;
    var stopped = false;
    Completer<void>? wake;
    void signal() {
      final waiting = wake;
      wake = null;
      if (waiting != null && !waiting.isCompleted) waiting.complete();
    }

    // Headers go out now; the connection is closed after the body.
    response.headers.persistentConnection = false;
    final socket = await response.detachSocket();

    // The player went away: stop reading from the origin.
    socket.listen(
      (_) {},
      onDone: () {
        stopped = true;
        signal();
      },
      onError: (Object _) {
        stopped = true;
        signal();
      },
      cancelOnError: true,
    );

    // Read from the origin one chunk at a time (paused while it is written),
    // so the origin is drained at full speed whatever the player does.
    final done = Completer<void>();
    var writing = false;
    var sent = 0;
    var leadFull = false;
    late final StreamSubscription<List<int>> subscription;
    void finish() {
      finished = true;
      signal();
      if (!done.isCompleted) done.complete();
    }

    subscription = remote
        .timeout(const Duration(seconds: 20))
        .listen(
          (chunk) {
            subscription.pause();
            writing = true;
            output
                .writeFrom(chunk)
                .then(
                  (_) {
                    writing = false;
                    written += chunk.length;
                    signal();
                    if (stopped) {
                      unawaited(subscription.cancel());
                      finish();
                    } else if (written - sent >= readAheadBytes) {
                      // Far enough ahead: resumed as the player takes data.
                      leadFull = true;
                    } else {
                      subscription.resume();
                    }
                  },
                  onError: (Object _) {
                    writing = false;
                    unawaited(subscription.cancel());
                    finish();
                  },
                );
          },
          // Cut short: the player is served what arrived and then retries.
          onError: (Object _) => finish(),
          onDone: finish,
          cancelOnError: true,
        );

    RandomAccessFile? reader;
    try {
      reader = await file.open();
      while (!stopped && sent < remote.contentLength) {
        if (sent < written) {
          final bytes = await reader.read(min(written - sent, _pumpChunkBytes));
          if (bytes.isEmpty) break;
          socket.add(bytes);
          sent += bytes.length;
          if (leadFull && written - sent < readAheadBytes) {
            leadFull = false;
            subscription.resume();
          }
          await socket.flush();
        } else if (finished) {
          break;
        } else {
          final waiting = wake = Completer<void>();
          await waiting.future.timeout(
            const Duration(seconds: 25),
            onTimeout: () {},
          );
        }
      }
    } catch (_) {
      // The player is gone (the write failed): nothing more to send.
    } finally {
      stopped = true;
      signal();
      try {
        await reader?.close();
      } catch (_) {}
      try {
        await socket.close().timeout(const Duration(seconds: 5));
      } catch (_) {}
      socket.destroy();
      if (!finished && !writing) {
        // The player left (or has everything): stop reading the origin now.
        unawaited(subscription.cancel());
        finish();
      }
      await done.future;
    }
    lastPumpedBytes = written;
    return written;
  }

  static final _playlistContentType = ContentType(
    'application',
    'vnd.apple.mpegurl',
    charset: 'utf-8',
  );

  static Duration _ttl(String control, Uri source) {
    var ttl = maxAge;
    final seconds = int.tryParse(
      RegExp(
            r'(?:^|,)\s*max-age\s*=\s*"?(\d+)',
          ).firstMatch(control)?.group(1) ??
          '',
    );
    if (seconds != null && Duration(seconds: seconds) < ttl) {
      ttl = Duration(seconds: seconds);
    }
    final signedExpiry = DateTime.tryParse(source.queryParameters['se'] ?? '');
    if (signedExpiry != null && signedExpiry.difference(DateTime.now()) < ttl) {
      ttl = signedExpiry.difference(DateTime.now());
    }
    return ttl;
  }

  /// Time left until the earliest signed-URL expiry (`se=`) found in [text],
  /// or null when it holds none.
  static Duration? _signedExpiryLeft(String text) {
    Duration? left;
    try {
      for (final match in RegExp(r'[?&]se=([^&\s"]+)').allMatches(text)) {
        final expiry = DateTime.tryParse(
          Uri.decodeQueryComponent(match.group(1)!),
        );
        if (expiry == null) continue;
        final remaining = expiry.difference(DateTime.now());
        if (left == null || remaining < left) left = remaining;
      }
    } catch (_) {
      // Unreadable: the configured lifetime applies.
    }
    return left;
  }

  static Duration _playlistCacheTtl(
    String control,
    Uri source,
    String? ageHeader,
    Duration configured,
  ) {
    var ttl = configured;
    final originTtl = _ttl(control, source);
    if (originTtl < ttl) ttl = originTtl;

    final maxAgeSeconds = int.tryParse(
      RegExp(
            r'(?:^|,)\s*max-age\s*=\s*"?(\d+)',
          ).firstMatch(control)?.group(1) ??
          '',
    );
    final ageSeconds = int.tryParse(ageHeader ?? '');
    if (maxAgeSeconds != null && ageSeconds != null) {
      final remaining = Duration(seconds: max(0, maxAgeSeconds - ageSeconds));
      if (remaining < ttl) ttl = remaining;
    }
    return ttl.isNegative ? Duration.zero : ttl;
  }

  /// Rotating SAS URLs share bytes only after the CDN accepts the new URL and
  /// confirms that the underlying blob has the same ETag.
  Future<bool> _authorize(Uri source, Map<String, dynamic> metadata) async {
    final authorization =
        sha256.convert(utf8.encode(source.toString())).toString();
    if (metadata['authorization'] == authorization) return true;
    final expiry = DateTime.tryParse(source.queryParameters['se'] ?? '');
    if (expiry != null && !expiry.isAfter(DateTime.now())) return false;
    final etag = (metadata['headers'] as Map)[HttpHeaders.etagHeader];
    if (etag == null) return false;
    final check = await _client
        .headUrl(source)
        .timeout(const Duration(seconds: 15));
    final validation = await check.close().timeout(const Duration(seconds: 20));
    final valid =
        validation.statusCode == 200 &&
        validation.headers.value(HttpHeaders.etagHeader) == etag;
    final policy =
        validation.headers
            .value(HttpHeaders.cacheControlHeader)
            ?.toLowerCase() ??
        '';
    await validation.drain<void>().timeout(const Duration(seconds: 20));
    if (!valid ||
        policy.contains('no-store') ||
        policy.contains('private') ||
        policy.contains('no-cache') ||
        _ttl(policy, source) <= Duration.zero) {
      return false;
    }
    metadata['expires'] = min(
      metadata['expires'] as int,
      DateTime.now().add(_ttl(policy, source)).millisecondsSinceEpoch,
    );
    metadata['authorization'] = authorization;
    return true;
  }

  Future<bool> _read(
    String key,
    Uri source,
    HttpResponse response, {
    required bool head,
  }) async {
    File? data;
    Map<String, dynamic>? metadata;
    try {
      final root = await directory();
      final index = File('${root.path}/$key.json');
      data = File('${root.path}/$key.data');
      metadata = jsonDecode(await index.readAsString()) as Map<String, dynamic>;
      if ((metadata['expires'] as int) <=
              DateTime.now().millisecondsSinceEpoch ||
          await data.length() != metadata['size']) {
        return false;
      }
      if (!await _authorize(source, metadata)) return false;
      metadata['used'] = _stamp();
      await index.writeAsString(jsonEncode(metadata));
    } catch (_) {
      return false;
    }
    response.statusCode = metadata['status'] as int;
    (metadata['headers'] as Map).forEach(
      (key, value) => response.headers.set(key as String, value),
    );
    response.contentLength = metadata['size'] as int;
    if (!head) await response.addStream(data.openRead());
    return true;
  }

  Future<void> _write(
    String key,
    File temporary,
    Map<String, Object> metadata,
  ) async {
    final root = await directory();
    await root.create(recursive: true);
    metadata['used'] = _stamp();
    final data = File('${root.path}/$key.data');
    final index = File('${root.path}/$key.json');
    try {
      await temporary.rename(data.path);
      await index.writeAsString(jsonEncode(metadata), flush: true);
    } catch (_) {
      for (final file in [data, index]) {
        try {
          await file.delete();
        } on FileSystemException {
          /* Missing entry. */
        }
      }
      rethrow;
    }
    await _trim(root);
  }

  Future<void> _trim(Directory root) async {
    final indexes =
        await root
            .list()
            .where((file) => file is File && file.path.endsWith('.json'))
            .cast<File>()
            .toList();
    final entries =
        <({File index, File data, int used, int size, bool expired})>[];
    for (final index in indexes) {
      final data = File(index.path.replaceFirst(RegExp(r'\.json$'), '.data'));
      try {
        final meta =
            jsonDecode(await index.readAsString()) as Map<String, dynamic>;
        entries.add((
          index: index,
          data: data,
          used: meta['used'] as int,
          size: await data.length(),
          expired:
              (meta['expires'] as int) <= DateTime.now().millisecondsSinceEpoch,
        ));
      } catch (_) {
        await index.delete();
        try {
          await data.delete();
        } on FileSystemException {
          /* Missing data. */
        }
      }
    }
    entries.sort((a, b) => a.used.compareTo(b.used));
    var total = entries.fold(0, (sum, entry) => sum + entry.size);
    for (final entry in entries) {
      if (entry.expired || total > maxBytes) {
        await entry.index.delete();
        await entry.data.delete();
        total -= entry.size;
      }
    }
  }

  /// Rewrites segment/variant lines and URI attributes (keys, init maps, audio).
  /// Removes the variants of an HLS master playlist whose shorter side is
  /// taller than [maxShortSide], so the player cannot pick them and large
  /// videos play at 720p (a 720 x 1280 portrait video counts as 720p).
  ///
  /// The playlist is returned as it is when it is not a master playlist, when
  /// no variant states its resolution, or when the cap is off. At least one
  /// variant always stays: if every one is too tall, the smallest is kept.
  static String capVariantResolution(String text, {int maxShortSide = 720}) {
    if (maxShortSide <= 0 || !text.contains('#EXT-X-STREAM-INF')) return text;

    final lines = text.split('\n');
    final resolution = RegExp(r'RESOLUTION=(\d+)x(\d+)', caseSensitive: false);

    int? shortSideOf(String line) {
      final match = resolution.firstMatch(line);
      if (match == null) return null;
      final width = int.tryParse(match.group(1)!);
      final height = int.tryParse(match.group(2)!);
      if (width == null || height == null) return null;
      return min(width, height);
    }

    // (index of the STREAM-INF line, its short side), in playlist order.
    final variants = <(int, int?)>[];
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].trimLeft().startsWith('#EXT-X-STREAM-INF')) {
        variants.add((i, shortSideOf(lines[i])));
      }
    }
    if (variants.isEmpty || variants.any((variant) => variant.$2 == null)) {
      return text;
    }

    final allowed =
        variants.where((variant) => variant.$2! <= maxShortSide).toList();
    final keep = <int>{
      if (allowed.isNotEmpty)
        ...allowed.map((variant) => variant.$1)
      else
        (variants.toList()..sort((a, b) => a.$2!.compareTo(b.$2!))).first.$1,
    };
    if (keep.length == variants.length) return text;

    final drop = <int>{};
    for (final variant in variants) {
      if (keep.contains(variant.$1)) continue;
      drop.add(variant.$1);
      // The variant's own URI is the next line that is not a tag or blank.
      for (var j = variant.$1 + 1; j < lines.length; j++) {
        final line = lines[j].trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        drop.add(j);
        break;
      }
    }

    return [
      for (var i = 0; i < lines.length; i++)
        if (!drop.contains(i)) lines[i],
    ].join('\n');
  }

  static String rewritePlaylist(
    String text,
    Uri source,
    Uri Function(Uri) local,
  ) {
    String resolve(String value) {
      final uri = source.resolve(value);
      return ['http', 'https'].contains(uri.scheme)
          ? local(uri).toString()
          : value;
    }

    return text
        .split('\n')
        .map((line) {
          if (line.trim().isEmpty) return line;
          if (!line.trimLeft().startsWith('#')) return resolve(line.trim());
          return line.replaceAllMapped(
            RegExp(r'URI="([^"]+)"'),
            (match) => 'URI="${resolve(match.group(1)!)}"',
          );
        })
        .join('\n');
  }

  // ---------------------------------------------------------------------------
  // Saving the start of an upcoming video.
  //
  // Everything here is best effort and bounded: one video at a time, a few MB
  // at most, streamed to disk in chunks, no player or decoder involved. Any
  // trouble just means the video loads normally when it is opened.
  // ---------------------------------------------------------------------------

  String _prefixKey(Uri source) =>
      sha256.convert(utf8.encode('${_identity(source)}\nprefix')).toString();

  void _applyOriginHeaders(HttpClientRequest request, Uri source) {
    (_origins[source.origin] ?? const <String, String>{}).forEach((
      name,
      value,
    ) {
      // CDN reads never receive API credentials.
      if (source.host != cdnHost ||
          !['cookie', 'authorization'].contains(name.toLowerCase())) {
        request.headers.set(name, value);
      }
    });
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
  }

  /// Saves roughly the first [fraction] of the video at [source] (an HLS
  /// stream: its first segments; a file: its first bytes), at most [maxBytes],
  /// so it starts from the device when it is opened. Never throws.
  ///
  /// [shouldContinue] is checked between steps; return false to stop early
  /// (the video is no longer upcoming).
  Future<void> prefetchStart(
    Uri source,
    Map<String, String> headers, {
    required bool isHls,
    double fraction = prefetchFraction,
    int maxBytes = maxPrefetchBytes,
    bool Function()? shouldContinue,
  }) async {
    final id = _identity(source).toString();
    if (!_prefetching.add(id)) return;
    try {
      final stopAt = DateTime.now().add(_prefetchTimeout);
      bool go() =>
          DateTime.now().isBefore(stopAt) && (shouldContinue?.call() ?? true);

      final local = await playbackUri(source, headers, isHls: isHls);
      if (isHls) {
        await _prefetchHls(local, fraction, maxBytes, go);
      } else if (local != source) {
        // Only CDN files are ever persisted; others are not proxied at all.
        await _prefetchFilePrefix(source, fraction, maxBytes, go);
      }
    } catch (_) {
      // Best effort only.
    } finally {
      _prefetching.remove(id);
    }
  }

  Future<void> _prefetchHls(
    Uri local,
    double fraction,
    int maxBytes,
    bool Function() go,
  ) async {
    final server = await _server!;
    bool ours(Uri uri) =>
        uri.host == '127.0.0.1' &&
        uri.port == server.port &&
        uri.path.startsWith('/$_token/');

    Future<String> text(Uri uri) async {
      final request = await _client
          .getUrl(uri)
          .timeout(const Duration(seconds: 15));
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw const HttpException('playlist unavailable');
      }
      return utf8.decoder
          .bind(response.timeout(const Duration(seconds: 20)))
          .join();
    }

    var playlist = local;
    var body = await text(playlist);
    if (body.contains('#EXT-X-STREAM-INF')) {
      // The variant listed first is the one players start with.
      final lines = body.split('\n');
      final first = lines.indexWhere(
        (line) => line.trimLeft().startsWith('#EXT-X-STREAM-INF'),
      );
      String? variant;
      for (var i = first + 1; first >= 0 && i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        variant = line;
        break;
      }
      if (variant == null) return;
      playlist = playlist.resolve(variant);
      if (!ours(playlist) || !go()) return;
      body = await text(playlist);
    }

    final initMaps = <Uri>[];
    final segments = <Uri>[];
    for (final raw in body.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-MAP')) {
        final uri = RegExp(r'URI="([^"]+)"').firstMatch(line)?.group(1);
        if (uri != null) initMaps.add(playlist.resolve(uri));
      } else if (!line.startsWith('#')) {
        segments.add(playlist.resolve(line));
      }
    }
    if (segments.isEmpty) return;

    final wanted = max(1, (segments.length * fraction).ceil());
    final targets = [...initMaps, ...segments.take(wanted)].where(ours);
    var bytes = 0;
    for (final target in targets) {
      await _yieldToPlayer(go);
      if (!go() || bytes >= maxBytes) return;
      final request = await _client
          .getUrl(target)
          .timeout(const Duration(seconds: 15));
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      // Read it whole: the proxy only keeps a segment that was delivered.
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        bytes += chunk.length;
      }
    }
  }

  Future<void> _prefetchFilePrefix(
    Uri source,
    double fraction,
    int maxBytes,
    bool Function() go,
  ) async {
    if (await _loadPrefix(source) != null) return;

    Future<HttpClientResponse> open(String range) async {
      final request = await _client
          .getUrl(source)
          .timeout(const Duration(seconds: 15));
      _applyOriginHeaders(request, source);
      request.headers.set(HttpHeaders.rangeHeader, range);
      return request.close().timeout(const Duration(seconds: 20));
    }

    await _yieldToPlayer(go);
    if (!go()) return;

    // How big is it? A one byte range answers with the total size.
    final probe = await open('bytes=0-0');
    final total = int.tryParse(
      RegExp(r'/(\d+)$')
              .firstMatch(
                probe.headers.value(HttpHeaders.contentRangeHeader) ?? '',
              )
              ?.group(1) ??
          '',
    );
    final etag = probe.headers.value(HttpHeaders.etagHeader);
    final contentType = probe.headers.value(HttpHeaders.contentTypeHeader);
    final control =
        probe.headers.value(HttpHeaders.cacheControlHeader)?.toLowerCase() ??
        '';
    try {
      await probe.drain<void>().timeout(const Duration(seconds: 20));
    } catch (_) {}
    if (probe.statusCode != HttpStatus.partialContent || total == null) return;

    final size = min((total * fraction).ceil(), maxBytes);
    final ttl = _ttl(control, source);
    if (size <= 0 ||
        size >= total ||
        ttl <= Duration.zero ||
        ['no-store', 'private', 'no-cache'].any(control.contains) ||
        !go()) {
      return;
    }

    await _yieldToPlayer(go);
    if (!go()) return;
    final remote = await open('bytes=0-${size - 1}');
    final range = remote.headers.value(HttpHeaders.contentRangeHeader) ?? '';
    final sameFile =
        etag == null || remote.headers.value(HttpHeaders.etagHeader) == etag;
    if (remote.statusCode != HttpStatus.partialContent ||
        !range.startsWith('bytes 0-${size - 1}/') ||
        !sameFile) {
      try {
        await remote.drain<void>().timeout(const Duration(seconds: 20));
      } catch (_) {}
      return;
    }

    final root = await directory();
    await root.create(recursive: true);
    final key = _prefixKey(source);
    final temporary = File('${root.path}/$key.${_stamp()}.part');
    final output = await temporary.open(mode: FileMode.write);
    var written = 0;
    try {
      await for (final chunk in remote.timeout(const Duration(seconds: 20))) {
        // Not reading pauses the download, which frees the network.
        await _yieldToPlayer(go);
        if (!go() || written + chunk.length > size) break;
        await output.writeFrom(chunk);
        written += chunk.length;
      }
    } finally {
      await output.close();
    }

    // What arrived is the start of the file whether or not the reply reached
    // [size] (a slow network, or the video is no longer upcoming), so it is
    // kept when it was all that was asked for or is worth having.
    if (written != size && written < minPartialBytes) {
      try {
        await temporary.delete();
      } on FileSystemException {
        /* Already gone. */
      }
      return;
    }
    final metadata = <String, Object>{
      'status': HttpStatus.partialContent,
      'headers': {
        if (contentType != null) HttpHeaders.contentTypeHeader: contentType,
        if (etag != null) HttpHeaders.etagHeader: etag,
      },
      'size': written,
      'total': total,
      'expires': DateTime.now().add(ttl).millisecondsSinceEpoch,
      'authorization':
          sha256.convert(utf8.encode(source.toString())).toString(),
    };
    _writes = _writes
        .then((_) => _write(key, temporary, metadata))
        .catchError((Object _) {});
    await _writes;
    try {
      await temporary.delete();
    } on FileSystemException {
      /* Committed. */
    }
  }

  /// Size of the saved start of [source], 0 when there is none. Reads the
  /// index only: no network, nothing is touched.
  Future<int> _savedPrefixSize(Uri source) async {
    try {
      final root = await directory();
      final key = _prefixKey(source);
      final metadata =
          jsonDecode(await File('${root.path}/$key.json').readAsString())
              as Map<String, dynamic>;
      final size = metadata['size'] as int;
      return await File('${root.path}/$key.data').length() == size ? size : 0;
    } catch (_) {
      return 0;
    }
  }

  /// Keeps the first bytes of a file reply that the player left before its
  /// end, as the saved start of that file (see [_serveWithPrefix]). [file] is
  /// the temporary copy and [output] its open handle; both are consumed when
  /// this saves. Best effort: never throws.
  Future<bool> _savePartialStart(
    Uri source,
    File file,
    RandomAccessFile output, {
    required int received,
    required int status,
    required int contentLength,
    required Map<String, String> headers,
    required Duration ttl,
  }) async {
    try {
      if (received < minPartialBytes || received >= contentLength) return false;
      // Without an ETag a changed file could not be told apart.
      final etag = headers[HttpHeaders.etagHeader];
      if (etag == null) return false;

      int? total;
      if (status == HttpStatus.partialContent) {
        final match = RegExp(
          r'^bytes (\d+)-(\d+)/(\d+)$',
        ).firstMatch((headers[HttpHeaders.contentRangeHeader] ?? '').trim());
        // Only a reply that starts at the first byte is a start of the file.
        if (match == null || int.tryParse(match.group(1)!) != 0) return false;
        total = int.tryParse(match.group(3)!);
      } else {
        total = contentLength;
      }
      final size = min(received, maxPartialBytes);
      if (total == null || total <= size) return false;
      if (await _savedPrefixSize(source) >= size) return false;

      await output.truncate(size);
      await output.close();
      final contentType = headers[HttpHeaders.contentTypeHeader];
      final metadata = <String, Object>{
        'status': HttpStatus.partialContent,
        'headers': {
          if (contentType != null) HttpHeaders.contentTypeHeader: contentType,
          HttpHeaders.etagHeader: etag,
        },
        'size': size,
        'total': total,
        'expires': DateTime.now().add(ttl).millisecondsSinceEpoch,
        'authorization':
            sha256.convert(utf8.encode(source.toString())).toString(),
      };
      _writes = _writes
          .then((_) => _write(_prefixKey(source), file, metadata))
          .catchError((Object _) {});
      await _writes;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<({File data, int size, int total, Map<String, String> headers})?>
  _loadPrefix(Uri source) async {
    try {
      final root = await directory();
      final key = _prefixKey(source);
      final index = File('${root.path}/$key.json');
      final data = File('${root.path}/$key.data');
      final metadata =
          jsonDecode(await index.readAsString()) as Map<String, dynamic>;
      final size = metadata['size'] as int;
      final total = metadata['total'];
      if ((metadata['expires'] as int) <=
              DateTime.now().millisecondsSinceEpoch ||
          total is! int ||
          total <= size ||
          await data.length() != size) {
        return null;
      }
      if (!await _authorize(source, metadata)) return null;
      metadata['used'] = _stamp();
      await index.writeAsString(jsonEncode(metadata));
      return (
        data: data,
        size: size,
        total: total,
        headers: {
          for (final entry in (metadata['headers'] as Map).entries)
            entry.key as String: entry.value as String,
        },
      );
    } catch (_) {
      return null;
    }
  }

  /// Answers a range request from the saved start of the file and then from
  /// the network, as one ordinary reply, so the player cannot tell. Returns
  /// false, with nothing written to [response], when it cannot.
  Future<bool> _serveWithPrefix(
    HttpResponse response,
    Uri source,
    String range,
    String key,
  ) async {
    final match = _byteRange.firstMatch(range.trim());
    final start = int.tryParse(match?.group(1) ?? '');
    if (match == null || start == null) return false;
    final prefix = await _loadPrefix(source);
    if (prefix == null || start >= prefix.size) return false;

    final lastByte = prefix.total - 1;
    final requestedEnd = int.tryParse(match.group(2)!);
    final end = requestedEnd == null ? lastByte : min(requestedEnd, lastByte);
    if (end < start) return false;
    final length = end - start + 1;

    void describe() {
      response.statusCode = HttpStatus.partialContent;
      prefix.headers.forEach(response.headers.set);
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/${prefix.total}',
      );
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      response.contentLength = length;
    }

    // Entirely inside the saved part: no network at all.
    if (end < prefix.size) {
      describe();
      await response.addStream(prefix.data.openRead(start, end + 1));
      return true;
    }

    final upstream = await _client
        .openUrl('GET', source)
        .timeout(const Duration(seconds: 15));
    _applyOriginHeaders(upstream, source);
    upstream.headers.set(HttpHeaders.rangeHeader, 'bytes=${prefix.size}-$end');
    final remote = await upstream.close().timeout(const Duration(seconds: 20));
    final remoteRange =
        remote.headers.value(HttpHeaders.contentRangeHeader) ?? '';
    final etag = prefix.headers[HttpHeaders.etagHeader];
    if (remote.statusCode != HttpStatus.partialContent ||
        !remoteRange.startsWith('bytes ${prefix.size}-') ||
        (etag != null &&
            remote.headers.value(HttpHeaders.etagHeader) != etag)) {
      try {
        await remote.drain<void>().timeout(const Duration(seconds: 20));
      } catch (_) {}
      return false;
    }

    // The whole answer is kept too, as any range reply is, so playing it again
    // needs no network.
    final control =
        remote.headers.value(HttpHeaders.cacheControlHeader)?.toLowerCase() ??
        '';
    final ttl = _ttl(control, source);
    var retain =
        length <= maxObjectBytes &&
        ttl > Duration.zero &&
        !['no-store', 'private', 'no-cache'].any(control.contains);
    File? temporary;
    RandomAccessFile? output;
    if (retain) {
      try {
        final root = await directory();
        await root.create(recursive: true);
        temporary = File('${root.path}/$key.${_stamp()}.part');
        output = await temporary.open(mode: FileMode.write);
      } catch (_) {
        retain = false;
      }
    }

    var written = 0;
    Future<void> emit(List<int> chunk) async {
      response.add(chunk);
      written += chunk.length;
      if (retain) {
        try {
          await output!.writeFrom(chunk);
        } catch (_) {
          retain = false;
        }
      }
      await response.flush();
    }

    try {
      describe();
      // Bounded to the saved size: the file may have been replaced by a longer
      // saved start since it was read, and the network part begins at its end.
      await for (final chunk in prefix.data.openRead(start, prefix.size)) {
        await emit(chunk);
      }
      await for (final chunk in remote.timeout(const Duration(seconds: 20))) {
        await emit(chunk);
      }
      if (retain && written == length) {
        await output!.close();
        output = null;
        final metadata = <String, Object>{
          'status': HttpStatus.partialContent,
          'headers': {
            ...prefix.headers,
            HttpHeaders.contentRangeHeader: 'bytes $start-$end/${prefix.total}',
            HttpHeaders.acceptRangesHeader: 'bytes',
          },
          'size': length,
          'expires': DateTime.now().add(ttl).millisecondsSinceEpoch,
          'authorization':
              sha256.convert(utf8.encode(source.toString())).toString(),
        };
        _writes = _writes
            .then((_) => _write(key, temporary!, metadata))
            .catchError((Object _) {});
        await _writes;
      }
    } finally {
      try {
        await output?.close();
      } catch (_) {}
      try {
        await temporary?.delete();
      } on FileSystemException {
        /* Committed or unavailable. */
      }
    }
    return true;
  }

  Future<void> dispose() async {
    _playlists.clear();
    if (_server != null) await (await _server!).close(force: true);
    _client.close(force: true);
    await _writes;
  }
}
