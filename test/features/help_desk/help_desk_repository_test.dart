import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as path;
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/help_desk/repositories/help_desk_repository.dart';

class _Api extends Mock implements ApiClient {}

void main() {
  late _Api api;
  late Directory directory;
  late HelpDeskRepository repository;

  setUp(() {
    api = _Api();
    repository = HelpDeskRepository(apiClient: api);
    directory = Directory.systemTemp.createTempSync('help-desk-repository');
    when(
      () => api.post(any(), data: any(named: 'data'), options: any(named: 'options')),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(path: '/auth/help-desk'),
        statusCode: 200,
        data: {'sent': true},
      ),
    );
  });

  tearDown(() => directory.deleteSync(recursive: true));

  HelpDeskMessage message([List<String> files = const []]) =>
      HelpDeskMessage(subject: 'Question', body: 'Please help.', attachmentPaths: files);

  test('sends one authenticated API request with encoded images and no mail credentials', () async {
    final file = File(path.join(directory.path, 'shot.png'));
    await file.writeAsBytes([137, 80, 78, 71]);
    await repository.send(message([file.path]));
    final calls = verify(
      () => api.post(
        '/auth/help-desk',
        data: captureAny(named: 'data'),
        options: any(named: 'options'),
      ),
    );
    calls.called(1);
    final body = calls.captured.single as Map;
    expect(body.keys, unorderedEquals(['subject', 'body', 'attachments']));
    expect(body['subject'], 'Question');
    expect(body['body'], 'Please help.');
    expect(body['attachments'], [
      {
        'name': 'shot.png',
        'content': base64Encode([137, 80, 78, 71]),
      },
    ]);
  });

  test('rejects excessive attachment size before making a request', () async {
    final file = File(path.join(directory.path, 'large.png'));
    await file.writeAsBytes(List.filled(HelpDeskRepository.maxAttachmentBytes + 1, 0));
    await expectLater(repository.send(message([file.path])), throwsA(isA<HelpDeskSendException>()));
    verifyNever(() => api.post(any(), data: any(named: 'data'), options: any(named: 'options')));
  });

  test('rejects more than five attachments before making a request', () async {
    await expectLater(
      repository.send(message(List.filled(6, 'missing.png'))),
      throwsA(isA<HelpDeskSendException>()),
    );
    verifyNever(() => api.post(any(), data: any(named: 'data'), options: any(named: 'options')));
  });

  test('missing image preserves a readable retry error without making a request', () async {
    await expectLater(
      repository.send(message([path.join(directory.path, 'missing.png')])),
      throwsA(isA<HelpDeskSendException>()),
    );
    verifyNever(() => api.post(any(), data: any(named: 'data'), options: any(named: 'options')));
  });

  test('a response without confirmed acceptance is an error', () async {
    when(
      () => api.post(any(), data: any(named: 'data'), options: any(named: 'options')),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(path: '/auth/help-desk'),
        statusCode: 200,
        data: {'sent': false},
      ),
    );
    await expectLater(repository.send(message()), throwsA(isA<HelpDeskSendException>()));
  });

  test('mail-provider failure is not treated as a successful send', () async {
    when(() => api.post(any(), data: any(named: 'data'), options: any(named: 'options'))).thenThrow(
      DioException(
        requestOptions: RequestOptions(path: '/auth/help-desk'),
        response: Response(
          requestOptions: RequestOptions(path: '/auth/help-desk'),
          statusCode: 502,
        ),
        type: DioExceptionType.badResponse,
      ),
    );
    await expectLater(repository.send(message()), throwsA(isA<HelpDeskSendException>()));
  });
}
