import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/services/notification_stream_service.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  setUpAll(() => registerFallbackValue(Options()));

  Future<(List<Map<String, dynamic>>, List<Duration>)> run(String sse) async {
    final apiClient = MockApiClient();
    final body = StreamController<Uint8List>();
    when(() => apiClient.get(any(), options: any(named: 'options'))).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(path: '/notifications/stream'),
        statusCode: 200,
        data: ResponseBody(body.stream, 200),
      ),
    );
    when(() => apiClient.post(any())).thenAnswer((_) async => Response(requestOptions: RequestOptions(path: '/x'), statusCode: 200));
    final service = NotificationStreamService(
      apiClient: apiClient,
      baseUrl: 'https://example.test/notify',
      heartbeatTimeout: const Duration(seconds: 30),
    );
    final notifications = <Map<String, dynamic>>[];
    final announcements = <Duration>[];
    final a = service.notificationStream.listen(notifications.add);
    final b = service.announcementStream.listen(announcements.add);
    await service.startStream();
    body.add(Uint8List.fromList(utf8.encode(sse)));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await service.stopStream();
    await a.cancel();
    await b.cancel();
    await body.close();
    return (notifications, announcements);
  }

  test('the announcement signal is a comment line: it goes to its own stream and carries the spread', () async {
    final (notifications, announcements) = await run(': announcement a1 12\n\n');
    expect(announcements, [const Duration(seconds: 12)]);
    expect(notifications, isEmpty);
  });

  test('a missing, broken or huge spread is made safe', () async {
    final (_, a) = await run(': announcement a1\n\n: announcement a1 abc\n\n: announcement a1 -5\n\n: announcement a1 9999\n\n');
    expect(a, [Duration.zero, Duration.zero, Duration.zero, const Duration(seconds: 60)]);
  });

  test('a plain heartbeat comment is not a signal', () async {
    final (notifications, announcements) = await run(': heartbeat\n\n: something else\n\n');
    expect(announcements, isEmpty);
    expect(notifications, isEmpty);
  });

  test('the older event message is still understood, with no spread', () async {
    final (notifications, announcements) = await run(
      'event: announcement\ndata: {"type": "announcement", "announcementId": "a1"}\n\n',
    );
    expect(announcements, [Duration.zero]);
    expect(notifications, isEmpty);
  });

  test('ordinary notification events are delivered as before', () async {
    final (notifications, announcements) = await run(
      'event: notification\ndata: {"id": "n1", "type": "comment"}\n\n'
      ': heartbeat\n\n'
      'event: notification_updated\ndata: {"id": "n2"}\n\n',
    );
    expect(announcements, isEmpty);
    expect(notifications.map((n) => n['id']), ['n1', 'n2']);
  });

  test('an announcement in between does not swallow the next notification', () async {
    final (notifications, announcements) = await run(
      ': announcement a1 0\n\n'
      'event: notification\ndata: {"id": "n3"}\n\n',
    );
    expect(announcements.length, 1);
    expect(notifications.map((n) => n['id']), ['n3']);
  });

  test('data with no event name is a notification (the old shape)', () async {
    final (notifications, announcements) = await run('data: {"id": "n4"}\n\n');
    expect(announcements, isEmpty);
    expect(notifications.map((n) => n['id']), ['n4']);
  });
}
