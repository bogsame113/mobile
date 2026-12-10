import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as path;

import '../../../core/api/api_client.dart';
import '../../../core/network/network_error_analyzer.dart';

class HelpDeskMessage {
  const HelpDeskMessage({required this.subject, required this.body, required this.attachmentPaths});

  final String subject;
  final String body;
  final List<String> attachmentPaths;
}

class HelpDeskSendException implements Exception {
  const HelpDeskSendException(this.message);
  final String message;
}

class HelpDeskRepository {
  HelpDeskRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>();
  final ApiClient _apiClient;
  static const maxAttachmentBytes = 5 * 1024 * 1024;

  Future<void> send(HelpDeskMessage message) async {
    if (message.attachmentPaths.length > 5) {
      throw const HelpDeskSendException('You can attach up to 5 images.');
    }
    final attachments = <Map<String, String>>[];
    var total = 0;
    try {
      for (final filePath in message.attachmentPaths) {
        final file = File(filePath);
        total += await file.length();
        if (total > maxAttachmentBytes) {
          throw const HelpDeskSendException('Attachments must total 5 MB or less.');
        }
        final bytes = await file.readAsBytes();
        attachments.add({'name': path.basename(filePath), 'content': base64Encode(bytes)});
      }
      final response = await _apiClient.post(
        '/auth/help-desk',
        data: {'subject': message.subject, 'body': message.body, 'attachments': attachments},
        options: Options(receiveTimeout: const Duration(seconds: 90)),
      );
      if (response.statusCode != 200 || response.data is! Map || response.data['sent'] != true) {
        throw const HelpDeskSendException("Couldn't send your email. Please try again.");
      }
    } on DioException catch (error) {
      final data = error.response?.data;
      if ([400, 413].contains(error.response?.statusCode) &&
          data is Map &&
          data['detail'] is String) {
        throw HelpDeskSendException(data['detail'] as String);
      }
      throw HelpDeskSendException(NetworkErrorAnalyzer.analyzeError(error).userFriendlyMessage);
    } on FileSystemException {
      throw const HelpDeskSendException("Couldn't read an attachment. Remove it and try again.");
    }
  }
}
