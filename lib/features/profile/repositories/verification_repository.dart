import 'dart:io';

import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';

import '../../../core/api/api_client.dart';
import '../../../shared/media/video_upload_limits.dart';

String verificationSubmitErrorMessage(Object error) {
  if (error is DioException && error.response?.statusCode == 409) {
    return 'Your verification is already under review';
  }
  return 'Unable to submit your verification. Your uploads are saved. Please try again.';
}

enum AttachmentType {
  card('card'),
  document('document');

  const AttachmentType(this.apiValue);
  final String apiValue;
}

enum GovernmentIdType {
  driverLicense('driver_license', "Driver's License"),
  passport('passport', 'Philippine Passport'),
  philsysNationalId('philsys_national_id', 'PhilSys National ID (PhilID)'),
  prcId('prc_id', 'PRC ID'),
  umid('umid', 'UMID'),
  votersId('voters_id', "Voter's ID"),
  tinId('tin_id', 'TIN ID'),
  philhealthId('philhealth_id', 'PhilHealth ID'),
  sssId('sss_id', 'SSS ID'),
  postalId('postal_id', 'Postal ID'),
  barangayId('barangay_id', 'Barangay ID'),
  schoolId('school_id', 'School ID');

  const GovernmentIdType(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static GovernmentIdType? fromApiValue(Object? value) {
    for (final item in values) {
      if (item.apiValue == value?.toString()) return item;
    }
    return null;
  }
}

final List<GovernmentIdType> level2GovernmentIdTypes = GovernmentIdType.values
    .where((type) => type != GovernmentIdType.passport)
    .toList(growable: false);

enum BusinessDocumentType {
  municipalBusinessPermit(
    'municipal_business_permit',
    'Municipal Business Permit',
  ),
  dtiRegistrationCertificate(
    'dti_registration_certificate',
    'DTI Registration Certificate',
  ),
  other('other', 'Other');

  const BusinessDocumentType(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static BusinessDocumentType? fromApiValue(Object? value) {
    for (final item in values) {
      if (item.apiValue == value?.toString()) return item;
    }
    return null;
  }
}

class VerificationRepository {
  final ApiClient _apiClient;

  VerificationRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  Future<VerificationRecord> getMyDocuments() async {
    final response = await _apiClient.get('/auth/me/verification/documents');
    if (response.statusCode != 200 || response.data is! Map) {
      throw Exception('Unable to load verification documents');
    }
    return VerificationRecord.fromPayload(response.data as Map);
  }

  Future<VerificationDocument> uploadGovernmentIdCard({
    required int slot,
    required String side,
    required GovernmentIdType idType,
    required String attachmentDetail,
    required File file,
    ProgressCallback? onSendProgress,
  }) async {
    if (side != 'front' && side != 'back') {
      throw ArgumentError.value(side, 'side', 'Must be front or back');
    }
    final response = await _apiClient.postMultipart(
      '/auth/me/verification/attachments/card/$slot',
      data: FormData.fromMap({
        'file': await MultipartFile.fromFile(
          file.path,
          contentType: _verificationImageContentType(file),
        ),
        'id_type': idType.apiValue,
        'attachment_detail': attachmentDetail,
        'side': side,
      }),
      onSendProgress: onSendProgress,
    );
    return _documentFromUpload(response, 'identification_card', slot, side: side);
  }

  Future<VerificationDocument> uploadPassportCard({
    required String attachmentDetail,
    required File file,
    ProgressCallback? onSendProgress,
  }) async {
    final response = await _apiClient.postMultipart(
      '/auth/me/verification/attachments/passport',
      data: FormData.fromMap({
        'file': await MultipartFile.fromFile(
          file.path,
          contentType: _verificationImageContentType(file),
        ),
        'attachment_detail': attachmentDetail,
      }),
      onSendProgress: onSendProgress,
    );
    return _documentFromUpload(response, 'passport', 1);
  }

  Future<VerificationAttachment> uploadBusinessDocument({
    required int targetLevel,
    required int position,
    required BusinessDocumentType documentType,
    required String attachmentDetail,
    required File file,
    ProgressCallback? onSendProgress,
  }) async {
    final response = await _apiClient.postMultipart(
      '/auth/me/verification/attachments/document',
      data: FormData.fromMap({
        'file': await MultipartFile.fromFile(
          file.path,
          contentType: _verificationImageContentType(file),
        ),
        'target_level': targetLevel,
        'position': position,
        'document_type': documentType.apiValue,
        'attachment_detail': attachmentDetail,
      }),
      onSendProgress: onSendProgress,
    );
    final data = _responseMap(response, 'Unable to upload business document');
    return VerificationAttachment.fromMap(data);
  }

