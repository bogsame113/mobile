import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';

void main() {
  late HttpServer server;
  late ApiClient client;
  late int hits;
  late int status;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'access_token': 'token'});
    hits = 0;
    status = 500;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      hits++;
      request.response.statusCode =
          request.uri.queryParameters.containsKey('gone') ? 404 : status;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'hit': hits}));
      await request.response.close();
    });
    client = ApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
      onSessionExpired: () {},
      onErrorMessage: (_) {},
      onLogoutMessage: (_, _) {},
    );
  });

  tearDown(() async => server.close(force: true));

  Future<void> expectFailure(Future<Response> call, int code) async {
    await expectLater(
      call,
      throwsA(
        isA<DioException>().having((e) => e.response?.statusCode, 'status', code),
      ),
    );
  }

  test('a GET the server answers with 5xx is tried once more, not in a burst', () async {
    status = 503;
    await expectFailure(client.get('/post/retry-5xx'), 503);

    expect(hits, 2);
  });

  test('a 429 is not answered with another request', () async {
    status = 429;
    await expectFailure(client.get('/post/retry-429'), 429);

    expect(hits, 1);
  });

  test('a 404 is not retried', () async {
    status = 404;
    await expectFailure(client.get('/post/retry-404'), 404);

    expect(hits, 1);
  });

  test('a write is never retried', () async {
    status = 503;
    await expectFailure(client.post('/post/retry-write'), 503);

    expect(hits, 1);
  });
  test('five 404s on different ids do not stop retries for the rest of the endpoint', () async {
    for (var i = 0; i < 6; i++) {
      await expectFailure(
        client.get(
          '/post/item/00000000-0000-4000-8000-00000000000$i',
          queryParameters: {'gone': 1},
        ),
        404,
      );
    }
    hits = 0;
    status = 503;

    // Another id of the same endpoint, and now the service is unwell.
    await expectFailure(
      client.get('/post/item/00000000-0000-4000-8000-0000000000ff'),
      503,
    );

    // Tried again once: the breaker did not count the 404s.
    expect(hits, 2);
  });

  test('an answer from the service resets what the breaker counted', () async {
    status = 503;
    for (var i = 0; i < 3; i++) {
      await expectFailure(client.get('/post/reset-check'), 503);
    }
    status = 200;
    await client.get('/post/reset-check');
    status = 503;
    hits = 0;

    await expectFailure(client.get('/post/reset-check'), 503);

    expect(hits, 2);
  });
}
