import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/profile/repositories/verification_repository.dart';
import 'package:veryfyd/features/profile/utils/manual_verification_video.dart';

void main() {
  test(
    'government card types use stable API values and exclude passport at Level 2',
    () {
      expect(GovernmentIdType.driverLicense.apiValue, 'driver_license');
      expect(
        GovernmentIdType.philsysNationalId.apiValue,
        'philsys_national_id',
      );
      expect(
        level2GovernmentIdTypes,
        isNot(contains(GovernmentIdType.passport)),
      );
      expect(level2GovernmentIdTypes.length, 11);
    },
  );

  test('business document types match the API contract', () {
    expect(
      BusinessDocumentType.values.map((item) => item.apiValue),
      containsAll([
        'municipal_business_permit',
        'dti_registration_certificate',
        'other',
      ]),
    );
  });

  test('pending submit conflict has a user-safe message', () {
    final error = DioException(
      requestOptions: RequestOptions(path: '/submit'),
      response: Response(
        requestOptions: RequestOptions(path: '/submit'),
        statusCode: 409,
      ),
    );
    expect(
      verificationSubmitErrorMessage(error),
      'Your verification is already under review',
    );
  });

  test('verification response parses attachment details and old responses', () {
    final record = VerificationRecord.fromPayload({
      'identification_card': [
        {
          'slot': 1,
          'file_id': 'card-file',
          'id_type': 'driver_license',
          'attachment_detail': 'DL-100',
        },
      ],
      'attachments': [
        {
          'id': 'doc-1',
          'target_level': 4,
          'attachment_type': 'document',
          'document_type': 'dti_registration_certificate',
          'attachment_detail': 'DTI-100',
          'file_id': 'doc-file',
          'position': 1,
        },
      ],
    });

    expect(record.cards.first.idType, GovernmentIdType.driverLicense);
    expect(record.cards.first.attachmentDetail, 'DL-100');
    expect(record.attachments.single.attachmentDetail, 'DTI-100');

    final oldRecord = VerificationRecord.fromPayload({
      'identification_card': [
        {'slot': 1, 'file_id': 'old-file'},
      ],
    });
    expect(oldRecord.cards.first.idType, isNull);
    expect(oldRecord.attachments, isEmpty);
    expect(oldRecord.manualVideoFileId, isEmpty);
  });

  test(
    'verification response parses rejection remarks and review metadata',
    () {
      final record = VerificationRecord.fromPayload({
        'level_submissions': {
          '3': {
            'status': 'FAILED',
            'submitted_at': '2026-10-01T10:00:00Z',
            'remarks': 'Upload the reverse side of your ID.',
            'reviewer_id': 'reviewer-1',
            'reviewed_at': '2026-10-02T10:00:00Z',
          },
        },
      });

      expect(
        record.submissions[3]?.remarks,
        'Upload the reverse side of your ID.',
      );
      expect(record.submissions[3]?.reviewerId, 'reviewer-1');
      expect(
        record.submissions[3]?.reviewedAt,
        DateTime.parse('2026-10-02T10:00:00Z'),
      );
    },
  );

  test(
    'manual video duration is allowed from 10 through 30 seconds inclusive',
    () {
      expect(
        isManualVerificationVideoDurationAllowed(const Duration(seconds: 9)),
        isFalse,
      );
      expect(
        isManualVerificationVideoDurationAllowed(const Duration(seconds: 10)),
        isTrue,
      );
      expect(
        isManualVerificationVideoDurationAllowed(const Duration(seconds: 30)),
        isTrue,
      );
      expect(
        isManualVerificationVideoDurationAllowed(const Duration(seconds: 31)),
        isFalse,
      );
    },
  );
}