  Future<void> deleteBusinessDocument(String attachmentId) async {
    final response = await _apiClient.delete(
      '/auth/me/verification/attachments/document/$attachmentId',
    );
    if (response.statusCode != 200) {
      throw Exception('Unable to remove business document');
    }
  }

  Future<VerificationVideo> uploadManualVideo(
    File file, {
    ProgressCallback? onSendProgress,
  }) async {
    final videoFile = await MultipartFile.fromFile(file.path);
    final response = await _apiClient.postMultipart(
      '/auth/me/verification/video',
      data: FormData.fromMap({'file': videoFile}),
      onSendProgress: onSendProgress,
      // The client default (10 s) covers the whole body, and a 10-30 s
      // selfie is about 10-35 MB, so it was cut off on slower connections.
      sendTimeout: VideoUploadLimits.sendTimeoutFor(videoFile.length),
      receiveTimeout: const Duration(minutes: 2),
    );
    final data = _responseMap(response, 'Unable to upload verification video');
    return VerificationVideo(
      fileId: data['file_id']?.toString() ?? '',
      status: data['status']?.toString() ?? 'PENDING',
    );
  }

  Future<VerificationSubmission> submitVerificationLevel(
    int targetLevel, {
    required bool confirmed,
  }) async {
    final response = await _apiClient.post(
      '/auth/me/verification/levels/$targetLevel/submit',
      data: {'confirmed': confirmed},
    );
    final data = _responseMap(response, 'Unable to submit verification');
    return VerificationSubmission.fromMap(data);
  }

  /// Legacy upload retained for callers outside the progressive mobile flow.
  Future<VerificationDocument> uploadDocument({
    required String documentType,
    required int slot,
    required File file,
    ProgressCallback? onSendProgress,
  }) async {
    final response = await _apiClient.postMultipart(
      '/auth/me/verification/documents/$documentType/$slot',
      data: FormData.fromMap({
        'file': await MultipartFile.fromFile(
          file.path,
          contentType: _verificationImageContentType(file),
        ),
      }),
      onSendProgress: onSendProgress,
    );
    return _documentFromUpload(response, documentType, slot);
  }

  DioMediaType _verificationImageContentType(File file) {
    final dotIndex = file.path.lastIndexOf('.');
    final extension =
        dotIndex < 0 ? '' : file.path.substring(dotIndex + 1).toLowerCase();
    return switch (extension) {
      'jpg' || 'jpeg' => DioMediaType('image', 'jpeg'),
      'png' => DioMediaType('image', 'png'),
      'webp' => DioMediaType('image', 'webp'),
      _ =>
        throw ArgumentError.value(
          file.path,
          'file',
          'Verification images must be JPEG, PNG, or WebP files.',
        ),
    };
  }

  VerificationDocument _documentFromUpload(
    Response<dynamic> response,
    String documentType,
    int slot, {
    String? side,
  }) {
    final data = _responseMap(
      response,
      'Unable to upload verification document',
    );
    final fileId = data['file_id']?.toString().trim() ?? '';
    if (fileId.isEmpty) {
      throw const FormatException(
        'The server did not confirm that the verification photo was saved. Please retry.',
      );
    }
    if (side != null && (data['side']?.toString() ?? 'front') != side) {
      throw const FormatException(
        'The server did not confirm the selected ID side. Please reload and retry.',
      );
    }
    return VerificationDocument(
      documentType: data['document_type']?.toString() ?? documentType,
      slot: int.tryParse(data['slot']?.toString() ?? '') ?? slot,
      fileId: side == 'back' ? '' : fileId,
      status: data['status']?.toString() ?? 'PENDING',
      imageUrl: side == 'back' ? '' : data['image_url']?.toString() ?? '',
      images: side == null ? const [] : [
        VerificationDocumentImage(
          side: side,
          fileId: fileId,
          imageUrl: data['image_url']?.toString() ?? '',
        ),
      ],
      idType: GovernmentIdType.fromApiValue(data['id_type']),
      attachmentDetail: data['attachment_detail']?.toString() ?? '',
      attachmentType:
          data['attachment_type'] == 'document'
              ? AttachmentType.document
              : AttachmentType.card,
    );
  }

