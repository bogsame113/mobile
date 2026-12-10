import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/api/request_limiter.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

void main() {
  test('original fallback is refreshed after background generation', () async {
    ImageRepository.clearAllCache();
    addTearDown(ImageRepository.clearAllCache);
    final api = _MockApiClient();
    var now = DateTime.utc(2026, 10, 9);
    final repo = ImageRepository(apiClient: api, now: () => now);
    var calls = 0;
    when(
      () => api.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer((_) async {
      calls++;
      return Response<dynamic>(
        requestOptions: RequestOptions(path: '/multimedia/get-image-url'),
        statusCode: 200,
        data: {
          'image_url':
              calls == 1
                  ? 'https://example.com/user/photo.jpg'
                  : 'https://example.com/user/variants/w1080/photo.jpg.webp',
          if (calls > 1) 'is_variant': true,
        },
      );
    });

    final original = await repo.getImageFileUrl('user', 'photo', width: 1080);
    now = now.add(const Duration(seconds: 29));
    expect(
      await repo.getImageFileUrl('user', 'photo', width: 1080),
      same(original),
    );
    expect(calls, 1);
    now = now.add(const Duration(seconds: 1));
    final variant = await repo.getImageFileUrl('user', 'photo', width: 1080);
    expect(variant.imageUrl, contains('/variants/w1080/'));
    expect(calls, 2);
    now = now.add(const Duration(minutes: 1));
    expect(
      await repo.getImageFileUrl('user', 'photo', width: 1080),
      same(variant),
    );
    expect(calls, 2);
  });

  group('an answer without a variant', () {
    late _MockApiClient api;
    late DateTime now;
    late ImageRepository repo;
    var calls = 0;
    var answer = <String, dynamic>{};

    setUp(() {
      ImageRepository.clearAllCache();
      api = _MockApiClient();
      now = DateTime.utc(2026, 10, 9);
      repo = ImageRepository(apiClient: api, now: () => now);
      calls = 0;
      answer = {};
      when(
        () => api.get(any(), queryParameters: any(named: 'queryParameters')),
      ).thenAnswer((_) async {
        calls++;
        // What the server answers when it has no variant: the original.
        return Response<dynamic>(
          requestOptions: RequestOptions(path: '/multimedia/get-image-url'),
          statusCode: 200,
          data: {'image_url': 'https://example.com/user/photo.jpg', ...answer},
        );
      });
    });

    tearDown(ImageRepository.clearAllCache);

    Map<String, dynamic> stored(Map<String, dynamic> dimensions) => {
      'metadata': {'dimensions': dimensions},
    };

    Map<String, dynamic> sized(int width, int height) =>
        stored({'width': width, 'height': height, 'aspect_ratio': '1:1'});

    /// The requests made for a picture asked for twice, 31 s apart.
    Future<int> requestsInTwoAsks({int width = 480}) async {
      await repo.getImageFileUrl('user', 'photo', width: width);
      now = now.add(const Duration(seconds: 31));
      await repo.getImageFileUrl('user', 'photo', width: width);
      return calls;
    }

    test('a source that fits the width keeps its original for good', () async {
      answer = sized(400, 300);

      final first = await repo.getImageFileUrl('user', 'photo', width: 480);
      for (final later in [
        const Duration(seconds: 31),
        const Duration(minutes: 30),
      ]) {
        now = now.add(later);
        expect(
          await repo.getImageFileUrl('user', 'photo', width: 480),
          same(first),
        );
      }

      expect(calls, 1);
    });

    test('a source exactly as wide as the width fits too', () async {
      answer = sized(480, 480);

      expect(await requestsInTwoAsks(), 1);
    });

    test('a wider source is asked again: its variant is being made', () async {
      answer = sized(2000, 1500);

      expect(await requestsInTwoAsks(), 2);
    });

    test('the larger side counts: a tall photo is not a small one', () async {
      answer = sized(300, 900);

      expect(await requestsInTwoAsks(), 2);
    });

    test('the width asked for decides, as on the server', () async {
      answer = sized(600, 400);

      expect(await requestsInTwoAsks(width: 720), 1, reason: 'fits 720');
      calls = 0;
      expect(await requestsInTwoAsks(width: 480), 2, reason: 'not 480');
    });

    test('without dimensions it is asked again after 30 s', () async {
      expect(await requestsInTwoAsks(), 2);
    });

    test('with one side known only it is asked again after 30 s', () async {
      answer = stored({'width': 300});

      expect(await requestsInTwoAsks(), 2);
    });
  });

  group('a cached URL', () {
    // The server signs every image URL for one hour (the original and the
    // variants alike), so none is kept for longer than 50 minutes: a mount
    // never gets a URL that is about to stop working.
    late _MockApiClient api;
    late DateTime now;
    late ImageRepository repo;
    var calls = 0;
    var failing = false;
    var answer = <String, dynamic>{};

    setUp(() {
      ImageRepository.clearAllCache();
      api = _MockApiClient();
      now = DateTime.utc(2026, 10, 26, 12);
      repo = ImageRepository(apiClient: api, now: () => now);
      calls = 0;
      failing = false;
      answer = {};
      when(
        () => api.get(any(), queryParameters: any(named: 'queryParameters')),
      ).thenAnswer((_) async {
        calls++;
        if (failing) {
          throw DioException(
            requestOptions: RequestOptions(path: '/multimedia/get-image-url'),
          );
        }
        return Response<dynamic>(
          requestOptions: RequestOptions(path: '/multimedia/get-image-url'),
          statusCode: 200,
          data: {
            'image_url': 'https://example.com/user/photo.jpg?sig=$calls',
            ...answer,
          },
        );
      });
    });

    tearDown(ImageRepository.clearAllCache);

    /// Asks twice, 49 min 59 s apart, then once more a second later.
    Future<void> expectsFiftyMinutes({int? width}) async {
      final first = await repo.getImageFileUrl('user', 'photo', width: width);
      now = now.add(const Duration(minutes: 49, seconds: 59));
      expect(
        await repo.getImageFileUrl('user', 'photo', width: width),
        same(first),
      );
      expect(calls, 1);

      now = now.add(const Duration(seconds: 1));
      final fresh = await repo.getImageFileUrl('user', 'photo', width: width);
      expect(calls, 2);
      expect(fresh.imageUrl, endsWith('sig=2'));
    }

    test('of a variant is asked for again after 50 minutes', () async {
      answer = {'is_variant': true};

      await expectsFiftyMinutes(width: 480);
    });

    test('of an original that fits the width expires too', () async {
      answer = {
        'metadata': {
          'dimensions': {'width': 400, 'height': 300, 'aspect_ratio': '4:3'},
        },
      };

      await expectsFiftyMinutes(width: 480);
    });

    test('of an original asked without a width too', () async {
      await expectsFiftyMinutes();
    });

    test('is not given out by buildImageUrl after 50 minutes either', () async {
      Environment.initialize(apiBaseUrl: 'https://api.example.com/v1');
      ImageRepository.clock = () => now;
      addTearDown(() => ImageRepository.clock = DateTime.now);
      await repo.getImageFileUrl('user', 'photo');
      expect(
        ImageRepository.buildImageUrl('user', 'photo', 'sm'),
        endsWith('sig=1'),
      );

      now = now.add(const Duration(minutes: 50));
      expect(
        ImageRepository.buildImageUrl('user', 'photo', 'sm'),
        'https://api.example.com/v1/multimedia/user/photo',
      );
    });

    test('that ran out is still given out when asking again fails', () async {
      answer = {'is_variant': true};
      final first = await repo.getImageFileUrl('user', 'photo', width: 480);
      expect(first.imageUrl, endsWith('sig=1'));

      now = now.add(const Duration(minutes: 50));
      failing = true;
      final again = await repo.getImageFileUrl('user', 'photo', width: 480);

      // Still signed for ten minutes: better than an error picture.
      expect(again.imageUrl, endsWith('sig=1'));
      expect(calls, 2);
    });

    test(
      'that ran out is asked for again at once after such a failure',
      () async {
        answer = {'is_variant': true};
        await repo.getImageFileUrl('user', 'photo', width: 480);
        now = now.add(const Duration(minutes: 50));
        failing = true;
        await repo.getImageFileUrl('user', 'photo', width: 480);

        failing = false;
        final fresh = await repo.getImageFileUrl('user', 'photo', width: 480);

        expect(calls, 3);
        expect(fresh.imageUrl, endsWith('sig=3'));
        await repo.getImageFileUrl('user', 'photo', width: 480);
        expect(calls, 3, reason: 'the new answer replaced the old one');
      },
    );

    test('is asked for again after the cache is cleared, as before', () async {
      await repo.getImageFileUrl('user', 'photo');
      ImageRepository.clearAllCache();
      await repo.getImageFileUrl('user', 'photo');

      expect(calls, 2);
    });
  });

  group('a failed lookup', () {
    late _MockApiClient api;
    late DateTime now;
    late ImageRepository repo;
    var calls = 0;

    setUp(() {
      ImageRepository.clearAllCache();
      api = _MockApiClient();
      now = DateTime.utc(2026, 10, 9);
      repo = ImageRepository(apiClient: api, now: () => now);
      calls = 0;
      when(
        () => api.get(any(), queryParameters: any(named: 'queryParameters')),
      ).thenAnswer((_) async {
        calls++;
        if (calls <= 2) throw DioException(requestOptions: RequestOptions());
        return Response<dynamic>(
          requestOptions: RequestOptions(path: '/multimedia/get-image-url'),
          statusCode: 200,
          data: {'image_url': 'https://example.com/user/photo.jpg'},
        );
      });
    });

    tearDown(ImageRepository.clearAllCache);

    test(
      'is not asked for again straight away, but is after a while',
      () async {
        await expectLater(
          repo.getImageFileUrl('user', 'photo'),
          throwsException,
        );
        expect(calls, 1);

        // A card that rebuilds or scrolls back asks again: no new request.
        for (var i = 0; i < 5; i++) {
          now = now.add(const Duration(seconds: 1));
          await expectLater(
            repo.getImageFileUrl('user', 'photo'),
            throwsException,
          );
        }
        expect(calls, 1);

        now = now.add(const Duration(seconds: 10));
        await expectLater(
          repo.getImageFileUrl('user', 'photo'),
          throwsException,
        );
        expect(calls, 2);

        now = now.add(const Duration(seconds: 11));
        final model = await repo.getImageFileUrl('user', 'photo');
        expect(model.imageUrl, 'https://example.com/user/photo.jpg');
        expect(calls, 3);
      },
    );

    test('does not hold back a different picture', () async {
      await expectLater(repo.getImageFileUrl('user', 'a'), throwsException);
      await expectLater(repo.getImageFileUrl('user', 'b'), throwsException);
      expect(calls, 2);
    });

    test('is asked for again after the cache is cleared', () async {
      await expectLater(repo.getImageFileUrl('user', 'photo'), throwsException);
      ImageRepository.clearAllCache();
      await expectLater(repo.getImageFileUrl('user', 'photo'), throwsException);
      expect(calls, 2);
    });
  });

  group('ImageRepository.variantWidthFor', () {
    test('small thumbnails get the 480 px variant', () {
      expect(ImageRepository.variantWidthFor(40), 480);
      expect(ImageRepository.variantWidthFor(240), 480);
      expect(ImageRepository.variantWidthFor(266), 480);
    });

    test('a full-width phone card gets 720, not 1080', () {
      expect(ImageRepository.variantWidthFor(270), 720);
      expect(ImageRepository.variantWidthFor(360), 720);
      expect(ImageRepository.variantWidthFor(390), 720);
      expect(ImageRepository.variantWidthFor(400), 720);
    });

    test('only wide displays get the 1080 variant', () {
      expect(ImageRepository.variantWidthFor(430), 1080);
      expect(ImageRepository.variantWidthFor(2000), 1080);
    });

    test('unknown or unusable widths use the largest variant', () {
      expect(ImageRepository.variantWidthFor(null), 1080);
      expect(ImageRepository.variantWidthFor(double.infinity), 1080);
      expect(ImageRepository.variantWidthFor(double.nan), 1080);
      expect(ImageRepository.variantWidthFor(0), 1080);
      expect(ImageRepository.variantWidthFor(-5), 1080);
    });
  });

  test('only the widths the server supports are ever requested', () {
    expect(ImageRepository.variantWidths, <int>[480, 720, 1080]);
  });
  group('many pictures asked together', () {
    late _MockApiClient api;
    late ImageRepository repo;
    var running = 0;
    var peak = 0;
    var calls = 0;

    setUp(() {
      ImageRepository.clearAllCache();
      api = _MockApiClient();
      repo = ImageRepository(apiClient: api);
      running = 0;
      peak = 0;
      calls = 0;
      when(
        () => api.get(any(), queryParameters: any(named: 'queryParameters')),
      ).thenAnswer((invocation) async {
        calls++;
        running++;
        if (running > peak) peak = running;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        running--;
        final query = invocation.namedArguments[#queryParameters] as Map;
        return Response<dynamic>(
          requestOptions: RequestOptions(path: '/multimedia/get-image-url'),
          statusCode: 200,
          data: {'image_url': 'https://example.com/user/${query['file_id']}.jpg'},
        );
      });
    });

    test('only a few lookups reach the server at once', () async {
      await Future.wait([
        for (var i = 0; i < 40; i++) repo.getImageFileUrl('user', 'photo$i'),
      ]);

      expect(calls, 40);
      expect(peak, lessThanOrEqualTo(ImageRepository.maxConcurrentLookups));
    });

    test('the same picture asked twice at once is looked up once', () async {
      final results = await Future.wait([
        for (var i = 0; i < 5; i++) repo.getImageFileUrl('user', 'same'),
      ]);

      expect(calls, 1);
      expect(results.map((r) => r.imageUrl).toSet(), {'https://example.com/user/same.jpg'});
    });

    test('the cache keeps the latest pictures, not all of them', () async {
      for (var i = 0; i < ImageRepository.maxCachedImages + 20; i++) {
        await repo.getImageFileUrl('user', 'photo$i');
      }
      final lookups = calls;

      // The newest is still cached; the oldest was dropped.
      await repo.getImageFileUrl('user', 'photo${ImageRepository.maxCachedImages + 19}');
      expect(calls, lookups);
      await repo.getImageFileUrl('user', 'photo0');
      expect(calls, lookups + 1);
    });

    test('a picture whose widget is gone is not looked up when its turn comes', () async {
      var gone = false;
      final asked = <String>[];
      when(
        () => api.get(any(), queryParameters: any(named: 'queryParameters')),
      ).thenAnswer((invocation) async {
        final q = invocation.namedArguments[#queryParameters] as Map;
        asked.add(q['file_id'] as String);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return Response<dynamic>(
          requestOptions: RequestOptions(path: '/multimedia/get-image-url'),
          statusCode: 200,
          data: {'image_url': 'https://example.com/user/${q['file_id']}.jpg'},
        );
      });

      final results = <Future<Object?>>[
        for (var i = 0; i < ImageRepository.maxConcurrentLookups; i++)
          repo.getImageFileUrl('user', 'busy$i').then<Object?>((_) => null),
        // These wait for a turn; their widgets are gone before it comes.
        for (var i = 0; i < 5; i++)
          repo
              .getImageFileUrl('user', 'late$i', isWanted: () => !gone)
              .then<Object?>((_) => null, onError: (Object e) => e),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 2));
      gone = true;
      final outcomes = await Future.wait(results);

      expect(asked.where((id) => id.startsWith('late')), isEmpty);
      expect(outcomes.whereType<RequestSkipped>().length, 5);
    });

    test('the newest ask is served first once a turn is free', () async {
      final order = <String>[];
      when(
        () => api.get(any(), queryParameters: any(named: 'queryParameters')),
      ).thenAnswer((invocation) async {
        final q = invocation.namedArguments[#queryParameters] as Map;
        order.add(q['file_id'] as String);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return Response<dynamic>(
          requestOptions: RequestOptions(path: '/multimedia/get-image-url'),
          statusCode: 200,
          data: {'image_url': 'https://example.com/user/${q['file_id']}.jpg'},
        );
      });

      final all = <Future<Object?>>[
        for (var i = 0; i < ImageRepository.maxConcurrentLookups; i++)
          repo.getImageFileUrl('user', 'first$i').then<Object?>((_) => null),
        repo.getImageFileUrl('user', 'oldest').then<Object?>((_) => null),
        repo.getImageFileUrl('user', 'middle').then<Object?>((_) => null),
        repo.getImageFileUrl('user', 'newest').then<Object?>((_) => null),
      ];
      await Future.wait(all);

      final waiting = order.where((id) => !id.startsWith('first')).toList();
      expect(waiting, ['newest', 'middle', 'oldest']);
    });
  });
}
