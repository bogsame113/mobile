import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/config/environment.dart';
import 'package:veryfyd/features/profile/repositories/verification_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

class _FakeFormData extends Fake implements FormData {}

void main() {
  setUpAll(() => registerFallbackValue(_FakeFormData()));

  late _MockApiClient apiClient;
  late VerificationRepository repository;
  late Directory temporaryDirectory;

  setUp(() async {
    Environment.initialize(apiBaseUrl: 'http://localhost:18080/v1');
    apiClient = _MockApiClient();
    repository = VerificationRepository(apiClient: apiClient);
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'veryfyd-verification-',
    );
  });

  tearDown(() async {
    await temporaryDirectory.delete(recursive: true);
  });

  test('uploads a card with the type and attachment detail fields', () async {
    final file = File('${temporaryDirectory.path}/front.png');
    await file.writeAsBytes([1, 2, 3]);
    final captured = <FormData>[];
    when(
      () => apiClient.postMultipart(
        '/auth/me/verification/attachments/card/1',
        data: captureAny(named: 'data'),
        onSendProgress: null,
      ),
    ).thenAnswer((invocation) async {
      captured.add(invocation.namedArguments[#data] as FormData);
      return Response(
        requestOptions: RequestOptions(
          path: '/auth/me/verification/attachments/card/1',
        ),
        statusCode: 200,
        data: {
          'document_type': 'identification_card',
          'slot': 1,
          'file_id': 'card-file',
          'image_url': 'https://media.test/user/card-file?sig=test',
          'status': 'PENDING',
          'id_type': 'driver_license',
          'attachment_detail': 'DL-123',
        },
      );
    });

    final uploaded = await repository.uploadGovernmentIdCard(
      slot: 1,
      side: 'front',
      idType: GovernmentIdType.driverLicense,
      attachmentDetail: 'DL-123',
      file: file,
    );

    expect(uploaded.fileId, 'card-file');
    expect(uploaded.imageUrl, 'https://media.test/user/card-file?sig=test');
    expect(uploaded.idType, GovernmentIdType.driverLicense);
    final fields = {
      for (final entry in captured.single.fields) entry.key: entry.value,
    };
    expect(fields['id_type'], 'driver_license');
    expect(fields['attachment_detail'], 'DL-123');
    expect(captured.single.files, hasLength(1));
    expect(
      captured.single.files.single.value.contentType.toString(),
      'image/png',
    );
  });

  test('submission uses the target level and includes confirmation', () async {
    when(
      () => apiClient.post(
        '/auth/me/verification/levels/4/submit',
        data: {'confirmed': true},
      ),
    ).thenAnswer(
      (_) async => Response(
        requestOptions: RequestOptions(
          path: '/auth/me/verification/levels/4/submit',
        ),
        statusCode: 200,
        data: {
          'target_level': 4,
          'status': 'PENDING',
          'submitted_at': '2026-10-11T00:00:00Z',
        },
      ),
    );

    final result = await repository.submitVerificationLevel(4, confirmed: true);

    expect(result.targetLevel, 4);
    expect(result.status, 'PENDING');
  });

  test(
    'submission exposes server validation details for retry feedback',
    () async {
      when(
        () => apiClient.post(
          '/auth/me/verification/levels/2/submit',
          data: {'confirmed': true},
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(
            path: '/auth/me/verification/levels/2/submit',
          ),
          statusCode: 400,
          data: {'detail': 'Two government-issued ID cards are required'},
        ),
      );

      await expectLater(
        repository.submitVerificationLevel(2, confirmed: true),
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'message',
            contains('Two government-issued ID cards'),
          ),
        ),
      );
    },
  );

  test(
    'manual video upload gets a size-based send timeout, not the 10 s default',
    () async {
      final file = File('${temporaryDirectory.path}/REC123.mp4');
      await file.writeAsBytes(List.filled(1024, 0));
      final captured = <FormData>[];
      Duration? sendTimeout;
      Duration? receiveTimeout;
      when(
        () => apiClient.postMultipart(
          '/auth/me/verification/video',
          data: captureAny(named: 'data'),
          onSendProgress: null,
          sendTimeout: any(named: 'sendTimeout'),
          receiveTimeout: any(named: 'receiveTimeout'),
        ),
      ).thenAnswer((invocation) async {
        captured.add(invocation.namedArguments[#data] as FormData);
        sendTimeout = invocation.namedArguments[#sendTimeout] as Duration?;
        receiveTimeout = invocation.namedArguments[#receiveTimeout] as Duration?;
        return Response(
          requestOptions: RequestOptions(path: '/auth/me/verification/video'),
          statusCode: 200,
          data: {'file_id': 'video-file', 'status': 'PENDING'},
        );
      });

      final video = await repository.uploadManualVideo(file);

      expect(video.fileId, 'video-file');
      expect(video.status, 'PENDING');
      expect(sendTimeout, const Duration(minutes: 5));
      expect(receiveTimeout, const Duration(minutes: 2));
      expect(
        captured.single.files.single.value.contentType.toString(),
        'video/mp4',
      );
    },
  );
}