  Map<String, dynamic> _responseMap(
    Response<dynamic> response,
    String message,
  ) {
    if ((response.statusCode == 200 || response.statusCode == 201) &&
        response.data is Map) {
      return Map<String, dynamic>.from(response.data as Map);
    }
    final body = response.data;
    final detail =
        body is Map
            ? (body['detail'] ?? body['message'] ?? body['error'])?.toString()
            : null;
    throw Exception(detail?.isNotEmpty == true ? detail : message);
  }

  /// Returns a map of `userId -> isVerified` for the given users.
  ///
  /// A user is "verified" only when passport, selfie, and email are all
  /// VERIFIED (matches the backend `IsVerified` definition). IDs are
  /// de-duplicated and chunked into batches of 100 (the endpoint's cap).
  /// Never throws: any failure yields an empty/partial map and unresolved
  /// users default to unverified at the call site.
  Future<Map<String, bool>> getBulkVerification(List<String> userIds) async {
    final ids =
        userIds
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toSet()
            .toList();
    if (ids.isEmpty) return <String, bool>{};

    final result = <String, bool>{};
    for (var start = 0; start < ids.length; start += 100) {
      final end = (start + 100 > ids.length) ? ids.length : start + 100;
      final batch = ids.sublist(start, end);
      try {
        final response = await _apiClient.post(
          '/verify/bulk',
          data: {'user_ids': batch},
        );
        final data = response.data;
        if (response.statusCode == 200 && data is Map<String, dynamic>) {
          final items = data['items'];
          if (items is List) {
            for (final item in items) {
              if (item is Map) {
                final map = item.map(
                  (key, value) => MapEntry(key.toString(), value),
                );
                final userId =
                    (map['user_id'] ?? map['userId'])?.toString().trim() ?? '';
                if (userId.isEmpty) continue;
                result[userId] = _isFullyVerified(map);
              }
            }
          }
        }
      } catch (_) {
        // Ignore a failed batch; its users stay absent (treated as unverified).
      }
    }
    return result;
  }

  bool _isFullyVerified(Map<String, dynamic> map) {
    bool isVerified(dynamic value) =>
        (value?.toString().toUpperCase() ?? '') == 'VERIFIED';
    return isVerified(
          map['is_passport_verified'] ?? map['isPassportVerified'],
        ) &&
        isVerified(map['is_selfie_verified'] ?? map['isSelfieVerified']) &&
        isVerified(map['is_email_verified'] ?? map['isEmailVerified']);
  }

  @Deprecated(
    'Use submitVerificationLevel for the progressive verification flow',
  )
  Future<Map<String, dynamic>> initiateVerification(String? userId) async {
    try {
      if (userId == null) return {};
      final response = await _apiClient.post(
        '/verify',
        data: {'user_id': userId, 'passport_file_id': '', 'selfie_file_id': ''},
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        return {
          'success': true,
          'message':
              response.data['message'] ??
              'Verification process initiated successfully',
          'data': response.data,
        };
      }
      return {'success': false, 'message': 'Unexpected response from server'};
    } on DioException catch (e) {
      final responseData = e.response?.data;
      final message =
          responseData is Map
              ? (responseData['message'] ??
                  responseData['detail'] ??
                  responseData['error'])
              : null;
      return {
        'success': false,
        'message': message?.toString() ?? 'Failed to initiate verification',
      };
    } catch (_) {
      return {'success': false, 'message': 'An unexpected error occurred'};
    }
  }
}

class VerificationDocumentImage {
  final String side;
  final String fileId;
  final String imageUrl;

  const VerificationDocumentImage({
    required this.side,
    required this.fileId,
    this.imageUrl = '',
  });
}

class VerificationDocument {
  final String documentType;
  final int slot;
  final String fileId;
  final String status;
  final String notes;
  final String imageUrl;
  final GovernmentIdType? idType;
  final String attachmentDetail;
  final AttachmentType attachmentType;
  final List<VerificationDocumentImage> images;

