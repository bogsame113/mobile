import 'package:get_it/get_it.dart';
import 'package:dio/dio.dart';
import '../../../core/api/api_client.dart';
import '../../../core/config/environment.dart';
import '../models/report_feedback_state.dart';

/// Thrown when the backend rejects a feedback submission for a specific,
/// user-facing reason (e.g. already submitted) rather than a generic
/// network failure — lets the page show the exact message instead of a
/// one-size-fits-all error.
class ReportFeedbackException implements Exception {
  final String message;
  const ReportFeedbackException(this.message);

  @override
  String toString() => message;
}

class ReportFeedbackRepository {
  final ApiClient _apiClient;
  final String _baseUrl;

  ReportFeedbackRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? GetIt.instance<ApiClient>(),
      _baseUrl = Environment.instance.adminServiceUrl;

  String _url(String path) => '$_baseUrl$path';

  String _segmentFor(String entityType) =>
      entityType.toLowerCase() == 'comment' ? 'comments' : 'posts';

  Future<ReportFeedbackState> getFeedbackState({
    required String entityType,
    required String entityId,
  }) async {
    try {
      final response = await _apiClient.get(
        _url('/reports/${_segmentFor(entityType)}/$entityId/my-feedback'),
      );
      return ReportFeedbackState.fromJson(
        response.data as Map<String, dynamic>,
      );
    } on DioException {
      // Eligibility couldn't be confirmed (network issue, backend down,
      // etc.) — treat as "nothing to show" rather than crashing the page;
      // the notification tap already happened, so failing loudly here
      // wouldn't help the user.
      return ReportFeedbackState.notEligible;
    }
  }

  Future<ReportFeedbackState> submitFeedback({
    required String entityType,
    required String entityId,
    required String message,
  }) async {
    try {
      final response = await _apiClient.post(
        _url('/reports/${_segmentFor(entityType)}/$entityId/my-feedback'),
        data: {'message': message},
      );
      return ReportFeedbackState.fromJson(
        response.data as Map<String, dynamic>,
      );
    } on DioException catch (e) {
      final detail = e.response?.data is Map
          ? (e.response?.data as Map)['detail']?.toString()
          : null;
      throw ReportFeedbackException(
        detail ?? 'Could not submit feedback. Please try again.',
      );
    }
  }
}
