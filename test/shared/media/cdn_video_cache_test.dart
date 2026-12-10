import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/cdn_video_cache.dart';

void main() {
  late Directory root;
  late HttpServer origin;
  late HttpClient client;
  late CdnVideoCache cache;
  late int requests;
  late String cacheControl;
  late String etag;
  late List<int> payload;
  late Map<String, String?> cookies;
  late List<int> rangedFile;
  late List<String?> rangedRequests;
  late bool rangedHonoursRange;
  late int bigWritten;
  late Completer<void> bigFinished;
  const bigChunk = 1024 * 1024;
  const bigChunks = 40;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cdn_video_test');
    origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    client = HttpClient();
    requests = 0;
    cacheControl = 'max-age=3600';
    etag = '"video-v1"';
    payload = [1, 2, 3, 4];
    cookies = {};
    rangedFile = List.generate(1000, (i) => i % 251);
    rangedRequests = [];
    rangedHonoursRange = true;
    bigWritten = 0;
    bigFinished = Completer<void>();
    origin.listen((request) async {
      requests++;
      request.response.headers.set('Cache-Control', cacheControl);
      cookies[request.uri.path] = request.headers.value('Cookie');
      request.response.headers.set('ETag', etag);
      if (request.uri.queryParameters['sig'] == 'denied') {
        request.response.statusCode = 403;
        await request.response.close();
        return;
      }
      if (request.uri.path.endsWith('/ranged.mp4')) {
        rangedRequests.add(request.headers.value('Range'));
        final total = rangedFile.length;
        final range = request.headers.value('Range');
        final match = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(range ?? '');
        if (rangedHonoursRange && match != null) {
          final start = int.parse(match.group(1)!);
          final end =
              match.group(2)!.isEmpty ? total - 1 : int.parse(match.group(2)!);
          request.response.statusCode = 206;
          request.response.headers.set(
            'Content-Range',
            'bytes $start-$end/$total',
          );
          request.response.headers.contentType = ContentType('video', 'mp4');
          request.response.add(rangedFile.sublist(start, end + 1));
        } else {
          request.response.headers.contentType = ContentType('video', 'mp4');
          request.response.add(rangedFile);
        }
        await request.response.close();
        return;
      }
      if (request.uri.path.endsWith('/big.mp4')) {
        // A long video: each chunk is only accepted as fast as it is read.
        // Byte n holds (n ~/ bigChunk) % 251, so any range can be checked.
        const bigTotal = bigChunk * bigChunks;
        final bigRange = RegExp(
          r'^bytes=(\d+)-(\d*)$',
        ).firstMatch(request.headers.value('Range') ?? '');
        final first = int.parse(bigRange?.group(1) ?? '0');
        final last =
            (bigRange?.group(2) ?? '').isEmpty
                ? bigTotal - 1
                : int.parse(bigRange!.group(2)!);
        request.response.headers.contentType = ContentType('video', 'mp4');
        request.response.contentLength = last - first + 1;
        if (bigRange != null) {
          request.response.statusCode = 206;
          request.response.headers.set(
            'Content-Range',
            'bytes $first-$last/$bigTotal',
          );
        }
        try {
          var at = first;
          while (at <= last) {
            final end = min(last + 1, (at ~/ bigChunk + 1) * bigChunk);
            request.response.add(List.filled(end - at, (at ~/ bigChunk) % 251));
            at = end;
            await request.response.flush();
            bigWritten++;
            await Future<void>.delayed(const Duration(milliseconds: 30));
          }
          await request.response.close();
          bigFinished.complete();
        } catch (_) {
          // The reader went away.
        }
        return;
      }
      if (request.uri.path.endsWith('.m3u8')) {
        if (request.uri.path.endsWith('/ten.m3u8')) {
          request.response.write(
            '#EXTM3U\n#EXT-X-MAP:URI="seg/init.mp4"\n'
            '${List.generate(10, (i) => '#EXTINF:4,\nseg/s$i.ts\n').join()}'
            '#EXT-X-ENDLIST\n',
          );
        } else if (request.uri.path.endsWith('/cap-master.m3u8')) {
          request.response.write(
            '#EXTM3U\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=1400000,RESOLUTION=854x480\n'
            '480p/index.m3u8\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=2800000,RESOLUTION=1280x720\n'
            '720p/index.m3u8\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080\n'
            '1080p/index.m3u8\n',
          );
        } else if (request.uri.path.endsWith('/signed-past.m3u8') ||
            request.uri.path.endsWith('/signed-future.m3u8')) {
          final expiry =
              request.uri.path.endsWith('/signed-past.m3u8')
                  ? '2000-01-01T00%3A00%3A00Z'
                  : '2999-01-01T00%3A00%3A00Z';
          request.response.write(
            '#EXTM3U\n#EXTINF:4,\nseg/s0.ts?se=$expiry&sig=x\n#EXT-X-ENDLIST\n',
          );
        } else if (request.uri.path.endsWith('api.m3u8')) {
          request.response.write(
            '#EXTM3U\nhttp://127.0.0.1:${origin.port}/user/segment.ts\n',
          );
        } else {
          request.response.write(
            '#EXTM3U\n#EXT-X-MAP:URI="init.mp4"\n#EXTINF:4,\nsegment.ts?token=a%2Bb\n#EXT-X-ENDLIST\n',
          );
        }
      } else {
        if (request.headers.value('Range') != null) {
          request.response.statusCode = 206;
          request.response.headers.set('Content-Range', 'bytes 0-3/8');
        }
        request.response.headers.contentType = ContentType('video', 'mp2t');
        request.response.add(payload);
      }
      await request.response.close();
    });
    cache = CdnVideoCache(directory: () async => root, cdnHost: '127.0.0.1');
  });

  tearDown(() async {
    client.close(force: true);
    await cache.dispose();
    await origin.close(force: true);
    await root.delete(recursive: true);
  });

  Uri source(String path) =>
      Uri.parse('http://127.0.0.1:${origin.port}/user/$path');

  Future<({int status, List<int> bytes, String? range})> get(
    Uri uri, {
    String? range,
  }) async {
    final request = await client.getUrl(uri);
    if (range != null) request.headers.set('Range', range);
    final response = await request.close();
    return (
      status: response.statusCode,
      bytes: await response.fold<List<int>>(
        [],
        (all, chunk) => all..addAll(chunk),
      ),
      range: response.headers.value('Content-Range'),
    );
  }

  group('long videos', () {
    const readAhead = 4 * 1024 * 1024;

    setUp(() {
      cache = CdnVideoCache(
        directory: () async => root,
        cdnHost: '127.0.0.1',
        readAheadBytes: readAhead,
      );
    });

    test('the origin is read ahead while the player is not reading', () async {
      final url = await cache.playbackUri(source('big.mp4'), {}, isHls: false);
      final request = await client.getUrl(url);
      final response = await request.close();
      final received = <int>[];
      final first = Completer<void>();
      final finished = Completer<void>();
      late StreamSubscription<List<int>> subscription;
      subscription = response.listen((chunk) {
        received.addAll(chunk);
        if (!first.isCompleted) {
          // The player has its buffer full and stops reading for a while.
          subscription.pause();
          first.complete();
        }
      }, onDone: finished.complete);
      await first.future;

      await Future<void>.delayed(const Duration(seconds: 1));
      // Read well ahead of the player (more than socket buffers hold)...
      expect(bigWritten * bigChunk, greaterThanOrEqualTo(readAhead));
      // ...but not the whole file.
      expect(bigWritten, lessThan(bigChunks));

      subscription.resume();
      await finished.future.timeout(const Duration(seconds: 20));
      expect(received.length, bigChunk * bigChunks);
      expect(received[0], 0);
      expect(received[bigChunk * 5 + 7], 5);
      expect(received.last, (bigChunks - 1) % 251);
      await bigFinished.future.timeout(const Duration(seconds: 5));
    });

    test('a player that leaves stops the origin read', () async {
      final url = await cache.playbackUri(source('big.mp4'), {}, isHls: false);
      // A raw connection: the player reads a little and then goes away.
      final socket = await Socket.connect(url.host, url.port);
      socket.write(
        'GET ${url.path}?${url.query} HTTP/1.1\r\n'
        'Host: ${url.host}:${url.port}\r\n\r\n',
      );
      await socket.first;
      socket.destroy();

      await Future<void>.delayed(const Duration(milliseconds: 600));
      // The origin is still sending, but the proxy stopped reading it.
      expect(bigFinished.isCompleted, isFalse);
      expect(cache.lastPumpedBytes, greaterThan(0));
      expect(cache.lastPumpedBytes, lessThan(bigChunk * bigChunks ~/ 2));

      // The proxy still serves the next request.
      expect((await get(url, range: 'bytes=0-9')).bytes, isNotEmpty);
    });

    test('no temporary files are left behind', () async {
      final url = await cache.playbackUri(source('big.mp4'), {}, isHls: false);
      final result = await get(url);
      expect(result.bytes.length, bigChunk * bigChunks);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final names = root.listSync().map((e) => e.path).toList();
      expect(names.where((name) => name.endsWith('.part')), isEmpty);
    });

    // The player reads a little of the reply and goes away.
    Future<void> leave(Uri url, {String? range}) async {
      final socket = await Socket.connect(url.host, url.port);
      socket.write(
        'GET ${url.path}?${url.query} HTTP/1.1\r\n'
        'Host: ${url.host}:${url.port}\r\n'
        '${range == null ? '' : 'Range: $range\r\n'}\r\n',
      );
      await socket.first;
      socket.destroy();
    }

    Future<List<File>> indexes() async {
      for (var i = 0; i < 50; i++) {
        final found =
            root
                .listSync()
                .whereType<File>()
                .where((file) => file.path.endsWith('.json'))
                .toList();
        if (found.isNotEmpty) return found;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      return [];
    }

    int expectedByte(int n) => (n ~/ bigChunk) % 251;

    test('the start of a video the player left is kept', () async {
      final url = await cache.playbackUri(source('big.mp4'), {}, isHls: false);
      await leave(url);

      final saved = await indexes();
      expect(saved, hasLength(1));
      final meta =
          jsonDecode(await saved.single.readAsString()) as Map<String, dynamic>;
      final size = meta['size'] as int;
      expect(size, greaterThanOrEqualTo(CdnVideoCache.minPartialBytes));
      expect(size, lessThan(bigChunk * bigChunks));
      expect(meta['total'], bigChunk * bigChunks);

      // Inside the saved part: answered from the device, no request at all.
      final before = requests;
      final head = await get(url, range: 'bytes=0-9');
      expect(head.status, 206);
      expect(head.range, 'bytes 0-9/${bigChunk * bigChunks}');
      expect(head.bytes, List.filled(10, 0));
      expect(requests, before);
    });

    test('a replay continues from the network after the saved start', () async {
      final url = await cache.playbackUri(source('big.mp4'), {}, isHls: false);
      await leave(url);
      final meta =
          jsonDecode(await (await indexes()).single.readAsString())
              as Map<String, dynamic>;
      final size = meta['size'] as int;

      // Straddles the end of the saved part: from the device, then the origin.
      final before = requests;
      final from = size - 5;
      final result = await get(url, range: 'bytes=$from-${size + 9}');
      expect(result.status, 206);
      expect(result.range, 'bytes $from-${size + 9}/${bigChunk * bigChunks}');
      expect(result.bytes, [
        for (var n = from; n <= size + 9; n++) expectedByte(n),
      ]);
      expect(requests, before + 1);
    });

    test('a reply that does not start at the first byte is not kept', () async {
      final url = await cache.playbackUri(source('big.mp4'), {}, isHls: false);
      await leave(url, range: 'bytes=${bigChunk * 4}-');

      await Future<void>.delayed(const Duration(seconds: 1));
      final names = root.listSync().map((e) => e.path).toList();
      expect(names.where((name) => name.endsWith('.json')), isEmpty);
      expect(names.where((name) => name.endsWith('.part')), isEmpty);
    });
  });

  test('replay uses persisted media bytes across cache instances', () async {
    final url = await cache.playbackUri(
      source('segment.ts?sig=a%2Bb'),
      {},
      isHls: false,
    );
    expect((await get(url)).bytes, [1, 2, 3, 4]);
    expect((await get(url)).bytes, [1, 2, 3, 4]);
    expect(requests, 1);
    await cache.dispose();
    cache = CdnVideoCache(directory: () async => root, cdnHost: '127.0.0.1');
    final next = await cache.playbackUri(
      source('segment.ts?sig=a%2Bb'),
      {},
      isHls: false,
    );
    expect((await get(next)).bytes, [1, 2, 3, 4]);
    expect(requests, 1);
  });

  test('a video served from a path without an extension is cached', () async {
    final url = await cache.playbackUri(
      source('0dc9e3c-6f4b/002c67ce'),
      {},
      isHls: false,
    );

    expect((await get(url)).bytes, [1, 2, 3, 4]);
    expect((await get(url)).bytes, [1, 2, 3, 4]);
    expect(requests, 1);
  });

  test('cached bytes are kept for hours, not days', () {
    expect(CdnVideoCache.maxAge, lessThanOrEqualTo(const Duration(hours: 24)));
    expect(
      CdnVideoCache.maxAge,
      greaterThanOrEqualTo(const Duration(hours: 1)),
    );
  });

  test('byte ranges cache separately with their response semantics', () async {
    final url = await cache.playbackUri(source('video.mp4'), {}, isHls: false);
    final first = await get(url, range: 'bytes=0-3');
    final second = await get(url, range: 'bytes=0-3');
    expect(first.status, 206);
    expect(second.status, 206);
    expect(second.range, 'bytes 0-3/8');
    expect(second.bytes, first.bytes);
    await get(url);
    expect(requests, 2);
  });

  test(
    'HLS playlists stay fresh and route segments and init maps through cache',
    () async {
      await cache.dispose();
      cache = CdnVideoCache(
        directory: () async => root,
        cdnHost: '127.0.0.1',
        playlistTtl: Duration.zero,
      );
      final url = await cache.playbackUri(source('main.m3u8'), {}, isHls: true);
      final playlist = utf8.decode((await get(url)).bytes);
      await get(url);
      expect(requests, 2);
      final segment = Uri.parse(
        playlist.split('\n').firstWhere((line) => line.startsWith('http')),
      );
      expect(cache.originalUri(segment), source('segment.ts?token=a%2Bb'));
      final init = Uri.parse(
        RegExp('URI="([^"]+)"').firstMatch(playlist)!.group(1)!,
      );
      expect(cache.originalUri(init), source('init.mp4'));
      await get(segment);
      await get(segment);
      expect(requests, 3);
    },
  );

  test('a playlist is not kept past the expiry of its signed URLs', () async {
    final past = await cache.playbackUri(
      source('signed-past.m3u8'),
      {},
      isHls: true,
    );
    await get(past);
    await get(past);
    expect(requests, 2);

    final future = await cache.playbackUri(
      source('signed-future.m3u8'),
      {},
      isHls: true,
    );
    await get(future);
    await get(future);
    expect(requests, 3);
  });

  test('finished playlists are reused briefly and then refetched', () async {
    await cache.dispose();
    cache = CdnVideoCache(
      directory: () async => root,
      cdnHost: '127.0.0.1',
      playlistTtl: const Duration(milliseconds: 300),
    );
    final url = await cache.playbackUri(source('main.m3u8'), {}, isHls: true);
    final first = utf8.decode((await get(url)).bytes);
    expect(utf8.decode((await get(url)).bytes), first);
    expect(requests, 1);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(utf8.decode((await get(url)).bytes), first);
    expect(requests, 2);
  });

  test(
    'playlists without an end marker or with no-store are never reused',
    () async {
      final live = await cache.playbackUri(source('api.m3u8'), {}, isHls: true);
      await get(live);
      await get(live);
      expect(requests, 2);
      cacheControl = 'no-store';
      final url = await cache.playbackUri(source('main.m3u8'), {}, isHls: true);
      await get(url);
      await get(url);
      expect(requests, 4);
    },
  );

  test('cached playlists are scoped to the request credentials', () async {
    final first = await cache.playbackUri(source('main.m3u8'), {
      'Cookie': 'a=1',
    }, isHls: true);
    await get(first);
    final second = await cache.playbackUri(source('main.m3u8'), {
      'Cookie': 'a=2',
    }, isHls: true);
    await get(second);
    expect(requests, 2);
  });

  test('no-store and zero max-age responses are not persisted', () async {
    final url = await cache.playbackUri(source('segment.ts'), {}, isHls: false);
    for (final control in ['no-store', 'no-cache', 'private', 'max-age=0']) {
      cacheControl = control;
      await get(url);
      await get(url);
    }
    expect(requests, 8);
    expect(await root.list().toList(), isEmpty);
  });

  test('different signed queries do not share cached data', () async {
    for (final sig in ['a', 'b']) {
      final url = await cache.playbackUri(
        source('segment.ts?sig=$sig'),
        {},
        isHls: false,
      );
      await get(url);
    }
    expect(requests, 2);
  });

  test(
    'rotating Azure SAS reuses bytes after CDN authorization and ETag validation',
    () async {
      for (final sig in ['a', 'b', 'b']) {
        final url = await cache.playbackUri(
          source(
            'segment.ts?sv=2025-01-01&sig=$sig&se=2099-01-01T00%3A00%3A00Z',
          ),
          {},
          isHls: false,
        );
        expect((await get(url)).bytes, [1, 2, 3, 4]);
      }
      // One body download, one HEAD to authorize the refreshed signature.
      expect(requests, 2);
    },
  );

  test('concurrent readers share an in-flight download', () async {
    final url = await cache.playbackUri(source('segment.ts'), {}, isHls: false);
    final results = await Future.wait(List.generate(4, (_) => get(url)));
    expect(results.every((result) => result.bytes.length == 4), isTrue);
    expect(requests, 1);
  });

  test(
    'a denied refreshed signature cannot read earlier cached bytes',
    () async {
      final first = await cache.playbackUri(
        source('segment.ts?sv=1&sig=allowed'),
        {},
        isHls: false,
      );
      await get(first);
      final denied = await cache.playbackUri(
        source('segment.ts?sv=1&sig=denied'),
        {},
        isHls: false,
      );
      final result = await get(denied);
      expect(result.status, 403);
      expect(result.bytes, isEmpty);
    },
  );

  test(
    'changed blob ETag downloads new bytes instead of reusing the old blob',
    () async {
      final first = await cache.playbackUri(
        source('segment.ts?sv=1&sig=a'),
        {},
        isHls: false,
      );
      await get(first);
      etag = '"video-v2"';
      payload = [5, 6, 7, 8];
      final next = await cache.playbackUri(
        source('segment.ts?sv=1&sig=b'),
        {},
        isHls: false,
      );
      expect((await get(next)).bytes, payload);
      expect(requests, 3);
    },
  );

  test(
    'authenticated API playlists stay fresh and credentials never reach CDN segments',
    () async {
      final api = source('api.m3u8').replace(host: 'localhost');
      final local = await cache.playbackUri(api, {
        'Cookie': 'access_token=test',
      }, isHls: true);
      final playlist = utf8.decode((await get(local)).bytes);
      expect(cookies['/user/api.m3u8'], 'access_token=test');
      final segment = Uri.parse(
        playlist.split('\n').firstWhere((line) => line.startsWith('http')),
      );
      await get(segment);
      await get(segment);
      expect(cookies['/user/segment.ts'], isNull);
      expect(requests, 2);
    },
  );

  test(
    'corrupt metadata is replaced by an ordinary network download',
    () async {
      final local = await cache.playbackUri(
        source('segment.ts'),
        {},
        isHls: false,
      );
      await get(local);
      final index =
          (await root
                      .list()
                      .where((file) => file.path.endsWith('.json'))
                      .toList())
                  .single
              as File;
      await index.writeAsString('broken');
      expect((await get(local)).bytes, [1, 2, 3, 4]);
      expect(requests, 2);
    },
  );

  test('startup removes interrupted downloads and orphaned media', () async {
    await File('${root.path}/interrupted.part').writeAsBytes([1, 2]);
    await File('${root.path}/orphan.data').writeAsBytes([1, 2]);
    await cache.playbackUri(source('segment.ts'), {}, isHls: false);
    expect(await root.list().toList(), isEmpty);
  });

  test('disk failures leave streaming functional', () async {
    await cache.dispose();
    cache = CdnVideoCache(
      directory: () async => throw const FileSystemException('unavailable'),
      cdnHost: '127.0.0.1',
    );
    final url = await cache.playbackUri(source('segment.ts'), {}, isHls: false);
    expect((await get(url)).bytes, [1, 2, 3, 4]);
    expect((await get(url)).bytes, [1, 2, 3, 4]);
    expect(requests, 2);
  });

  test('byte budget evicts the least recently used objects', () async {
    await cache.dispose();
    cache = CdnVideoCache(
      directory: () async => root,
      cdnHost: '127.0.0.1',
      maxBytes: 4,
    );
    final first = await cache.playbackUri(source('a.ts'), {}, isHls: false);
    final second = await cache.playbackUri(source('b.ts'), {}, isHls: false);
    await get(first);
    await get(second);
    await get(second);
    expect(requests, 2);
    await get(first);
    expect(requests, 3);
  });

  test('playlist rewriting resolves variants, keys and external references', () {
    final text =
        '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\n#EXT-X-MEDIA:URI="audio/list.m3u8"\n../variant.m3u8\n#EXT-X-KEY:URI="skd://key"';
    final seen = <Uri>[];
    final rewritten = CdnVideoCache.rewritePlaylist(
      text,
      Uri.parse('https://dev-blob.veryfyd.com/user/hls/main.m3u8'),
      (uri) {
        seen.add(uri);
        return uri;
      },
    );
    expect(seen.map((uri) => uri.path), [
      '/user/hls/key.bin',
      '/user/hls/audio/list.m3u8',
      '/user/variant.m3u8',
    ]);
    expect(rewritten, contains('URI="skd://key"'));
  });

  group('capVariantResolution', () {
    const master =
        '#EXTM3U\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=1400000,RESOLUTION=854x480\n'
        '480p/index.m3u8\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=2800000,RESOLUTION=1280x720\n'
        '720p/index.m3u8\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080\n'
        '1080p/index.m3u8\n';

    test('hides variants taller than 720p', () {
      final capped = CdnVideoCache.capVariantResolution(master);

      expect(capped, contains('480p/index.m3u8'));
      expect(capped, contains('720p/index.m3u8'));
      expect(capped, isNot(contains('1080p')));
      expect(capped, isNot(contains('RESOLUTION=1920x1080')));
      expect(capped, startsWith('#EXTM3U'));
    });

    test('a 720 x 1280 portrait video counts as 720p', () {
      const portrait =
          '#EXTM3U\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=2800000,RESOLUTION=720x1280\n'
          'a/index.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1080x1920\n'
          'b/index.m3u8\n';

      final capped = CdnVideoCache.capVariantResolution(portrait);

      expect(capped, contains('a/index.m3u8'));
      expect(capped, isNot(contains('b/index.m3u8')));
    });

    test('keeps the smallest variant when every one is too tall', () {
      const tall =
          '#EXTM3U\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=9000000,RESOLUTION=3840x2160\n'
          'uhd/index.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080\n'
          'hd/index.m3u8\n';

      final capped = CdnVideoCache.capVariantResolution(tall);

      expect(capped, contains('hd/index.m3u8'));
      expect(capped, isNot(contains('uhd/index.m3u8')));
    });

    test('leaves media playlists, unlabelled variants and a disabled cap', () {
      const media = '#EXTM3U\n#EXTINF:2,\nsegment0.ts\n#EXT-X-ENDLIST\n';
      const unlabelled =
          '#EXTM3U\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=1400000\n'
          'a/index.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=5000000\n'
          'b/index.m3u8\n';

      expect(CdnVideoCache.capVariantResolution(media), media);
      expect(CdnVideoCache.capVariantResolution(unlabelled), unlabelled);
      expect(
        CdnVideoCache.capVariantResolution(master, maxShortSide: 0),
        master,
      );
    });

    test('keeps audio renditions and other tags', () {
      const withAudio =
          '#EXTM3U\n'
          '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",URI="audio/index.m3u8"\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=2800000,RESOLUTION=1280x720,AUDIO="a"\n'
          '720p/index.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080,AUDIO="a"\n'
          '1080p/index.m3u8\n';

      final capped = CdnVideoCache.capVariantResolution(withAudio);

      expect(capped, contains('#EXT-X-MEDIA:TYPE=AUDIO'));
      expect(capped, contains('720p/index.m3u8'));
      expect(capped, isNot(contains('1080p/index.m3u8')));
    });

    test('works with Windows line endings', () {
      final crlf = master.replaceAll('\n', '\r\n');

      final capped = CdnVideoCache.capVariantResolution(crlf);

      expect(capped, isNot(contains('1080p')));
      expect(capped, contains('720p/index.m3u8'));
    });
  });

  test('the proxy serves a master playlist capped at 720p', () async {
    cacheControl = 'no-store';
    final url = await cache.playbackUri(
      source('cap-master.m3u8'),
      {},
      isHls: true,
    );

    // The kept variants are addressed through the proxy, with the real URL
    // inside the query, so compare the decoded text.
    final body = Uri.decodeFull(utf8.decode((await get(url)).bytes));

    expect(body, contains('480p/index.m3u8'));
    expect(body, contains('720p/index.m3u8'));
    expect(body, isNot(contains('1080p')));
    // The variants it kept still go through the proxy.
    expect(body, contains('127.0.0.1'));
  });

  test('the cap can be turned off', () async {
    await cache.dispose();
    cache = CdnVideoCache(
      directory: () async => root,
      cdnHost: '127.0.0.1',
      maxVariantShortSide: 0,
    );
    cacheControl = 'no-store';
    final url = await cache.playbackUri(
      source('cap-master.m3u8'),
      {},
      isHls: true,
    );

    final body = Uri.decodeFull(utf8.decode((await get(url)).bytes));

    expect(body, contains('1080p'));
  });

  group('saving the start of an upcoming video', () {
    // The tests below are written for a fifth of the video; the default
    // share is covered by its own test at the end of this group.
    Future<void> save(Uri uri, {bool isHls = false, int maxBytes = 12 << 20}) =>
        cache.prefetchStart(
          uri,
          {},
          isHls: isHls,
          maxBytes: maxBytes,
          fraction: 0.2,
        );

    test('by default the first half is saved, up to the byte limit', () async {
      final uri = source('ranged.mp4?sig=a%2Bb');
      await cache.prefetchStart(uri, {}, isHls: false);
      expect(CdnVideoCache.prefetchFraction, 0.5);
      // One probe and one fetch of the first 500 bytes.
      expect(rangedRequests, ['bytes=0-0', 'bytes=0-499']);
    });

    test('what arrived is kept when the save is cut short', () async {
      final uri = source('big.mp4?sig=a%2Bb');
      final started = DateTime.now();
      // Stops after a moment: a few MB arrived of the 10 MB that was wanted.
      await cache.prefetchStart(
        uri,
        {},
        isHls: false,
        shouldContinue:
            () => DateTime.now().difference(started).inMilliseconds < 200,
      );

      final indexes =
          root
              .listSync()
              .whereType<File>()
              .where((file) => file.path.endsWith('.json'))
              .toList();
      expect(indexes, hasLength(1));
      final meta =
          jsonDecode(await indexes.single.readAsString())
              as Map<String, dynamic>;
      expect(meta['size'], greaterThanOrEqualTo(CdnVideoCache.minPartialBytes));
      expect(meta['size'], lessThan(CdnVideoCache.maxPrefetchBytes));
      expect(meta['total'], bigChunk * bigChunks);

      // Inside what was kept: answered from the device.
      final before = requests;
      final url = await cache.playbackUri(uri, {}, isHls: false);
      final head = await get(url, range: 'bytes=0-9');
      expect(head.status, 206);
      expect(head.bytes, List.filled(10, 0));
      expect(requests, before);
    });

    test('a file keeps its first 20% and plays through as one reply', () async {
      final uri = source('ranged.mp4?sig=a%2Bb');
      await save(uri);
      // One probe and one fetch of the first 200 bytes.
      expect(rangedRequests, ['bytes=0-0', 'bytes=0-199']);

      rangedRequests.clear();
      final url = await cache.playbackUri(uri, {}, isHls: false);
      final reply = await get(url, range: 'bytes=0-');

      expect(reply.status, 206);
      expect(reply.range, 'bytes 0-999/1000');
      expect(reply.bytes, rangedFile);
      // Only the part after the saved start came from the network.
      expect(rangedRequests, ['bytes=200-999']);
    });

    test('a range inside the saved start needs no network', () async {
      final uri = source('ranged.mp4?sig=a%2Bb');
      await save(uri);
      rangedRequests.clear();

      final url = await cache.playbackUri(uri, {}, isHls: false);
      final reply = await get(url, range: 'bytes=10-59');

      expect(reply.status, 206);
      expect(reply.range, 'bytes 10-59/1000');
      expect(reply.bytes, rangedFile.sublist(10, 60));
      expect(rangedRequests, isEmpty);
    });

    test('a range past the saved start is left to the network', () async {
      final uri = source('ranged.mp4?sig=a%2Bb');
      await save(uri);
      rangedRequests.clear();

      final url = await cache.playbackUri(uri, {}, isHls: false);
      final reply = await get(url, range: 'bytes=500-599');

      expect(reply.bytes, rangedFile.sublist(500, 600));
      expect(rangedRequests, ['bytes=500-599']);
    });

    test(
      'the whole reply is kept, so playing again needs no network',
      () async {
        final uri = source('ranged.mp4?sig=a%2Bb');
        await save(uri);
        final url = await cache.playbackUri(uri, {}, isHls: false);
        await get(url, range: 'bytes=0-');
        rangedRequests.clear();

        final again = await get(url, range: 'bytes=0-');

        expect(again.bytes, rangedFile);
        expect(rangedRequests, isEmpty);
      },
    );

    test('never keeps more than the byte limit', () async {
      final uri = source('ranged.mp4?sig=a%2Bb');
      await save(uri, maxBytes: 50);
      expect(rangedRequests, ['bytes=0-0', 'bytes=0-49']);

      rangedRequests.clear();
      final url = await cache.playbackUri(uri, {}, isHls: false);
      final reply = await get(url, range: 'bytes=0-');

      expect(reply.bytes, rangedFile);
      expect(rangedRequests, ['bytes=50-999']);
    });

    test(
      'a server that ignores ranges saves nothing and still plays',
      () async {
        rangedHonoursRange = false;
        final uri = source('ranged.mp4?sig=a%2Bb');
        await save(uri);
        rangedRequests.clear();

        final url = await cache.playbackUri(uri, {}, isHls: false);
        final reply = await get(url);

        expect(reply.bytes, rangedFile);
      },
    );

    test('a changed file is not stitched onto the saved start', () async {
      final uri = source('ranged.mp4?sig=a%2Bb');
      await save(uri);
      etag = '"video-v2"';
      rangedRequests.clear();

      final url = await cache.playbackUri(uri, {}, isHls: false);
      final reply = await get(url, range: 'bytes=0-');

      // The prefix no longer matches the file: it is served by the network.
      expect(reply.bytes, rangedFile);
      expect(rangedRequests, ['bytes=200-999', 'bytes=0-']);
    });

    test('an HLS stream keeps its first 20% of segments', () async {
      final uri = source('ten.m3u8');
      await save(uri, isHls: true);
      final fetched = requests;

      final url = await cache.playbackUri(uri, {}, isHls: true);
      final playlist = utf8.decode((await get(url)).bytes);
      final segmentLines =
          playlist
              .split('\n')
              .where((line) => line.startsWith('http') && line.contains('.ts'))
              .toList();
      final init = RegExp(r'URI="([^"]+)"').firstMatch(playlist)!.group(1)!;

      // 20% of 10 segments is 2; the init map is kept as well.
      for (final line in [init, ...segmentLines.take(2)]) {
        expect((await get(Uri.parse(line))).status, 200);
      }
      expect(requests, fetched);

      // A later segment was not saved.
      expect((await get(Uri.parse(segmentLines[5]))).status, 200);
      expect(requests, fetched + 1);
    });

    test('a failure is swallowed and playback still works', () async {
      await cache.prefetchStart(
        Uri.parse('http://127.0.0.1:1/user/none.mp4?sig=x'),
        {},
        isHls: false,
      );
      await cache.prefetchStart(source('ten.m3u8?sig=denied'), {}, isHls: true);

      final url = await cache.playbackUri(
        source('segment.ts'),
        {},
        isHls: false,
      );
      expect((await get(url)).bytes, [1, 2, 3, 4]);
    });

    test(
      'waits while a watched video needs the network, then goes on',
      () async {
        await cache.dispose();
        var waiting = true;
        cache = CdnVideoCache(
          directory: () async => root,
          cdnHost: '127.0.0.1',
          playerIsWaiting: () => waiting,
        );

        final saving = cache.prefetchStart(
          source('ranged.mp4?sig=a%2Bb'),
          {},
          isHls: false,
          fraction: 0.2,
        );
        await Future<void>.delayed(const Duration(milliseconds: 700));
        expect(rangedRequests, isEmpty);

        waiting = false;
        await saving;
        expect(rangedRequests, ['bytes=0-0', 'bytes=0-199']);
      },
    );

    test('stops when the video is no longer upcoming', () async {
      await cache.prefetchStart(
        source('ranged.mp4?sig=a%2Bb'),
        {},
        isHls: false,
        shouldContinue: () => false,
      );

      expect(rangedRequests.length, lessThanOrEqualTo(1));
    });
  });
}