  const VerificationDocument({
    required this.documentType,
    required this.slot,
    required this.fileId,
    required this.status,
    this.notes = '',
    this.imageUrl = '',
    this.idType,
    this.attachmentDetail = '',
    this.attachmentType = AttachmentType.card,
    this.images = const [],
  });

  bool get isPassport => documentType == 'passport';
  bool get isUploaded => isPassport
      ? fileId.isNotEmpty
      : imageForSide('front') != null && imageForSide('back') != null;

  VerificationDocumentImage? imageForSide(String side) {
    for (final image in images) {
      if (image.side == side && image.fileId.trim().isNotEmpty) return image;
    }
    if (side == 'front' && fileId.trim().isNotEmpty) {
      return VerificationDocumentImage(side: 'front', fileId: fileId, imageUrl: imageUrl);
    }
    return null;
  }

  VerificationDocument mergeImagesFrom(VerificationDocument? previous) {
    final merged = <VerificationDocumentImage>[];
    for (final side in ['front', 'back']) {
      final image = imageForSide(side) ?? previous?.imageForSide(side);
      if (image != null) merged.add(image);
    }
    final front = imageForSide('front') ?? previous?.imageForSide('front');
    return VerificationDocument(
      documentType: documentType,
      slot: slot,
      fileId: front?.fileId ?? '',
      imageUrl: front?.imageUrl ?? '',
      images: merged,
      status: status,
      notes: notes,
      idType: idType ?? previous?.idType,
      attachmentDetail: attachmentDetail.isNotEmpty
          ? attachmentDetail : previous?.attachmentDetail ?? '',
      attachmentType: attachmentType,
    );
  }

  String get displayName =>
      isPassport ? 'Passport' : 'Identification Card $slot';

  static List<VerificationDocument> fromPayload(Map payload) {
    final result = <VerificationDocument>[];
    final passport = payload['passport'];
    if (passport is Map) result.add(_fromMap(passport, 'passport', 1));
    final cards = payload['identification_card'];
    if (cards is List) {
      var fallbackSlot = 1;
      for (final card in cards) {
        if (card is Map) {
          result.add(_fromMap(card, 'identification_card', fallbackSlot));
          fallbackSlot += 1;
        }
      }
    }
    return result;
  }

  static VerificationDocument _fromMap(
    Map value,
    String type,
    int fallbackSlot,
  ) {
    final images = <VerificationDocumentImage>[
      if (value['images'] is List)
        for (final image in value['images'] as List)
          if (image is Map && {'front', 'back'}.contains(image['side']))
            VerificationDocumentImage(
              side: image['side'].toString(),
              fileId: image['file_id']?.toString() ?? '',
              imageUrl: image['image_url']?.toString() ?? '',
            ),
    ];
    if (type == 'identification_card' &&
        !images.any((image) => image.side == 'front' && image.fileId.trim().isNotEmpty) &&
        (value['file_id']?.toString().trim().isNotEmpty ?? false)) {
      images.add(VerificationDocumentImage(
        side: 'front',
        fileId: value['file_id'].toString(),
        imageUrl: value['image_url']?.toString() ?? '',
      ));
    }
    return VerificationDocument(
      documentType: value['document_type']?.toString() ?? type,
      slot: int.tryParse(value['slot']?.toString() ?? '') ?? fallbackSlot,
      fileId: value['file_id']?.toString() ?? '',
      status: value['status']?.toString() ?? 'NOT_YET_STARTED',
      notes: value['notes']?.toString() ?? '',
      imageUrl: value['image_url']?.toString() ?? '',
      images: images,
      idType: GovernmentIdType.fromApiValue(value['id_type']),
      attachmentDetail: value['attachment_detail']?.toString() ?? '',
      attachmentType:
          value['attachment_type'] == 'document'
              ? AttachmentType.document
              : AttachmentType.card,
    );
  }
}

class VerificationAttachment {
  final String imageUrl;
  final String id;
  final int targetLevel;
  final AttachmentType attachmentType;
  final BusinessDocumentType? documentType;
  final String attachmentDetail;
  final String fileId;
  final String status;
  final int position;

  const VerificationAttachment({
    this.imageUrl = '',
    required this.id,
    required this.targetLevel,
    required this.attachmentType,
    required this.documentType,
    required this.attachmentDetail,
    required this.fileId,
    required this.status,
    required this.position,
  });

