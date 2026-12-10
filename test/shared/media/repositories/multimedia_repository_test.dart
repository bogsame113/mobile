import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:veryfyd/shared/media/repositories/multimedia_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  late MockApiClient apiClient;
  late MultimediaRepository repository;

  setUp(() {
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    apiClient = MockApiClient();
    repository = MultimediaRepository(apiClient: apiClient);
    MultimediaRepository.clearPlaybackCache();
  });

  test(
    'getVideoPlaybackState normalizes proxy-broken playlist_url from ensure-hls-playback',
    () async {
      when(
        () => apiClient.post(
          '/multimedia/video-playback-state',
          data: {
            'container_name': 'user',
            'file_id': 'user-1/video.mp4',
            'force_regenerate': false,
          },
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(
            path: '/multimedia/video-playback-state',
          ),
          statusCode: 200,
          data: {
            'status': 'ready',
            'preview_url': 'https://cdn.example.com/video.mp4?sig=preview',
            'playlist_url':
                'http://localhost/hls/playlist.m3u8?container_name=user&file_id=user-1/video.mp4',
            'playlist_blob_name': 'hls/user-1/video/index.m3u8',
            'hls_prefix': 'hls/user-1/video',
          },
        ),
      );

      final playbackState = await repository.getVideoPlaybackState(
        'user',
        'user-1/video.mp4',
      );

      expect(playbackState.status, VideoPlaybackStatus.ready);
      expect(
        playbackState.playbackUrl,
        'http://localhost:18080/v1/multimedia/hls/playlist.m3u8?container_name=user&file_id=user-1%2Fvideo.mp4',
      );
      expect(
        playbackState.previewUrl,
        'https://cdn.example.com/video.mp4?sig=preview',
      );
      expect(playbackState.streamMode, 'hls');
      expect(playbackState.shouldPoll, isFalse);
      expect(playbackState.pollInterval, Duration.zero);
    },
  );

  test(
    'resolveVideoPlaybackUrl keeps signed backend playlist_url when present',
    () async {
      when(
        () => apiClient.post(
          '/multimedia/video-playback-state',
          data: {
            'container_name': 'user',
            'file_id': 'user-1/video.mp4',
            'force_regenerate': false,
          },
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(
            path: '/multimedia/video-playback-state',
          ),
          statusCode: 200,
          data: {
            'status': 'ready',
            'playlist_url':
                'https://dev.veryfyd.com/v1/multimedia/hls/playlist.m3u8?container_name=user&file_id=user-1%2Fvideo.mp4&token=signed-token',
          },
        ),
      );

      final resolved = await repository.resolveVideoPlaybackUrl(
        'user',
        'user-1/video.mp4',
      );

      expect(
        resolved,
        'https://dev.veryfyd.com/v1/multimedia/hls/playlist.m3u8?container_name=user&file_id=user-1%2Fvideo.mp4&token=signed-token',
      );
    },
  );

  test(
    'resolveVideoPlaybackUrl builds canonical API playlist path from ready payload without raw playlist_url',
    () async {
      when(
        () => apiClient.post(
          '/multimedia/video-playback-state',
          data: {
            'container_name': 'user',
            'file_id': 'user-1/video.mp4',
            'force_regenerate': false,
          },
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(
            path: '/multimedia/video-playback-state',
          ),
          statusCode: 200,
          data: {
            'status': 'ready',
            'playlist_blob_name': 'hls/user-1/video/index.m3u8',
            'hls_prefix': 'hls/user-1/video',
          },
        ),
      );

      final resolved = await repository.resolveVideoPlaybackUrl(
        'user',
        'user-1/video.mp4',
      );

      expect(
        resolved,
        'http://localhost:18080/v1/multimedia/hls/playlist.m3u8?container_name=user&file_id=user-1%2Fvideo.mp4',
      );
    },
  );

  test(
    'getVideoPlaybackState returns processing status without falling back to legacy media',
    () async {
      when(
        () => apiClient.post(
          '/multimedia/video-playback-state',
          data: {
            'container_name': 'user',
            'file_id': 'user-1/video.mp4',
            'force_regenerate': false,
          },
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(
            path: '/multimedia/video-playback-state',
          ),
          statusCode: 200,
          data: const {
            'status': 'processing',
            'message': 'Video is being processed',
            'preview_url': 'https://cdn.example.com/video.mp4?sig=preview',
            'status_url':
                '/v1/multimedia/hls-url?container_name=user&file_id=user-1%2Fvideo.mp4',
            'stream_mode': 'direct-preview',
            'should_poll': true,
            'poll_interval_ms': 1500,
          },
        ),
      );

      final playbackState = await repository.getVideoPlaybackState(
        'user',
        'user-1/video.mp4',
      );

      expect(playbackState.status, VideoPlaybackStatus.processing);
      expect(playbackState.isProcessing, isTrue);
      expect(playbackState.playbackUrl, isEmpty);
      expect(
        playbackState.previewUrl,
        'https://cdn.example.com/video.mp4?sig=preview',
      );
      expect(playbackState.message, 'Video is being processed');
      expect(playbackState.streamMode, 'direct-preview');
      expect(playbackState.shouldPoll, isTrue);
      expect(playbackState.pollInterval, const Duration(milliseconds: 1500));
    },
  );

  test('resolveVideoPlaybackUrl returns null while HLS is pending', () async {
    when(
      () => apiClient.post(
        '/multimedia/video-playback-state',
        data: {
          'container_name': 'user',
          'file_id': 'user-1/video.mp4',
          'force_regenerate': false,
        },
      ),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(
          path: '/multimedia/video-playback-state',
        ),
        statusCode: 200,
        data: const {
          'status': 'pending',
          'message': 'Video queued for processing',
        },
      ),
    );

    final resolved = await repository.resolveVideoPlaybackUrl(
      'user',
      'user-1/video.mp4',
    );

    expect(resolved, isNull);
  });

  test('getVideoPlaybackState accepts direct HLS URLs only', () async {
    final readyState = await repository.getVideoPlaybackState(
      'user',
      'https://cdn.example.com/video/index.m3u8?sig=hls',
    );
    final unavailableState = await repository.getVideoPlaybackState(
      'user',
      'https://cdn.example.com/video.mp4?sig=direct',
    );

    expect(readyState.status, VideoPlaybackStatus.ready);
    expect(
      readyState.playbackUrl,
      'https://cdn.example.com/video/index.m3u8?sig=hls',
    );
    expect(unavailableState.status, VideoPlaybackStatus.unavailable);
    expect(unavailableState.playbackUrl, isEmpty);
  });

  group('playback state retries', () {
    final request = RequestOptions(path: '/multimedia/video-playback-state');
    final readyResponse = Response(
      requestOptions: request,
      statusCode: 200,
      data: {
        'status': 'pending',
        'preview_url': 'https://cdn.example.com/video.mp4?sig=preview',
      },
    );

    setUp(() {
      MultimediaRepository.playbackStateRetryDelay = Duration.zero;
    });

    tearDown(() {
      MultimediaRepository.playbackStateRetryDelay = const Duration(
        milliseconds: 600,
      );
    });

    test('a dropped request is retried instead of failing the card', () async {
      var calls = 0;
      when(() => apiClient.post(any(), data: any(named: 'data'))).thenAnswer((
        _,
      ) async {
        calls++;
        if (calls < 3) {
          throw DioException(
            requestOptions: request,
            type: DioExceptionType.connectionTimeout,
          );
        }
        return readyResponse;
      });

      final state = await repository.getVideoPlaybackState(
        'user',
        'user-1/video.mp4',
      );

      expect(calls, 3);
      expect(state.status, VideoPlaybackStatus.pending);
      expect(state.previewUrl, 'https://cdn.example.com/video.mp4?sig=preview');
    });

    test('gives up after three attempts with the same message', () async {
      var calls = 0;
      when(() => apiClient.post(any(), data: any(named: 'data'))).thenAnswer((
        _,
      ) async {
        calls++;
        throw DioException(
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: 503),
          type: DioExceptionType.badResponse,
        );
      });

      final state = await repository.getVideoPlaybackState(
        'user',
        'user-1/video.mp4',
      );

      expect(calls, 3);
      expect(state.status, VideoPlaybackStatus.unavailable);
      expect(state.message, 'Unable to determine HLS playback status.');
    });

    test('an auth or missing-file error is not retried', () async {
      var calls = 0;
      when(() => apiClient.post(any(), data: any(named: 'data'))).thenAnswer((
        _,
      ) async {
        calls++;
        throw DioException(
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: 404),
          type: DioExceptionType.badResponse,
        );
      });

      await repository.getVideoPlaybackState('user', 'user-1/video.mp4');

      expect(calls, 1);
    });

    test('a regenerate request is never repeated', () async {
      var calls = 0;
      when(() => apiClient.post(any(), data: any(named: 'data'))).thenAnswer((
        _,
      ) async {
        calls++;
        throw DioException(
          requestOptions: request,
          type: DioExceptionType.connectionTimeout,
        );
      });

      await repository.getVideoPlaybackState(
        'user',
        'user-1/video.mp4',
        forceRegenerate: true,
      );

      expect(calls, 1);
    });
  });

  group('a playback state that is not ready', () {
    final request = RequestOptions(path: '/multimedia/video-playback-state');
    late DateTime now;
    var calls = 0;
    var answer = <String, dynamic>{};

    setUp(() {
      now = DateTime.utc(2026, 10, 26);
      MultimediaRepository.now = () => now;
      calls = 0;
      when(() => apiClient.post(any(), data: any(named: 'data'))).thenAnswer((
        _,
      ) async {
        calls++;
        return Response(requestOptions: request, statusCode: 200, data: answer);
      });
    });

    tearDown(() {
      MultimediaRepository.now = DateTime.now;
    });

    Future<VideoPlaybackState> ask([String fileId = 'user-1/video.mp4']) =>
        repository.getVideoPlaybackState('user', fileId);

    void later(Duration time) => now = now.add(time);

    test('is reused for the poll interval the server gave', () async {
      answer = {
        'status': 'processing',
        'should_poll': true,
        'poll_interval_ms': 1500,
      };

      final first = await ask();
      later(const Duration(milliseconds: 1499));
      expect(await ask(), same(first));
      expect(calls, 1);

      later(const Duration(milliseconds: 1));
      final again = await ask();
      expect(calls, 2);
      expect(again.status, VideoPlaybackStatus.processing);
    });

    test('is reused for the retry delay without an interval', () async {
      answer = {'status': 'failed', 'message': 'Video processing failed'};

      final first = await ask();
      later(const Duration(milliseconds: 599));
      expect(await ask(), same(first));
      expect(calls, 1);
      expect(first.status, VideoPlaybackStatus.failed);

      later(const Duration(milliseconds: 1));
      await ask();
      expect(calls, 2);
    });

    test('a long poll interval wins over the retry delay', () async {
      answer = {'status': 'pending', 'poll_interval_ms': 5000};

      await ask();
      later(const Duration(seconds: 4));
      await ask();
      expect(calls, 1);

      later(const Duration(seconds: 1));
      await ask();
      expect(calls, 2);
    });

    test('a regenerate request is never answered from it', () async {
      answer = {'status': 'failed'};
      await ask();

      await repository.getVideoPlaybackState(
        'user',
        'user-1/video.mp4',
        forceRegenerate: true,
      );

      expect(calls, 2);
      verify(
        () => apiClient.post(
          '/multimedia/video-playback-state',
          data: {
            'container_name': 'user',
            'file_id': 'user-1/video.mp4',
            'force_regenerate': true,
          },
        ),
      ).called(1);
    });

    test('is kept for one video, not for another', () async {
      answer = {'status': 'processing', 'poll_interval_ms': 1500};

      await ask('user-1/a.mp4');
      await ask('user-1/b.mp4');
      expect(calls, 2);

      await ask('user-1/a.mp4');
      await ask('user-1/b.mp4');
      expect(calls, 2);
    });

    test('is forgotten when the playback cache is cleared', () async {
      answer = {'status': 'processing', 'poll_interval_ms': 1500};
      await ask();

      MultimediaRepository.clearPlaybackCache();
      await ask();

      expect(calls, 2);
    });

    test('is replaced by the ready answer, which is kept as before', () async {
      answer = {'status': 'processing', 'poll_interval_ms': 1500};
      await ask();

      later(const Duration(seconds: 2));
      answer = {
        'status': 'ready',
        'playlist_blob_name': 'hls/user-1/video/index.m3u8',
        'hls_prefix': 'hls/user-1/video',
      };
      final ready = await ask();
      expect(ready.isReady, isTrue);
      expect(calls, 2);

      later(const Duration(minutes: 9));
      expect((await ask()).isReady, isTrue);
      expect(calls, 2);
    });

    test('is not kept when the request itself failed', () async {
      when(() => apiClient.post(any(), data: any(named: 'data'))).thenAnswer((
        _,
      ) async {
        calls++;
        throw DioException(
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: 404),
          type: DioExceptionType.badResponse,
        );
      });

      final first = await ask();
      final second = await ask();

      expect(first.status, VideoPlaybackStatus.unavailable);
      expect(second.status, VideoPlaybackStatus.unavailable);
      expect(calls, 2);
    });
  });
}