  VerificationAttachment copyWith({int? position}) => VerificationAttachment(
    imageUrl: imageUrl,
    id: id,
    targetLevel: targetLevel,
    attachmentType: attachmentType,
    documentType: documentType,
    attachmentDetail: attachmentDetail,
    fileId: fileId,
    status: status,
    position: position ?? this.position,
  );

  factory VerificationAttachment.fromMap(Map value) => VerificationAttachment(
    imageUrl: value['image_url']?.toString() ?? '',
    id: value['id']?.toString() ?? '',
    targetLevel: int.tryParse(value['target_level']?.toString() ?? '') ?? 4,
    attachmentType:
        value['attachment_type'] == 'card'
            ? AttachmentType.card
            : AttachmentType.document,
    documentType: BusinessDocumentType.fromApiValue(value['document_type']),
    attachmentDetail: value['attachment_detail']?.toString() ?? '',
    fileId: value['file_id']?.toString() ?? '',
    status: value['status']?.toString() ?? 'NOT_YET_STARTED',
    position: int.tryParse(value['position']?.toString() ?? '') ?? 1,
  );
}

class VerificationRecord {
  final List<VerificationDocument> documents;
  final List<VerificationAttachment> attachments;
  final String manualVideoFileId;
  final String manualVideoStatus;
  final int? targetLevel;
  final Map<int, VerificationSubmission> submissions;

  const VerificationRecord({
    required this.documents,
    required this.attachments,
    required this.manualVideoFileId,
    required this.manualVideoStatus,
    required this.targetLevel,
    required this.submissions,
  });

  List<VerificationDocument> get cards => documents
      .where((document) => document.documentType == 'identification_card')
      .toList(growable: false);

  VerificationDocument get passport => documents.firstWhere(
    (document) => document.documentType == 'passport',
    orElse:
        () => const VerificationDocument(
          documentType: 'passport',
          slot: 1,
          fileId: '',
          status: 'NOT_YET_STARTED',
          idType: GovernmentIdType.passport,
        ),
  );

  factory VerificationRecord.fromPayload(Map payload) {
    final rawAttachments = payload['attachments'];
    final rawSubmissions = payload['level_submissions'];
    final submissions = <int, VerificationSubmission>{};
    if (rawSubmissions is Map) {
      for (final entry in rawSubmissions.entries) {
        final level = int.tryParse(entry.key.toString());
        if (level != null && entry.value is Map) {
          submissions[level] = VerificationSubmission.fromMap(
            Map<String, dynamic>.from(entry.value as Map)
              ..['target_level'] = level,
          );
        }
      }
    }
    return VerificationRecord(
      documents: VerificationDocument.fromPayload(payload),
      attachments:
          rawAttachments is List
              ? rawAttachments
                  .whereType<Map>()
                  .map(VerificationAttachment.fromMap)
                  .toList()
              : const [],
      manualVideoFileId: payload['manual_video_file_id']?.toString() ?? '',
      manualVideoStatus:
          payload['manual_video_status']?.toString() ?? 'NOT_YET_STARTED',
      targetLevel: int.tryParse(
        payload['verification_target_level']?.toString() ?? '',
      ),
      submissions: submissions,
    );
  }
}

class VerificationVideo {
  final String fileId;
  final String status;

  const VerificationVideo({required this.fileId, required this.status});
}

class VerificationSubmission {
  final int targetLevel;
  final String status;
  final DateTime? submittedAt;
  final String remarks;
  final String? reviewerId;
  final DateTime? reviewedAt;

  const VerificationSubmission({
    required this.targetLevel,
    required this.status,
    this.submittedAt,
    this.remarks = '',
    this.reviewerId,
    this.reviewedAt,
  });

  factory VerificationSubmission.fromMap(Map<String, dynamic> value) =>
      VerificationSubmission(
        targetLevel: int.tryParse(value['target_level']?.toString() ?? '') ?? 2,
        status: value['status']?.toString() ?? 'NOT_YET_STARTED',
        submittedAt: DateTime.tryParse(value['submitted_at']?.toString() ?? ''),
        remarks: value['remarks']?.toString() ?? '',
        reviewerId: value['reviewer_id']?.toString(),
        reviewedAt: DateTime.tryParse(value['reviewed_at']?.toString() ?? ''),
      );
}
